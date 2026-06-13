import SwiftUI

extension LabelPosition {

	public var alignment: Alignment {
		switch self {
		case .topLeading: .topLeading
		case .topTrailing: .topTrailing
		case .bottomLeading: .bottomLeading
		case .bottomTrailing: .bottomTrailing
		case .top: .top
		case .bottom: .bottom
		case .leading: .leading
		case .trailing: .trailing
		case .center: .center
		}
	}

	public init(from alignment: Alignment) {
		switch alignment {
		case .topLeading: self = .topLeading
		case .topTrailing: self = .topTrailing
		case .bottomLeading: self = .bottomLeading
		case .bottomTrailing: self = .bottomTrailing
		case .top: self = .top
		case .bottom: self = .bottom
		case .leading: self = .leading
		case .trailing: self = .trailing
		case .center: self = .center
		default:
			assertionFailure("Unknown alignment: \(alignment). Add case to LabelPosition.")
			self = .topTrailing
		}
	}
}

public enum SourceMapPalette {
	public static let colors: [Color] = [
		Color(red: 0.90, green: 0.30, blue: 0.30),
		Color(red: 0.30, green: 0.75, blue: 0.40),
		Color(red: 0.30, green: 0.50, blue: 0.90),
		Color(red: 0.70, green: 0.40, blue: 0.85),
		Color(red: 0.90, green: 0.75, blue: 0.20),
		Color(red: 0.95, green: 0.55, blue: 0.20),
		Color(red: 0.50, green: 0.80, blue: 0.85),
		Color(red: 0.85, green: 0.45, blue: 0.65),
		Color(red: 0.55, green: 0.70, blue: 0.35),
		Color(red: 0.65, green: 0.55, blue: 0.45),
		Color(red: 0.40, green: 0.65, blue: 0.75),
		Color(red: 0.80, green: 0.60, blue: 0.80),
	]

	public static func color(at index: Int) -> Color {
		colors[index % colors.count]
	}
}
