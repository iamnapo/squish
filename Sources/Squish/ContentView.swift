import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
	@Bindable var model: Model
	@State private var targeted = false

	var body: some View {
		VStack(spacing: 20) {
			ZStack {
				switch model.phase {
				case .idle: IdleView(model: model, targeted: targeted).transition(.blurReplace)
				case .working: WorkingView(model: model).transition(.blurReplace)
				case let .done(result): DoneView(model: model, result: result).id(result).transition(.blurReplace)
				case let .failed(message): FailedView(model: model, message: message).transition(.blurReplace)
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)

			SizePicker(megabytes: $model.megabytes)
				.disabled(model.isWorking)
				.opacity(model.isWorking ? 0.4 : 1)
		}
		.padding(24)
		.frame(width: 420, height: 480)
		.overlay(alignment: .topTrailing) { SettingsMenu().padding(.top, 6).padding(.trailing, 10).ignoresSafeArea() }
		.background { Backdrop() }
		.foregroundStyle(Brand.text, Brand.secondaryText)
		.tint(Brand.accent)
		.fontDesign(.rounded)
		.animation(.spring(duration: 0.5), value: model.phase)
		.dropDestination(for: URL.self) { urls, _ in
			guard !model.isWorking, let url = urls.first, UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true else { return false }
			model.start(url)
			return true
		} isTargeted: { targeted = $0 }
	}
}

struct SettingsMenu: View {
	@Environment(\.openSettings) private var openSettings

	var body: some View {
		Menu {
			Button("Settings…") {
				NSApp.activate()
				openSettings()
			}
			Divider()
			Button("Quit Squish") { NSApp.terminate(nil) }
		} label: {
			Image(systemName: "gearshape")
		}
		.menuStyle(.borderlessButton)
		.menuIndicator(.hidden)
		.fixedSize()
		.foregroundStyle(.secondary)
		.help("Settings")
	}
}

struct IdleView: View {
	let model: Model
	var targeted: Bool
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var hovering = false
	@State private var entered = Self.introduced
	private static var introduced = false

	var body: some View {
		VStack(spacing: 18) {
			Button { model.choose() } label: { zone }
				.buttonStyle(.plain)
				.keyboardShortcut("o")
				.onHover { hovering = $0 }
			if !model.recents.isEmpty {
				VStack(alignment: .leading, spacing: 8) {
					Text("Recent recordings")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
					HStack(spacing: 10) {
						ForEach(model.recents, id: \.self) { url in
							RecentTile(url: url) { model.start(url) }
						}
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
		}
		.task { model.loadRecents() }
	}

	private var zone: some View {
		VStack(spacing: 12) {
			Logo(size: model.recents.isEmpty ? 112 : 84)
				.phaseAnimator(reduceMotion ? [false] : [false, true]) { logo, up in
					logo.offset(y: up ? -5 : 0)
				} animation: { _ in .easeInOut(duration: 1.8) }
				.scaleEffect(x: targeted ? 1.16 : 1, y: targeted ? 0.8 : 1, anchor: .bottom)
				.animation(.spring(response: 0.3, dampingFraction: 0.42), value: targeted)
				.scaleEffect(entered ? 1 : 0.3)
				.opacity(entered ? 1 : 0)
				.animation(.spring(response: 0.55, dampingFraction: 0.5).delay(0.1), value: entered)
			Group {
				Text(targeted ? "Let go to squish it" : "Drop a screen recording")
					.font(.title3.weight(.semibold))
					.contentTransition(.opacity)
				Text("or click to choose one")
					.font(.callout)
					.foregroundStyle(.secondary)
			}
			.offset(y: entered ? 0 : 10)
			.opacity(entered ? 1 : 0)
			.animation(.easeOut(duration: 0.5).delay(0.3), value: entered)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Brand.gradient.opacity(targeted ? 0.14 : hovering ? 0.06 : 0), in: .rect(cornerRadius: 20, style: .continuous))
		.overlay { MarchingBorder(active: targeted, hovering: hovering) }
		.contentShape(.rect)
		.animation(.easeOut(duration: 0.2), value: hovering)
		.animation(.easeOut(duration: 0.2), value: targeted)
		.onAppear {
			Self.introduced = true
			entered = true
		}
		.transaction { if reduceMotion { $0.animation = nil } }
	}
}

struct RecentTile: View {
	let url: URL
	let action: () -> Void
	@State private var image: CGImage?
	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			VStack(alignment: .leading, spacing: 6) {
				Thumbnail(image: image, width: 114, height: 70, radius: 10)
					.overlay {
						if hovering {
							ZStack {
								Color.black.opacity(0.35)
								Text("Squish")
									.font(.caption.weight(.bold))
									.foregroundStyle(.white)
									.padding(.horizontal, 10)
									.padding(.vertical, 4)
									.background(Brand.accent, in: .capsule)
							}
							.clipShape(.rect(cornerRadius: 10, style: .continuous))
							.transition(.opacity)
						}
					}
				Text(caption)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			.scaleEffect(hovering ? 1.04 : 1)
		}
		.buttonStyle(.plain)
		.onHover { hovering = $0 }
		.animation(.spring(duration: 0.25), value: hovering)
		.task(id: url) { image = await Model.thumbnail(url) }
		.help(url.lastPathComponent)
	}

	private var caption: String {
		let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
		let age = (values?.creationDate).map { $0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)) } ?? ""
		let size = Int64(values?.fileSize ?? 0).formatted(.byteCount(style: .file))
		return "\(age) · \(size)"
	}
}

