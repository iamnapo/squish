import AVFoundation
import CoreImage

enum SquishError: LocalizedError {
	case unreadable
	case tooLong(seconds: Int, megabytes: Int)
	case failed(String)

	var errorDescription: String? {
		switch self {
		case .unreadable: "Squish can’t read this video."
		case let .tooLong(seconds, megabytes): "A \(seconds)s video can’t fit in \(megabytes) MB. Pick a bigger size."
		case let .failed(message): message
		}
	}
}

final class Squisher {
	private var reader: AVAssetReader?
	private var cancelled = false

	func squish(_ input: URL, to megabytes: Int, into folder: URL? = nil, progress: @escaping @MainActor (Double, Int) -> Void, preview: @escaping @MainActor (CGImage) -> Void = { _ in }) async throws -> URL {
		let limit = megabytes * 1_000_000
		let asset = AVURLAsset(url: input)
		guard
			let video = try? await asset.loadTracks(withMediaType: .video).first,
			let natural = try? await video.load(.naturalSize),
			let seconds = try? await asset.load(.duration).seconds, seconds > 0
		else { throw SquishError.unreadable }
		if let size = Self.size(input), size <= limit { return input }
		let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
		var audio: [AVAssetTrack] = []
		for track in tracks {
			if try await track.load(.isEnabled) { audio.append(track) }
		}
		if audio.isEmpty { audio = Array(tracks.prefix(1)) }

		var bitrate = Int(Double(megabytes) * 8_000_000 * 0.95 / seconds) - 64_000
		guard bitrate >= 100_000 else { throw SquishError.tooLong(seconds: Int(seconds), megabytes: megabytes) }

		let folder = folder ?? input.deletingLastPathComponent()
		let name = "\(input.deletingPathExtension().lastPathComponent)-\(megabytes)MB"
		let draft = folder.appending(path: ".squish-draft.mp4")
		var width: Double = min(1920, natural.width)
		var previous: Int?
		do {
			for attempt in 0..<4 {
				try await encode(asset, video: video, audio: audio, to: draft, bitrate: bitrate, maxWidth: width, seconds: seconds, progress: { progress($0, attempt) }, preview: preview)
				guard let size = Self.size(draft), size > limit else {
					var output = folder.appending(path: "\(name).mp4")
					var number = 2
					while FileManager.default.fileExists(atPath: output.path) {
						output = folder.appending(path: "\(name) \(number).mp4")
						number += 1
					}
					try FileManager.default.moveItem(at: draft, to: output)
					return output
				}
				(bitrate, width) = Self.retry(size: size, previous: previous, limit: limit, bitrate: bitrate, width: width)
				previous = size
			}
			throw SquishError.failed("Couldn’t get this video under \(megabytes) MB. Pick a bigger size.")
		} catch {
			try? FileManager.default.removeItem(at: draft)
			throw error
		}
	}

	nonisolated static func retry(size: Int, previous: Int?, limit: Int, bitrate: Int, width: Double) -> (bitrate: Int, width: Double) {
		let ratio = Double(limit) / Double(size)
		let stalled = previous.map { Double(size) > Double($0) * 0.9 } ?? false
		return (Int(Double(bitrate) * ratio * 0.95), stalled ? width * max(0.5, ratio.squareRoot() * 0.95) : width)
	}

	func cancel() {
		cancelled = true
		reader?.cancelReading()
	}

