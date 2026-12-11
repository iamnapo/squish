import SwiftUI

@main
struct RenderIcon {
	@MainActor
	static func main() throws {
		let folder = URL(filePath: CommandLine.arguments[1])
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		for points in [16, 32, 128, 256, 512] {
			for scale in [1, 2] {
				let renderer = ImageRenderer(content: Logo(size: CGFloat(points)))
				renderer.scale = CGFloat(scale)
				let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
				try png.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
			}
		}
	}
}