struct WorkingView: View {
	let model: Model
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		VStack(spacing: 22) {
			Thumbnail(image: reduceMotion ? model.thumbnail : model.preview ?? model.thumbnail)
				.background { Glow() }
			VStack(spacing: 10) {
				Text(model.input?.lastPathComponent ?? "")
					.font(.headline)
					.lineLimit(1)
					.truncationMode(.middle)
				ProgressBar(value: model.progress)
				HStack {
					Text(model.attempt > 0 ? "Squishing a bit harder…" : "Squishing…")
					Text(model.progress, format: .percent.precision(.fractionLength(0)))
						.foregroundStyle(.secondary)
						.contentTransition(.numericText(value: model.progress))
					Spacer()
					Text(remaining)
						.foregroundStyle(.secondary)
				}
				.font(.callout)
				.monospacedDigit()
				.animation(.default, value: model.progress)
			}
			.frame(width: 300)
			Button("Cancel") { model.cancel() }
				.buttonStyle(.glass).tint(nil)
				.keyboardShortcut(.cancelAction)
		}
	}

	private var remaining: String {
		guard model.progress > 0.03 else { return "" }
		let left = Date.now.timeIntervalSince(model.started) * (1 - model.progress) / model.progress
		return "about \(Duration.seconds(left).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated, maximumUnitCount: 1))) left"
	}
}

struct DoneView: View {
	let model: Model
	let result: URL
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var shown: Int64 = 0
	@State private var appeared = false