	private func encode(_ asset: AVAsset, video: AVAssetTrack, audio: [AVAssetTrack], to output: URL, bitrate: Int, maxWidth: Double, seconds: Double, progress: @escaping @MainActor (Double) -> Void, preview: @escaping @MainActor (CGImage) -> Void) async throws {
		try? FileManager.default.removeItem(at: output)
		let reader = try AVAssetReader(asset: asset)
		let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
		writer.shouldOptimizeForNetworkUse = true

		let natural = try await video.load(.naturalSize)
		let scale = min(1, maxWidth / natural.width)
		let size = CGSize(width: Int(natural.width * scale / 2) * 2, height: Int(natural.height * scale / 2) * 2)
		let videoOutput = AVAssetReaderTrackOutput(track: video, outputSettings: [
			kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
		])
		videoOutput.alwaysCopiesSampleData = false
		let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
			AVVideoCodecKey: AVVideoCodecType.h264,
			AVVideoWidthKey: size.width,
			AVVideoHeightKey: size.height,
			AVVideoCompressionPropertiesKey: [
				AVVideoAverageBitRateKey: bitrate,
				AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
				AVVideoExpectedSourceFrameRateKey: 30,
				AVVideoMaxKeyFrameIntervalDurationKey: 5,
			],
		])
		var transform = try await video.load(.preferredTransform)
		let frame = CGRect(origin: .zero, size: size).applying(transform)
		transform.tx -= frame.minX
		transform.ty -= frame.minY
		videoInput.transform = transform
		let frames = Frames(transform)
		let videoSamples = reader.outputProvider(for: videoOutput)
		let videoSink = writer.inputReceiver(for: videoInput)
		var audioSamples: Samples?
		var audioSink: AVAssetWriterInput.SampleBufferReceiver?

		if !audio.isEmpty {
			var channels: UInt32 = 1
			for track in audio {
				channels = max(channels, try await track.load(.formatDescriptions).first?.audioStreamBasicDescription?.mChannelsPerFrame ?? 1)
			}
			let audioOutput = AVAssetReaderAudioMixOutput(audioTracks: audio, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
			let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
				AVFormatIDKey: kAudioFormatMPEG4AAC,
				AVNumberOfChannelsKey: min(2, channels),
				AVSampleRateKey: 48_000,
				AVEncoderBitRateKey: 64_000,
			])
			audioSamples = reader.outputProvider(for: audioOutput)
			audioSink = writer.inputReceiver(for: audioInput)
		}

		if cancelled { throw CancellationError() }
		self.reader = reader
		try reader.start()
		try writer.start()
		writer.startSession(atSourceTime: .zero)

		async let videoDone: Void = Self.pump(videoSamples, into: videoSink, maxFrameRate: 30) { sample in
			guard sample.presentationTimeStamp.isNumeric else { return }
			let fraction = min(max(sample.presentationTimeStamp.seconds / seconds, 0), 1)
			let frame = sample.withUnsafeSampleBuffer { frames.next($0) }
			Task { @MainActor in
				progress(fraction)
				if let frame { preview(frame) }
			}
		}
		if let audioSamples, let audioSink { try await Self.pump(audioSamples, into: audioSink) }
		try await videoDone

		if cancelled {
			writer.cancelWriting()
			throw CancellationError()
		}
		guard reader.status == .completed else {
			writer.cancelWriting()
			throw SquishError.failed((writer.error ?? reader.error)?.localizedDescription ?? "Couldn’t read this video.")
		}
		await writer.finishWriting()
		if cancelled { throw CancellationError() }
		guard writer.status == .completed else { throw SquishError.failed(writer.error?.localizedDescription ?? "Couldn’t write the video.") }
	}

	@concurrent private nonisolated static func pump(_ samples: Samples, into sink: AVAssetWriterInput.SampleBufferReceiver, maxFrameRate: Int32? = nil, onSample: (CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) -> Void = { _ in }) async throws {
		defer { sink.finish() }
		let minimumGap = maxFrameRate.map { CMTime(value: 1, timescale: $0) - CMTime(value: 1, timescale: 1000) } ?? .zero
		var next = CMTime.negativeInfinity
		var skipped: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?
		while let sample = try await samples.next() {
			let time = sample.presentationTimeStamp
			if time.isValid, time < next {
				skipped = sample
				continue
			}
			if let skipped, time - skipped.presentationTimeStamp > minimumGap + minimumGap { try await sink.append(skipped) }
			skipped = nil
			if time.isValid { next = time + minimumGap }
			onSample(sample)
			try await sink.append(sample)
		}
		if let skipped { try await sink.append(skipped) }
	}

	private nonisolated static func size(_ url: URL) -> Int? {
		try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
	}
}

private typealias Samples = AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>

private nonisolated final class Frames {
	private let context = CIContext()
	private let orientation: CGAffineTransform
	private var last = 0.0

	init(_ transform: CGAffineTransform) {
		orientation = CGAffineTransform(a: transform.a, b: -transform.b, c: -transform.c, d: transform.d, tx: 0, ty: 0)
	}

	func next(_ sample: CMSampleBuffer) -> CGImage? {
		let now = ProcessInfo.processInfo.systemUptime
		guard now - last >= 1.0 / 15, let buffer = sample.imageBuffer else { return nil }
		last = now
		let image = CIImage(cvImageBuffer: buffer).transformed(by: orientation)
		let scaled = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: min(1, 640 / max(image.extent.width, image.extent.height))])
		return context.createCGImage(scaled, from: scaled.extent.integral)
	}
}
