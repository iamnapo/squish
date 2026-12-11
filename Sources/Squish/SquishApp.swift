import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@main
struct SquishApp: App {
	@NSApplicationDelegateAdaptor private var delegate: AppDelegate
	@AppStorage("showInDock") private var showInDock = true

	var body: some Scene {
		Window("Squish", id: "main") {
			ContentView(model: delegate.model)
		}
		.windowStyle(.hiddenTitleBar)
		.windowResizability(.contentSize)
		.defaultLaunchBehavior(showInDock && SMAppService.mainApp.status != .enabled ? .presented : .suppressed)

		Settings {
			SettingsView(model: delegate.model)
		}
	}
}

final class AppDelegate: NSObject, NSApplicationDelegate {
	let model = Model()
	private var statusItem: NSStatusItem?
	private let popover = NSPopover()

	static func showInDock(_ show: Bool) {
		let window = NSApp.keyWindow
		NSApp.setActivationPolicy(show ? .regular : .accessory)
		NSApp.activate()
		window?.makeKeyAndOrderFront(nil)
	}

	func applicationWillFinishLaunching(_ notification: Notification) {
		NSApp.setActivationPolicy(UserDefaults.standard.object(forKey: "showInDock") as? Bool ?? true ? .regular : .accessory)
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		NSApp.servicesProvider = self
		installStatusItem()
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		false
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		if let url = urls.first { model.start(url) }
	}

	@objc func squish(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
		if let url = MenuBarDrop.movie(in: pasteboard) { model.start(url) }
	}

	private func installStatusItem() {
		let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
		statusItem = item
		showStatusItem()
		Task {
			for await image in Observations({ self.model.menuBarIcon }) { item.button?.image = image }
		}
		Task {
			for await _ in NotificationCenter.default.messages(of: UserDefaults.self, for: .didChange) { showStatusItem() }
		}
		guard let button = item.button else { return }
		button.setAccessibilityLabel("Squish")
		button.target = self
		button.action = #selector(togglePopover)
		let drop = MenuBarDrop(frame: button.bounds)
		drop.onDrop = { [model] in model.start($0) }
		button.addSubview(drop)
		let content = NSHostingController(rootView: ContentView(model: model))
		content.sizingOptions = .preferredContentSize
		popover.contentViewController = content
		popover.behavior = .transient
	}

	private func showStatusItem() {
		statusItem?.isVisible = UserDefaults.standard.object(forKey: "showInMenuBar") as? Bool ?? true
	}

	@objc private func togglePopover(_ sender: NSStatusBarButton) {
		if popover.isShown {
			popover.performClose(sender)
		} else {
			NSApp.activate()
			popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
		}
	}
}

final class MenuBarDrop: NSView {
	var onDrop: ((URL) -> Void)?
	private var button: NSButton? { superview as? NSButton }

	override init(frame: NSRect) {
		super.init(frame: frame)
		autoresizingMask = [.width, .height]
		registerForDraggedTypes([.fileURL])
	}

	required init?(coder: NSCoder) { nil }

	static func movie(in pasteboard: NSPasteboard) -> URL? {
		pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.movie.identifier]])?.first as? URL
	}

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
		guard Self.movie(in: sender.draggingPasteboard) != nil else { return [] }
		button?.highlight(true)
		return .copy
	}

	override func draggingExited(_ sender: NSDraggingInfo?) {
		button?.highlight(false)
	}

	override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
		button?.highlight(false)
		guard let url = Self.movie(in: sender.draggingPasteboard) else { return false }
		onDrop?(url)
		return true
	}
}
