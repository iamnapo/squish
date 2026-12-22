import AVFoundation
import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class Model {
	enum Phase: Equatable {
		case idle
		case working
		case done(URL)
		case failed(String)
	}

	var phase = Phase.idle { didSet { updateDock() } }
	var input: URL?
	var thumbnail: CGImage?
	var preview: CGImage?
	var progress = 0.0 { didSet { updateDock() } }
	var attempt = 0
	var started = Date.now
	var elapsed: TimeInterval = 0
	var copied = false
	var recents: [URL] = []
	var megabytes = UserDefaults.standard.object(forKey: "megabytes") as? Int ?? 10 {
		didSet {
			if megabytes < 1 { megabytes = 1 }
			if megabytes > 100_000 { megabytes = 100_000 }
			UserDefaults.standard.set(megabytes, forKey: "megabytes")
		}
	}

	@ObservationIgnored private var squisher: Squisher?
	private var step = -1
	@ObservationIgnored private var watched: URL?
	@ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

	var isWorking: Bool { phase == .working }

	var menuBarIcon: NSImage {
		let renderer = ImageRenderer(content: MenuBarGlyph(progress: step < 0 ? nil : Double(step) / 100).foregroundStyle(.black))
		renderer.scale = 2
		let image = renderer.nsImage ?? NSImage()
		image.isTemplate = true
		return image
	}

	func start(_ url: URL) {
		guard !isWorking, url.isFileURL else { return }
		let url = url.resolvingSymlinksInPath()
		let squisher = Squisher()
		self.squisher = squisher
		input = url
		thumbnail = nil
		preview = nil
		progress = 0
		attempt = 0
		copied = false
		started = .now
		let began = Date.now
		phase = .working
		Task {
			let image = await Self.thumbnail(url)
			if input == url { thumbnail = image }
		}
		Task {
			do {
				let result = try await squisher.squish(url, to: megabytes, into: Self.outputFolder) { fraction, attempt in
					guard attempt >= self.attempt else { return }
					if attempt > self.attempt {
						self.attempt = attempt
						self.started = .now
					}
					self.progress = fraction
				} preview: { self.preview = $0 }
				elapsed = Date.now.timeIntervalSince(began)
				phase = .done(result)
				if UserDefaults.standard.object(forKey: "copyWhenDone") as? Bool ?? true { copy() }
				NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
				notify(sound: "Glass")
			} catch is CancellationError {
				phase = .idle
			} catch {
				phase = .failed(error.localizedDescription)
				notify(sound: "Basso")
			}
		}
	}

	func cancel() {
		squisher?.cancel()
	}

	func reset() {
		phase = .idle
	}

	func copy() {
		guard case let .done(url) = phase else { return }
		NSPasteboard.general.clearContents()
		NSPasteboard.general.writeObjects([url as NSURL])
		copied = true
	}

	func choose() {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = [.movie]
		NSApp.activate()
		guard panel.runModal() == .OK, let url = panel.url else { return }
		start(url)
	}

	func loadRecents() {
		let folder = Self.recordingsFolder
		recents = Self.recentRecordings(in: folder)
		guard watched != folder else { return }
		watcher?.cancel()
		watched = nil
		let descriptor = open(folder.path, O_EVTONLY)
		guard descriptor >= 0 else { return }
		watched = folder
		let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
		source.setEventHandler { [weak self] in
			MainActor.assumeIsolated { self?.recents = Self.recentRecordings(in: folder) }
		}
		source.setCancelHandler { close(descriptor) }
		source.resume()
		watcher = source
	}

	private func updateDock() {
		let step = isWorking ? Int(progress * 100) : -1
		guard step != self.step else { return }
		self.step = step
		let tile = NSApp.dockTile
		if step < 0 {
			tile.contentView = nil
		} else {
			let view = NSHostingView(rootView: DockTile(progress: Double(step) / 100))
			view.frame.size = tile.size
			tile.contentView = view
		}
		tile.display()
	}

	private func notify(sound: String) {
		guard !NSApp.isActive else { return }
		if UserDefaults.standard.object(forKey: "playSound") as? Bool ?? true { NSSound(named: sound)?.play() }
		NSApp.requestUserAttention(.informationalRequest)
	}

	nonisolated static var outputFolder: URL? {
		UserDefaults.standard.string(forKey: "saveTo") == "downloads" ? .downloadsDirectory : nil
	}

	nonisolated static var recordingsFolder: URL {
		UserDefaults.standard.url(forKey: "recordingsFolder") ?? defaultRecordingsFolder
	}

	nonisolated static var defaultRecordingsFolder: URL {
		let location = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") ?? "~/Desktop"
		return URL(filePath: NSString(string: location).expandingTildeInPath)
	}

	nonisolated static func recentRecordings(in folder: URL, limit: Int = 3) -> [URL] {
		let keys: Set<URLResourceKey> = [.contentTypeKey, .creationDateKey]
		let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
		return files
			.compactMap { url -> (url: URL, created: Date)? in
				guard
					let values = try? url.resourceValues(forKeys: keys),
					values.contentType?.conforms(to: .movie) == true,
					url.deletingPathExtension().lastPathComponent.wholeMatch(of: #/.*-\d+MB( \d+)?/#) == nil
				else { return nil }
				return (url, values.creationDate ?? .distantPast)
			}
			.sorted { $0.created > $1.created }
			.prefix(limit)
			.map(\.url)
	}

	nonisolated static func thumbnail(_ url: URL) async -> CGImage? {
		let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
		generator.appliesPreferredTrackTransform = true
		generator.maximumSize = CGSize(width: 640, height: 640)
		return try? await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
	}
}
