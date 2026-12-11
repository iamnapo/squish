import AppKit
import SwiftUI

enum Brand {
	static let colors = [0x4A9B8F, 0xC17F59, 0xD4A84B].map { Color(nsColor: rgb($0)) }
	static let gradient = LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
	static let line = LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
	static let accent = Color(nsColor: rgb(0x0B7A6F))
	static let tile = LinearGradient(colors: [Color(nsColor: rgb(0x3EACA8)), accent], startPoint: .top, endPoint: .bottom)
	static let warm = LinearGradient(colors: [colors[1], colors[2]], startPoint: .topLeading, endPoint: .bottomTrailing)
	static let link = dynamic(light: 0xA1613C, dark: 0xD0905F)
	static let text = dynamic(light: 0x1A2024, dark: 0xFAF8F4)
	static let secondaryText = dynamic(light: 0x5C6B6A, dark: 0x8B9D9A)
	static let background = dynamic(light: 0xFAF8F4, dark: 0x1A2024)
	static let surface = dynamic(light: 0xF0EBE1, dark: 0x262E33)

	private static func rgb(_ hex: Int) -> NSColor {
		NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
	}

	private static func dynamic(light: Int, dark: Int) -> Color {
		Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(dark) : rgb(light) })
	}
}

struct Logo: View {
	var size: CGFloat

	var body: some View {
		ZStack {
			tile
			RoundedRectangle(cornerRadius: 56, style: .continuous)
				.fill(.white)
				.frame(width: 580, height: 340)
				.shadow(color: .black.opacity(0.22), radius: 30, y: 18)
			HStack(spacing: 16) {
				ForEach(0..<3) { _ in Circle().fill(.black.opacity(0.13)).frame(width: 30, height: 30) }
			}
			.offset(x: -200, y: -120)
			ZStack {
				Play().fill(Brand.warm)
				Play().stroke(Brand.warm, style: StrokeStyle(lineWidth: 36, lineJoin: .round))
			}
			.frame(width: 92, height: 106)
			.offset(x: 10, y: 18)
			chevron.offset(y: -258)
			chevron.rotationEffect(.degrees(180)).offset(y: 258)
		}
		.frame(width: 1024, height: 1024)
		.scaleEffect(size / 1024)
		.frame(width: size, height: size)
	}

	private var tile: some View {
		let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
		return shape
			.fill(Brand.tile)
			.overlay { shape.fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
			.overlay { shape.strokeBorder(.white.opacity(0.3), lineWidth: 3) }
			.frame(width: 824, height: 824)
			.shadow(color: .black.opacity(0.28), radius: 24, y: 14)
	}

	private var chevron: some View {
		Chevron()
			.stroke(.white, style: StrokeStyle(lineWidth: 46, lineCap: .round, lineJoin: .round))
			.frame(width: 170, height: 64)
	}
}

struct MenuBarGlyph: View {
	var progress: Double?

	var body: some View {
		Group {
			if let progress {
				ZStack {
					Circle().stroke(lineWidth: 2).opacity(0.3)
					Circle()
						.trim(from: 0, to: progress)
						.stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
						.rotationEffect(.degrees(-90))
				}
				.padding(2)
			} else {
				VStack(spacing: 3) {
					Chevron().stroke(style: line).frame(width: 7, height: 2)
					ZStack {
						RoundedRectangle(cornerRadius: 2.5, style: .continuous).stroke(lineWidth: 1.5)
						Play().fill().frame(width: 2.6, height: 3).offset(x: 0.3)
					}
					.frame(width: 15, height: 7)
					Chevron().stroke(style: line).rotationEffect(.degrees(180)).frame(width: 7, height: 2)
				}
			}
		}
		.frame(width: 18, height: 18)
	}

	private var line: StrokeStyle { StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round) }
}

struct Chevron: Shape {
	func path(in rect: CGRect) -> Path {
		Path { path in
			path.move(to: CGPoint(x: rect.minX, y: rect.minY))
			path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
			path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
		}
	}
}

struct Play: Shape {
	func path(in rect: CGRect) -> Path {
		Path { path in
			path.move(to: CGPoint(x: rect.minX, y: rect.minY))
			path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
			path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
			path.closeSubpath()
		}
	}
}