	var body: some View {
		VStack(spacing: 20) {
			Thumbnail(image: model.thumbnail)
				.overlay {
					LoopingPreview(url: result)
						.clipShape(.rect(cornerRadius: 16, style: .continuous))
						.allowsHitTesting(false)
				}
				.overlay(alignment: .topTrailing) {
					Image(systemName: "checkmark.circle.fill")
						.font(.system(size: 38))
						.symbolRenderingMode(.palette)
						.foregroundStyle(.white, Brand.accent)
						.shadow(color: .black.opacity(0.2), radius: 6, y: 3)
						.symbolEffect(.bounce, value: appeared)
						.background { if appeared && !reduceMotion { Burst() } }
						.offset(x: 14, y: -14)
				}
				.keyframeAnimator(initialValue: 1.0, trigger: appeared && !reduceMotion) { content, squash in
					content.scaleEffect(x: 2 - squash, y: squash, anchor: .bottom)
				} keyframes: { _ in
					CubicKeyframe(0.88, duration: 0.12)
					SpringKeyframe(1, duration: 0.8, spring: .init(response: 0.45, dampingRatio: 0.4))
				}
				.onDrag { NSItemProvider(contentsOf: result) ?? NSItemProvider() }
				.help("Drag into Slack, GitLab, …")
			VStack(spacing: 4) {
				Text(shown.formatted(.byteCount(style: .file)))
					.font(.system(size: 34, weight: .bold, design: .rounded))
					.contentTransition(.numericText(value: Double(shown)))
				Text(subtitle)
					.foregroundStyle(.secondary)
			}
			HStack(spacing: 10) {
				Button { model.copy() } label: {
					Label(model.copied ? "Copied" : "Copy", systemImage: model.copied ? "checkmark" : "doc.on.doc")
						.contentTransition(.symbolEffect(.replace))
						.frame(minWidth: 96)
				}
				.buttonStyle(.glassProminent)
				.keyboardShortcut("c")
				.help(model.copied ? "On your clipboard, paste it anywhere" : "Copy to the clipboard")
				.animation(.default, value: model.copied)
				Button { NSWorkspace.shared.activateFileViewerSelecting([result]) } label: {
					Label("Show in Finder", systemImage: "folder")
				}
				.buttonStyle(.glass).tint(nil)
				ShareLink(item: result) {
					Label("Share", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
				}
				.buttonStyle(.glass).tint(nil)
				.help("Share")
			}
			.controlSize(.large)
			Button("Squish another") { model.reset() }
				.buttonStyle(.plain)
				.foregroundStyle(Brand.link)
				.font(.callout)
		}
		.task {
			shown = Self.bytes(model.input)
			appeared = true
			try? await Task.sleep(for: .milliseconds(350))
			withAnimation(.smooth(duration: 0.9)) { shown = Self.bytes(result) }
		}
	}

	private var subtitle: String {
		let original = Self.bytes(model.input)
		guard result != model.input, original > 0 else { return "Already small enough, nothing to squish" }
		let saved = 1 - Double(Self.bytes(result)) / Double(original)
		let took = Duration.seconds(max(1, model.elapsed.rounded())).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
		return "\(saved.formatted(.percent.precision(.fractionLength(0)))) smaller than the original \(original.formatted(.byteCount(style: .file))), in \(took)"
	}

	private static func bytes(_ url: URL?) -> Int64 {
		Int64((try? url?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
	}
}

struct FailedView: View {
	let model: Model
	let message: String

	var body: some View {
		VStack(spacing: 18) {
			Image(systemName: "exclamationmark.triangle.fill")
				.font(.system(size: 48))
				.foregroundStyle(Brand.colors[1].gradient)
				.symbolEffect(.bounce, value: message)
			Text(message)
				.multilineTextAlignment(.center)
				.textSelection(.enabled)
			Button("Try again") { model.reset() }
				.buttonStyle(.glass).tint(nil)
		}
	}
}

struct SizePicker: View {
	@Binding var megabytes: Int
	@Namespace private var namespace
	@State private var editing = false
	private let presets = [10, 25, 50, 100]

	var body: some View {
		HStack(spacing: 2) {
			ForEach(presets, id: \.self) { preset in
				chip("\(preset) MB", selected: megabytes == preset) { megabytes = preset }
			}
			chip(presets.contains(megabytes) ? "Custom" : "\(megabytes) MB", selected: !presets.contains(megabytes)) { editing = true }
				.popover(isPresented: $editing, arrowEdge: .bottom) {
					HStack {
						TextField("Size", value: $megabytes, format: .number)
							.frame(width: 64)
							.multilineTextAlignment(.trailing)
							.onSubmit { editing = false }
						Text("MB")
					}
					.padding(12)
				}
		}
		.padding(3)
		.glassEffect(in: .capsule)
		.animation(.spring(duration: 0.35, bounce: 0.3), value: megabytes)
	}

	private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title)
				.font(.callout.weight(.medium))
				.monospacedDigit()
				.foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
				.padding(.horizontal, 13)
				.padding(.vertical, 6)
				.background {
					if selected {
						Capsule()
							.fill(Brand.accent)
							.shadow(color: Brand.accent.opacity(0.35), radius: 6, y: 2)
							.matchedGeometryEffect(id: "selection", in: namespace)
					}
				}
				.contentShape(.capsule)
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(selected ? .isSelected : [])
	}
}

struct Thumbnail: View {
	var image: CGImage?
	var width: CGFloat = 256
	var height: CGFloat = 160
	var radius: CGFloat = 16

	var body: some View {
		ZStack {
			Rectangle().fill(Brand.surface)
			if let image {
				Image(decorative: image, scale: 1)
					.resizable()
					.scaledToFill()
					.transition(.opacity)
			}
		}
		.frame(width: width, height: height)
		.clipShape(.rect(cornerRadius: radius, style: .continuous))
		.overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.primary.opacity(0.1)) }
		.shadow(color: .black.opacity(0.18), radius: 12, y: 6)
		.animation(.easeOut(duration: 0.3), value: image != nil)
	}
}

