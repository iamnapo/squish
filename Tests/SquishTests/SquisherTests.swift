import AVFoundation
import Foundation
import Testing
@testable import Squish

private let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }

private func temporaryFolder() throws -> URL {
	let folder = FileManager.default.temporaryDirectory.appending(path: "squish-test-\(UUID().uuidString)")
	try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	return folder
}

private func generate(_ arguments: [String]) throws {
	let process = try Process.run(URL(filePath: ffmpeg!), arguments: ["-v", "error"] + arguments)
	process.waitUntilExit()
	try #require(process.terminationStatus == 0)
}

private func busyRecording(in folder: URL) throws -> URL {
	let input = folder.appending(path: "in.mov")
	try generate([
		"-f", "lavfi", "-i", "testsrc2=size=2001x1001:rate=60:duration=20", "-f", "lavfi", "-i", "sine=duration=20",
		"-c:v", "libx264", "-preset", "ultrafast", "-crf", "10", "-c:a", "aac", input.path,
	])
	return input
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func landsJustUnderTarget() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }

	var last = 0.0
	var frames = 0
	let output = try await Squisher().squish(busyRecording(in: folder), to: 8) { value, _ in last = value } preview: { _ in frames += 1 }

	let size = try #require(output.resourceValues(forKeys: [.fileSizeKey]).fileSize)
	let asset = AVURLAsset(url: output)
	let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
	#expect(output.lastPathComponent == "in-8MB.mp4")
	#expect((5_600_000...8_000_000).contains(size))
	#expect(try await video.load(.naturalSize) == CGSize(width: 1920, height: 960))
	#expect(try await video.load(.nominalFrameRate) <= 30.5)
	#expect(try await !asset.loadTracks(withMediaType: .audio).isEmpty)
	#expect(last > 0.95)
	#expect(frames > 0)
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func fitsATinyTarget() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }

	let output = try await Squisher().squish(busyRecording(in: folder), to: 2) { _, _ in }

	let size = try #require(output.resourceValues(forKeys: [.fileSizeKey]).fileSize)
	let video = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
	let dimensions = try await video.load(.naturalSize)
	#expect(size <= 2_000_000)
	#expect(Int(dimensions.width) % 2 == 0 && Int(dimensions.height) % 2 == 0)
}

@Test
func shrinksResolutionOnlyWhenBitrateStopsHelping() {
	let first = Squisher.retry(size: 3_000_000, previous: nil, limit: 2_000_000, bitrate: 600_000, width: 1920)
	#expect(first.width == 1920 && first.bitrate < 600_000)
	#expect(Squisher.retry(size: 2_400_000, previous: 3_000_000, limit: 2_000_000, bitrate: 400_000, width: 1920).width == 1920)
	#expect(Squisher.retry(size: 2_900_000, previous: 3_000_000, limit: 2_000_000, bitrate: 400_000, width: 1920).width < 1920)
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func cancelStopsAndCleansUp() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let input = try busyRecording(in: folder)
	let earlier = folder.appending(path: "in-8MB.mp4")
	try Data("earlier".utf8).write(to: earlier)
	let squisher = Squisher()

	await #expect(throws: CancellationError.self) {
		try await squisher.squish(input, to: 8) { value, _ in if value > 0.2 { squisher.cancel() } }
	}
	#expect(try Data(contentsOf: earlier) == Data("earlier".utf8))
	#expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["in-8MB.mp4", "in.mov"])
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func numbersATakenNameLikeFinder() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let input = folder.appending(path: "in.mov")
	try generate(["-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-crf", "1", input.path])
	let taken = ["in-1MB.mp4", "in-1MB 2.mp4"].map { folder.appending(path: $0) }
	for file in taken { try Data("earlier".utf8).write(to: file) }

	let output = try await Squisher().squish(input, to: 1) { _, _ in }

	#expect(output.lastPathComponent == "in-1MB 3.mp4")
	for file in taken { #expect(try Data(contentsOf: file) == Data("earlier".utf8)) }
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func keepsTheLastFrameBeforeAPause() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let input = folder.appending(path: "in.mov")
	try generate([
		"-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=60:duration=6", "-vf", "select='lte(n,11)+between(n,300,311)'", "-fps_mode", "vfr",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-crf", "1", input.path,
	])

	let output = try await Squisher().squish(input, to: 1) { _, _ in }

	let asset = AVURLAsset(url: output)
	let reader = try AVAssetReader(asset: asset)
	let track = AVAssetReaderTrackOutput(track: try #require(try await asset.loadTracks(withMediaType: .video).first), outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
	reader.add(track)
	reader.startReading()
	var frames: [Int] = []
	while let sample = track.copyNextSampleBuffer() { frames.append(Int((sample.presentationTimeStamp.seconds * 60).rounded())) }
	#expect(frames == [0, 2, 4, 6, 8, 10, 11, 300, 302, 304, 306, 308, 310, 311])
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func keepsAScaledDownRotatedVideoInItsFrame() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let flat = folder.appending(path: "flat.mov")
	let input = folder.appending(path: "in.mov")
	try generate(["-f", "lavfi", "-i", "testsrc2=size=3840x2160:rate=30:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-crf", "1", flat.path])
	try generate(["-display_rotation", "90", "-i", flat.path, "-c", "copy", input.path])

	let output = try await Squisher().squish(input, to: 2) { _, _ in }

	let video = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
	let (size, transform) = try await video.load(.naturalSize, .preferredTransform)
	#expect(CGRect(origin: .zero, size: size).applying(transform) == CGRect(x: 0, y: 0, width: 1080, height: 1920))
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func mixesEveryAudioTrackAtLowSampleRates() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let input = folder.appending(path: "in.mov")
	try generate([
		"-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=4", "-f", "lavfi", "-i", "anullsrc=r=16000:cl=mono", "-f", "lavfi", "-i", "sine=duration=4",
		"-map", "0", "-map", "1", "-map", "2", "-disposition:a", "default", "-t", "4",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-crf", "1", "-c:a", "pcm_s16le", "-ar", "16000", "-ac", "1", input.path,
	])

	let file = try AVAudioFile(forReading: try await Squisher().squish(input, to: 1) { _, _ in })
	let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
	try file.read(into: buffer)
	let peak = UnsafeBufferPointer(start: buffer.floatChannelData?[0], count: Int(buffer.frameLength)).max() ?? 0
	#expect(peak > 0.05)
}

@Test(.enabled(if: ffmpeg != nil, "needs ffmpeg to generate test videos"))
@MainActor
func rejectsImpossibleTarget() async throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	let input = folder.appending(path: "in.mov")
	try generate(["-f", "lavfi", "-i", "testsrc2=size=320x240:rate=10:duration=60", "-c:v", "libx264", "-crf", "1", "-g", "1", input.path])

	await #expect(throws: SquishError.self) { try await Squisher().squish(input, to: 1) { _, _ in } }
}

@Test
func recentRecordingsSkipsOutputsAndOtherFiles() throws {
	let folder = try temporaryFolder()
	defer { try? FileManager.default.removeItem(at: folder) }
	for name in ["old.mov", "new.mov", "new-10MB.mp4", "new-10MB 2.mp4", "notes.txt"] {
		FileManager.default.createFile(atPath: folder.appending(path: name).path, contents: Data())
		Thread.sleep(forTimeInterval: 0.05)
	}

	#expect(Model.recentRecordings(in: folder).map(\.lastPathComponent) == ["new.mov", "old.mov"])
}
