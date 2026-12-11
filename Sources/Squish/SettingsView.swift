import ServiceManagement
import SwiftUI

struct SettingsView: View {
	let model: Model
	@AppStorage("showInMenuBar") private var showInMenuBar = true
	@AppStorage("showInDock") private var showInDock = true
	@AppStorage("playSound") private var playSound = true
	@AppStorage("saveTo") private var saveTo = "original"
	@AppStorage("copyWhenDone") private var copyWhenDone = true
	@AppStorage("recordingsFolder") private var recordingsFolder: URL?
	@State private var loginStatus = SMAppService.mainApp.status
	@State private var loginError: String?
	@Environment(\.dismissWindow) private var dismissWindow
	@Environment(\.appearsActive) private var appearsActive

	var body: some View {
		Form {
			Section {
				HStack(spacing: 14) {
					Logo(size: 56)
					VStack(alignment: .leading, spacing: 2) {
						Text("Squish").font(.title2.weight(.bold))
						Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
							.foregroundStyle(.secondary)
					}
					Spacer()
					HStack(spacing: 12) {
						Link("iamnapo.me", destination: URL(string: "https://iamnapo.me")!)
						Link("GitHub", destination: URL(string: "https://github.com/iamnapo/squish")!)
					}
					.foregroundStyle(Brand.link)
				}
			}

			Section("General") {
				Toggle("Open at login", isOn: Binding(get: { loginStatus != .notRegistered && loginStatus != .notFound }, set: { setOpenAtLogin($0) }))
				if loginStatus == .requiresApproval {
					LabeledContent("Allow Squish under Login Items to finish turning this on.") {
						Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
					}
					.font(.callout)
				}
				if let loginError {
					Text(loginError).font(.callout).foregroundStyle(.red)
				}
				Toggle("Show in menu bar", isOn: $showInMenuBar)
					.disabled(!showInDock)
				Toggle("Show in Dock", isOn: $showInDock)
					.disabled(!showInMenuBar)
					.onChange(of: showInDock) { _, show in
						if !show { dismissWindow(id: "main") }
						AppDelegate.showInDock(show)
					}
				Toggle("Play a sound when done in the background", isOn: $playSound)
			}

			Section("Files") {
				Picker("Save squished videos", selection: $saveTo) {
					Text("Next to the original").tag("original")
					Text("In Downloads").tag("downloads")
				}
				Toggle("Copy squished videos to the clipboard", isOn: $copyWhenDone)
				LabeledContent("Recent recordings from") {
					HStack {
						Text(NSString(string: Model.recordingsFolder.path).abbreviatingWithTildeInPath)
							.foregroundStyle(.secondary)
							.lineLimit(1)
							.truncationMode(.middle)
						if recordingsFolder != nil {
							Button("Reset") { setRecordingsFolder(nil) }
						}
						Button("Change…", action: chooseRecordingsFolder)
					}
				}
			}
		}
		.formStyle(.grouped)
		.frame(width: 480)
		.fixedSize(horizontal: false, vertical: true)
		.tint(Brand.accent)
		.fontDesign(.rounded)
		.onChange(of: appearsActive) { if appearsActive { loginStatus = SMAppService.mainApp.status } }
	}

	private func setOpenAtLogin(_ on: Bool) {
		do {
			if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
			loginError = nil
		} catch {
			loginError = error.localizedDescription
		}
		loginStatus = SMAppService.mainApp.status
	}

	private func chooseRecordingsFolder() {
		let panel = NSOpenPanel()
		panel.canChooseFiles = false
		panel.canChooseDirectories = true
		panel.directoryURL = Model.recordingsFolder
		guard panel.runModal() == .OK, let url = panel.url else { return }
		setRecordingsFolder(url)
	}

	private func setRecordingsFolder(_ url: URL?) {
		recordingsFolder = url
		model.loadRecents()
	}
}
