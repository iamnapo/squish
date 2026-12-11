// swift-tools-version: 6.2
import PackageDescription

let package = Package(
	name: "Squish",
	platforms: [.macOS(.v26)],
	targets: [
		.executableTarget(name: "Squish", swiftSettings: [
			.defaultIsolation(MainActor.self),
			.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
			.enableUpcomingFeature("InferIsolatedConformances"),
		]),
		.testTarget(name: "SquishTests", dependencies: ["Squish"]),
	]
)