struct ProgressBar: View {
	var value: Double
	var height: CGFloat = 8

	var body: some View {
		Capsule()
			.fill(Brand.surface)
			.overlay(alignment: .leading) {
				GeometryReader { geometry in
					Capsule()
						.fill(Brand.line)
						.frame(width: max(geometry.size.height, geometry.size.width * value))
				}
			}
			.frame(height: height)
			.animation(.easeOut(duration: 0.4), value: value)
	}
}

struct Glow: View {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		TimelineView(.animation(paused: reduceMotion)) { context in
			RoundedRectangle(cornerRadius: 20, style: .continuous)
				.fill(AngularGradient(
					colors: Brand.colors + [Brand.colors[0]],
					center: .center,
					angle: .degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90)
				))
				.padding(-6)
				.blur(radius: 18)
				.opacity(0.75)
		}
	}
}

struct MarchingBorder: View {
	var active: Bool
	var hovering: Bool
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		TimelineView(.animation(paused: !active || reduceMotion)) { context in
			RoundedRectangle(cornerRadius: 20, style: .continuous)
				.strokeBorder(
					active ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.secondaryText.opacity(hovering ? 0.6 : 0.3)),
					style: StrokeStyle(lineWidth: 2, dash: [8, 6], dashPhase: active && !reduceMotion ? -context.date.timeIntervalSinceReferenceDate * 30 : 0)
				)
		}
	}
}

struct Burst: View {
	struct Spark {
		var angle: Double
		var distance: Double
		var size: Double
		var color: Color
	}

	@State private var start = Date.now
	@State private var finished = false
	@State private var sparks = (0..<22).map { index in
		Spark(
			angle: Double(index) / 22 * 2 * .pi + .random(in: -0.12...0.12),
			distance: .random(in: 46...96),
			size: .random(in: 4...9),
			color: (Brand.colors + [Brand.accent])[index % 4]
		)
	}

	var body: some View {
		TimelineView(.animation(paused: finished)) { context in
			Canvas { canvas, size in
				let progress = min(context.date.timeIntervalSince(start) / 0.8, 1)
				let travel = 1 - pow(1 - progress, 3)
				canvas.opacity = 1 - progress * progress
				for spark in sparks {
					let radius = spark.size * (1 - progress / 2) / 2
					let x = size.width / 2 + cos(spark.angle) * spark.distance * travel
					let y = size.height / 2 + sin(spark.angle) * spark.distance * travel
					canvas.fill(Circle().path(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(spark.color))
				}
			}
		}
		.frame(width: 210, height: 210)
		.allowsHitTesting(false)
		.accessibilityHidden(true)
		.task {
			try? await Task.sleep(for: .seconds(0.8))
			finished = true
		}
	}
}

struct DockTile: View {
	let progress: Double

	var body: some View {
		Image(nsImage: NSApp.applicationIconImage)
			.resizable()
			.overlay(alignment: .bottom) {
				ProgressBar(value: progress, height: 14)
					.padding(1.5)
					.background(.white, in: .capsule)
					.shadow(color: .black.opacity(0.3), radius: 3, y: 1)
					.padding(.horizontal, 22)
					.padding(.bottom, 18)
			}
	}
}

struct Backdrop: View {
	var body: some View {
		Brand.gradient
			.opacity(0.14)
			.mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center))
			.background(Brand.background)
			.ignoresSafeArea()
	}
}

struct LoopingPreview: NSViewRepresentable {
	let url: URL

	func makeNSView(context: Context) -> PlayerView {
		PlayerView(url: url)
	}

	func updateNSView(_ view: PlayerView, context: Context) {}

	final class PlayerView: NSView {
		private let player = AVQueuePlayer()
		private var looper: AVPlayerLooper?

		init(url: URL) {
			super.init(frame: .zero)
			let playerLayer = AVPlayerLayer(player: player)
			playerLayer.videoGravity = .resizeAspectFill
			layer = playerLayer
			wantsLayer = true
			player.isMuted = true
			looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
			player.play()
		}

		required init?(coder: NSCoder) { nil }

		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			NotificationCenter.default.removeObserver(self)
			guard let window else { return }
			NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
		}

		@objc private func occlusionChanged() {
			window?.occlusionState.contains(.visible) == true ? player.play() : player.pause()
		}
	}
}
