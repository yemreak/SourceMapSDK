import CoreGraphics

public enum InspectionState: Sendable {
	case off
	case hover
	case showAll

	public mutating func cycle() {
		switch self {
		case .off: self = .hover
		case .hover: self = .showAll
		case .showAll: self = .off
		}
	}
}

public enum LabelPosition: Sendable {
	case topLeading
	case topTrailing
	case bottomLeading
	case bottomTrailing
	case top
	case bottom
	case leading
	case trailing
	case center

	public func labelOrigin(frame: CGRect, labelWidth: CGFloat, labelHeight: CGFloat) -> CGPoint {
		switch self {
		case .topLeading:      CGPoint(x: frame.minX + 3, y: frame.minY + 3)
		case .topTrailing:     CGPoint(x: frame.maxX - labelWidth - 3, y: frame.minY + 3)
		case .bottomTrailing:  CGPoint(x: frame.maxX - labelWidth - 3, y: frame.maxY - labelHeight - 3)
		case .bottomLeading:   CGPoint(x: frame.minX + 3, y: frame.maxY - labelHeight - 3)
		case .top:             CGPoint(x: frame.midX - labelWidth / 2, y: frame.minY + 3)
		case .bottom:          CGPoint(x: frame.midX - labelWidth / 2, y: frame.maxY - labelHeight - 3)
		case .trailing:        CGPoint(x: frame.maxX - labelWidth - 3, y: frame.midY - labelHeight / 2)
		case .leading:         CGPoint(x: frame.minX + 3, y: frame.midY - labelHeight / 2)
		case .center:          CGPoint(x: frame.midX - labelWidth / 2, y: frame.midY - labelHeight / 2)
		}
	}
}

public struct SourceMapFrame: Equatable, Sendable {
	public let name: String
	public let rect: CGRect
	public let position: LabelPosition
	public let source: String

	public init(name: String, rect: CGRect, position: LabelPosition, source: String) {
		self.name = name
		self.rect = rect
		self.position = position
		self.source = source
	}
}

public enum HitChainCalculator {
	public static func chain(at point: CGPoint, in frames: [String: SourceMapFrame]) -> [String] {
		frames
			.filter { $0.value.rect.contains(point) }
			.sorted { a, b in
				let areaA = a.value.rect.width * a.value.rect.height
				let areaB = b.value.rect.width * b.value.rect.height
				if areaA != areaB { return areaA < areaB }
				return a.key < b.key
			}
			.map(\.key)
	}
}

public enum LabelNudgeCalculator {
	private struct Pill: Comparable {
		let key: String
		var rect: CGRect
		static func < (lhs: Pill, rhs: Pill) -> Bool {
			if abs(lhs.rect.minY - rhs.rect.minY) > 2 { return lhs.rect.minY < rhs.rect.minY }
			return lhs.rect.minX < rhs.rect.minX
		}
	}

	public static func nudgeAll(frames: [String: SourceMapFrame]) -> [String: CGFloat] {
		guard frames.count > 1 else { return [:] }

		let labelH: CGFloat = 16
		let charW: CGFloat = 6.0
		let padH: CGFloat = 14
		let gap: CGFloat = 2

		var pills: [Pill] = []
		for (key, f) in frames {
			let w = CGFloat(f.name.count) * charW + padH
			let origin = f.position.labelOrigin(frame: f.rect, labelWidth: w, labelHeight: labelH)
			pills.append(Pill(key: key, rect: CGRect(x: origin.x, y: origin.y, width: w, height: labelH)))
		}

		pills.sort()

		var offsets: [String: CGFloat] = [:]
		var placed: [CGRect] = []

		for pill in pills {
			var dy: CGFloat = 0
			for _ in 0..<15 {
				let candidate = pill.rect.offsetBy(dx: 0, dy: dy)
				let overlaps = placed.contains { $0.insetBy(dx: -gap, dy: -gap).intersects(candidate) }
				if !overlaps { break }
				dy += labelH + gap + 2
			}
			offsets[pill.key] = dy
			placed.append(pill.rect.offsetBy(dx: 0, dy: dy))
		}

		return offsets
	}
}
