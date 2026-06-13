import SwiftUI
import AppKit

@MainActor @Observable
public final class SourceMapGlobal {
	public static let shared = SourceMapGlobal()

	public let registry = InspectionRegistry()
	public private(set) var engine: SourceMapEngine!

	public private(set) var state: InspectionState = .off

	@ObservationIgnored private let windowScopes = NSMapTable<NSWindow, NSString>.weakToStrongObjects()
	@ObservationIgnored private var warnedOrphans: Set<String> = []

	@ObservationIgnored private var mouseScope: String?

	@ObservationIgnored private var legendCapableScopes: Set<String> = []

	@ObservationIgnored public var copyHandler: @MainActor (String) -> Void = { text in
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}

	public func state(for scope: String?) -> InspectionState {
		guard scope != nil else { return .off }
		return state
	}

	public var anyActive: Bool { state != .off }

	public func cycle() {
		state.cycle()
		engine.modeChanged(mode: state)
		if state == .off { mouseScope = nil }
		syncMonitor()
		syncHUD()
	}

	public func allOff() {
		state = .off
		engine.modeChanged(mode: .off)
		mouseScope = nil
		syncMonitor()
		syncHUD()
	}

	public func registerWindow(_ window: NSWindow, scope: String) {
		windowScopes.setObject(scope as NSString, forKey: window)
	}

	public func scope(of window: NSWindow) -> String? {
		windowScopes.object(forKey: window) as String?
	}

	public func registerLegendCapable(_ scope: String) {
		legendCapableScopes.insert(scope)
	}

	public func warnOrphan(_ name: String, source: String) {
		guard !warnedOrphans.contains(source) else { return }
		warnedOrphans.insert(source)
		print("source-map ORPHAN: .sourceMap(\"\(name)\") @ \(source) — sourceMapHost(scope) atası yok, annotation ölü")
	}

	private func syncMonitor() {
		if anyActive { engine.startScrollMonitor() } else { engine.stopScrollMonitor() }
	}

	public func noteMouseScope(_ scope: String?) {
		guard mouseScope != scope else { return }
		mouseScope = scope
		syncHUD()
	}

	private func syncHUD() {
		guard state != .off else {
			SourceMapHUD.shared.hide()
			return
		}
		if let s = mouseScope, legendCapableScopes.contains(s) {
			SourceMapHUD.shared.hide()
			return
		}
		let screen = NSApp.keyWindow?.screen
			?? NSApp.orderedWindows.first(where: { $0.isVisible && scope(of: $0) != nil })?.screen
		SourceMapHUD.shared.show(on: screen)
	}

	private init() {
		engine = SourceMapEngine()
	}
}

private struct SourceMapScopeKey: EnvironmentKey {
	static let defaultValue: String? = nil
}

private struct SourceMapHostKeyKey: EnvironmentKey {
	static let defaultValue: String? = nil
}

public extension EnvironmentValues {
	var sourceMapScope: String? {
		get { self[SourceMapScopeKey.self] }
		set { self[SourceMapScopeKey.self] = newValue }
	}

	var sourceMapHostKey: String? {
		get { self[SourceMapHostKeyKey.self] }
		set { self[SourceMapHostKeyKey.self] = newValue }
	}
}

@MainActor @Observable
public final class InspectionRegistry {
	public private(set) var components: [String: Color] = [:]
	private var nextIndex: Int = 0

	public init() {}

	public func color(for name: String) -> Color {
		if let existing = components[name] { return existing }
		let c = SourceMapPalette.color(at: nextIndex)
		nextIndex += 1
		components[name] = c
		return c
	}
}

public struct SourceMapRenderModel: Equatable, Sendable {
	public struct Pill: Equatable, Sendable {
		public let rect: CGRect
		public let color: Color
		public let strokeWidth: CGFloat
		public let strokeOpacity: Double
		public let label: Label?

		public struct Label: Equatable, Sendable {
			public let line1: String
			public let line2: String
			public let fontSize: CGFloat
			public let bgOpacity: Double
			public let position: LabelPosition
			public let nudge: CGFloat
		}

		public init(rect: CGRect, color: Color, strokeWidth: CGFloat, strokeOpacity: Double, label: Label?) {
			self.rect = rect
			self.color = color
			self.strokeWidth = strokeWidth
			self.strokeOpacity = strokeOpacity
			self.label = label
		}
	}

	public var pills: [Pill] = []
	public static let empty = SourceMapRenderModel()
}

@MainActor @Observable
public final class SourceMapEngine {

	@ObservationIgnored private var hostFrames: [String: [String: SourceMapFrame]] = [:]
	@ObservationIgnored private var hostOrigins: [String: CGPoint] = [:]
	@ObservationIgnored private var hostScopes: [String: String] = [:]
	@ObservationIgnored private var mode: InspectionState = .off
	@ObservationIgnored private var mouseHost: String?
	@ObservationIgnored private var mousePoint: CGPoint?
	@ObservationIgnored private var chainKeys: [String] = []

	@ObservationIgnored private var dirtyHosts: Set<String> = []
	@ObservationIgnored private var flushScheduled = false

	public private(set) var renderModels: [String: SourceMapRenderModel] = [:]
	public private(set) var depthStack: [String] = []
	public private(set) var depthIndex: Int = 0

	public var activeHover: String? {
		guard !depthStack.isEmpty, depthIndex < depthStack.count else { return nil }
		return depthStack[depthIndex]
	}

	public private(set) var activeSource: String? = nil

	public var copiedName: String? = nil
	private var scrollMonitor: Any?
	private var accumulatedScroll: CGFloat = 0
	private let scrollThreshold: CGFloat = 20
	private var lastDepthChangeTime: Date = .distantPast
	private let cooldownInterval: TimeInterval = 0.3

	public init() {}

	public func frameChanged(host: String, scope: String, key: String, frame: SourceMapFrame) {
		hostScopes[host] = scope
		hostFrames[host, default: [:]][key] = frame
		markDirty(host)
	}

	public func frameRemoved(host: String, key: String) {
		hostFrames[host]?.removeValue(forKey: key)
		markDirty(host)
	}

	public func hostOriginChanged(host: String, scope: String, origin: CGPoint) {
		hostScopes[host] = scope
		hostOrigins[host] = origin
		markDirty(host)
	}

	public func modeChanged(mode: InspectionState) {
		self.mode = mode
		if mode == .off {
			hostFrames.removeAll()
			hostOrigins.removeAll()
			renderModels.removeAll()
			mouseHost = nil
			mousePoint = nil
			chainKeys = []
			depthStack = []
			depthIndex = 0
			activeSource = nil
			dirtyHosts.removeAll()
		} else {
			for h in hostScopes.keys { markDirty(h) }
		}
	}

	public func mouseMoved(host: String, scope: String, point: CGPoint?) {
		if point == nil, mouseHost != host { return }
		hostScopes[host] = scope
		SourceMapGlobal.shared.noteMouseScope(point == nil ? nil : scope)

		let origin = hostOrigins[host] ?? .zero
		let globalPoint = point.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
		let newChain: [String] = globalPoint.map { HitChainCalculator.chain(at: $0, in: hostFrames[host] ?? [:]) } ?? []
		let newHost: String? = point == nil ? nil : host
		let hostChanged = mouseHost != newHost
		mouseHost = newHost
		mousePoint = point
		if !hostChanged, newChain == chainKeys { return }
		rebuild(host: host)
	}

	private func markDirty(_ host: String) {
		dirtyHosts.insert(host)
		guard !flushScheduled else { return }
		flushScheduled = true
		Task { @MainActor [weak self] in
			guard let self else { return }
			self.flushScheduled = false
			let hosts = self.dirtyHosts
			self.dirtyHosts = []
			for h in hosts { self.rebuild(host: h) }
		}
	}

	private func rebuild(host: String) {
		guard mode != .off else {
			if renderModels[host] != nil { renderModels[host] = nil }
			if mouseHost == nil {
				if !depthStack.isEmpty { depthStack = []; depthIndex = 0 }
				chainKeys = []
				if activeSource != nil { activeSource = nil }
			}
			return
		}
		let origin = hostOrigins[host] ?? .zero

		let frames = (hostFrames[host] ?? [:]).mapValues {
			SourceMapFrame(
				name: $0.name,
				rect: $0.rect.offsetBy(dx: -origin.x, dy: -origin.y),
				position: $0.position,
				source: $0.source
			)
		}

		let chain: [String]
		if mouseHost == host, let p = mousePoint {
			chain = HitChainCalculator.chain(at: p, in: frames)
		} else {
			chain = []
		}

		if mouseHost == host {
			let idx = chain.isEmpty ? 0 : min(depthIndex, chain.count - 1)
			chainKeys = chain
			let names = chain.compactMap { frames[$0]?.name }
			if depthStack != names { depthStack = names }
			if depthIndex != idx { depthIndex = idx }
			let activeKey = chain.isEmpty ? nil : chain[idx]
			let newSource = activeKey.flatMap { frames[$0]?.source }
			if activeSource != newSource { activeSource = newSource }
		} else if mouseHost == nil {
			if !depthStack.isEmpty { depthStack = []; depthIndex = 0 }
			chainKeys = []
			if activeSource != nil { activeSource = nil }
		}

		let activeKey: String? = (mouseHost == host && !chain.isEmpty) ? chain[min(depthIndex, chain.count - 1)] : nil
		let isShowAll = mode == .showAll
		let nudges = isShowAll ? LabelNudgeCalculator.nudgeAll(frames: frames) : [:]
		let registry = SourceMapGlobal.shared.registry
		let activeRect = activeKey.flatMap { frames[$0]?.rect }

		var pills: [SourceMapRenderModel.Pill] = []
		pills.reserveCapacity(frames.count)
		for (key, frame) in frames.sorted(by: { $0.key < $1.key }) {
			let isActive = key == activeKey
			let inChain = chain.contains(key)

			let isDescendant = !isActive && activeRect.map { $0.contains(frame.rect) } ?? false
			let strokeOpacity: Double =
				isActive ? 1 :
				isShowAll ? 0.6 :
				inChain ? 0.3 :
				isDescendant ? 0.25 : 0

			let showsLabel = isShowAll
			guard strokeOpacity > 0 || showsLabel else { continue }

			var label: SourceMapRenderModel.Pill.Label?
			if showsLabel {
				label = .init(
					line1: frame.name,
					line2: frame.source,
					fontSize: 9,
					bgOpacity: isActive ? 1 : 0.8,
					position: frame.position,
					nudge: nudges[key] ?? 0
				)
			}
			pills.append(.init(
				rect: frame.rect,
				color: registry.color(for: frame.name),
				strokeWidth: isActive ? 2.5 : isShowAll ? 1 : isDescendant ? 1 : 0.5,
				strokeOpacity: strokeOpacity,
				label: label
			))
		}

		let model = SourceMapRenderModel(pills: pills)
		if renderModels[host] != model { renderModels[host] = model }
	}

	public func startScrollMonitor() {
		guard scrollMonitor == nil else { return }
		scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
			guard event.modifierFlags.contains(.option) else { return event }
			Task { @MainActor in self?.handleOptionScroll(event) }
			return nil
		}
	}

	public func stopScrollMonitor() {
		if let m = scrollMonitor { NSEvent.removeMonitor(m) }
		scrollMonitor = nil
		accumulatedScroll = 0
	}

	private func handleOptionScroll(_ event: NSEvent) {
		guard depthStack.count > 1 else { return }
		guard event.momentumPhase == [] else { return }
		if event.phase == .began { accumulatedScroll = 0 }
		guard Date().timeIntervalSince(lastDepthChangeTime) > cooldownInterval else {
			accumulatedScroll = 0
			return
		}
		accumulatedScroll += event.scrollingDeltaY
		var newIndex = depthIndex
		if accumulatedScroll > scrollThreshold {
			newIndex = min(depthIndex + 1, depthStack.count - 1)
			accumulatedScroll = 0
			lastDepthChangeTime = Date()
		} else if accumulatedScroll < -scrollThreshold {
			newIndex = max(depthIndex - 1, 0)
			accumulatedScroll = 0
			lastDepthChangeTime = Date()
		}
		if newIndex != depthIndex {
			depthIndex = newIndex
			if let host = mouseHost { rebuild(host: host) }
		}
	}

	public func copyActive() {
		guard let name = activeHover else { return }
		let copyText = activeSource.map { "\(name) — \($0)" } ?? name
		SourceMapGlobal.shared.copyHandler(copyText)
		copiedName = name
		Task { @MainActor [weak self] in
			try? await Task.sleep(for: .seconds(1.5))
			self?.copiedName = nil
		}
	}
}

public struct SourceMapModifier: ViewModifier {
	let name: String
	let position: LabelPosition
	let source: String

	@Environment(\.sourceMapScope) private var scope
	@Environment(\.sourceMapHostKey) private var hostKey
	@State private var instanceKey = UUID().uuidString

	private var resolvedName: String {
		if let scope { "\(scope).\(name)" } else { name }
	}

	public func body(content: Content) -> some View {
		content.background(annotationLayer)
	}

	@ViewBuilder private var annotationLayer: some View {
		switch SourceMapGlobal.shared.state(for: scope) {
		case .off:
			if scope == nil {

				Color.clear.onAppear { SourceMapGlobal.shared.warnOrphan(name, source: source) }
			}

		case .hover, .showAll:
			GeometryReader { geo in
				let rect = geo.frame(in: .global)
				Color.clear
					.onAppear { push(rect) }
					.onChange(of: rect) { _, new in push(new) }
					.onDisappear {
						guard let hostKey else { return }
						SourceMapGlobal.shared.engine.frameRemoved(host: hostKey, key: instanceKey)
					}
			}
		}
	}

	private func push(_ rect: CGRect) {
		guard let scope, let hostKey else { return }
		SourceMapGlobal.shared.engine.frameChanged(
			host: hostKey,
			scope: scope,
			key: instanceKey,
			frame: SourceMapFrame(name: resolvedName, rect: rect, position: position, source: source)
		)
	}
}

private struct SourceMapCanvas: View {
	let host: String

	var body: some View {
		let model = SourceMapGlobal.shared.engine.renderModels[host] ?? .empty
		Canvas { ctx, _ in
			for pill in model.pills {
				if pill.strokeOpacity > 0 {
					ctx.stroke(
						Path(roundedRect: pill.rect, cornerRadius: 3),
						with: .color(pill.color.opacity(pill.strokeOpacity)),
						lineWidth: pill.strokeWidth
					)
				}
				guard let label = pill.label else { continue }

				let line1 = ctx.resolve(
					Text(label.line1)
						.font(.system(size: label.fontSize, weight: .bold, design: .monospaced))
						.foregroundColor(.white)
				)
				let line2 = ctx.resolve(
					Text(label.line2)
						.font(.system(size: label.fontSize - 2, design: .monospaced))
						.foregroundColor(.white.opacity(0.6))
				)
				let s1 = line1.measure(in: CGSize(width: 4000, height: 100))
				let s2 = line2.measure(in: CGSize(width: 4000, height: 100))
				let padH: CGFloat = 4
				let padV: CGFloat = 2
				let w = max(s1.width, s2.width) + padH * 2
				let h = s1.height + s2.height + padV * 2 + 1
				var origin = label.position.labelOrigin(frame: pill.rect, labelWidth: w, labelHeight: h)
				origin.y += label.nudge
				let bg = CGRect(origin: origin, size: CGSize(width: w, height: h))

				ctx.fill(
					Path(roundedRect: bg, cornerRadius: 3),
					with: .color(pill.color.opacity(label.bgOpacity))
				)
				ctx.draw(line1, at: CGPoint(x: bg.minX + padH, y: bg.minY + padV), anchor: .topLeading)
				ctx.draw(line2, at: CGPoint(x: bg.minX + padH, y: bg.minY + padV + s1.height + 1), anchor: .topLeading)
			}
		}
		.allowsHitTesting(false)
	}
}

private struct SourceMapMouseTracker: NSViewRepresentable {
	let host: String
	let scope: String

	func makeNSView(context: Context) -> TrackView { TrackView(host: host, scope: scope) }
	func updateNSView(_ nsView: TrackView, context: Context) {
		nsView.host = host
		nsView.scope = scope
	}

	final class TrackView: NSView {
		var host: String
		var scope: String

		init(host: String, scope: String) {
			self.host = host
			self.scope = scope
			super.init(frame: .zero)
		}

		@available(*, unavailable) required init?(coder: NSCoder) { nil }

		override var isFlipped: Bool { true }
		override func hitTest(_ point: NSPoint) -> NSView? { nil }

		override func updateTrackingAreas() {
			trackingAreas.forEach(removeTrackingArea)
			addTrackingArea(NSTrackingArea(
				rect: .zero,
				options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
				owner: self
			))
			super.updateTrackingAreas()
		}

		override func mouseMoved(with event: NSEvent) {
			let p = convert(event.locationInWindow, from: nil)
			MainActor.assumeIsolated {
				SourceMapGlobal.shared.engine.mouseMoved(host: host, scope: scope, point: p)
			}
		}

		override func mouseExited(with event: NSEvent) {
			MainActor.assumeIsolated {
				SourceMapGlobal.shared.engine.mouseMoved(host: host, scope: scope, point: nil)
			}
		}
	}
}

private struct SourceMapHostModifier: ViewModifier {
	let scope: String
	let hasLegend: Bool
	@State private var hostKey = UUID().uuidString

	func body(content: Content) -> some View {
		let active = SourceMapGlobal.shared.state(for: scope) != .off
		content
			.environment(\.sourceMapScope, scope)
			.environment(\.sourceMapHostKey, hostKey)
			.background(SourceMapWindowTag(scope: scope))
			.background(!active ? nil : GeometryReader { geo in
				let origin = geo.frame(in: .global).origin
				Color.clear
					.onAppear { SourceMapGlobal.shared.engine.hostOriginChanged(host: hostKey, scope: scope, origin: origin) }
					.onChange(of: origin) { _, new in
						SourceMapGlobal.shared.engine.hostOriginChanged(host: hostKey, scope: scope, origin: new)
					}
			})
			.background(!active ? nil : SourceMapMouseTracker(host: hostKey, scope: scope))
			.overlay(!active ? nil : SourceMapCanvas(host: hostKey))
			.onAppear { if hasLegend { SourceMapGlobal.shared.registerLegendCapable(scope) } }
	}
}

public extension View {

	func sourceMap(
		_ name: String,
		_ position: LabelPosition = .topTrailing,
		fileID: String = #fileID,
		line: Int = #line
	) -> some View {
		modifier(SourceMapModifier(
			name: name,
			position: position,
			source: "\(fileID):\(line)"
		))
	}

	func sourceMapScope(_ scope: String) -> some View {
		environment(\.sourceMapScope, scope)
	}

	func sourceMapHost(_ scope: String, hasLegend: Bool = false) -> some View {
		modifier(SourceMapHostModifier(scope: scope, hasLegend: hasLegend))
	}
}

private struct SourceMapWindowTag: NSViewRepresentable {
	let scope: String

	func makeNSView(context: Context) -> TagView { TagView(scope: scope) }
	func updateNSView(_ nsView: TagView, context: Context) {
		nsView.scope = scope
		nsView.register()
	}

	final class TagView: NSView {
		var scope: String

		init(scope: String) {
			self.scope = scope
			super.init(frame: .zero)
		}

		@available(*, unavailable) required init?(coder: NSCoder) { nil }

		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			register()
		}

		func register() {
			guard let window else { return }
			MainActor.assumeIsolated {
				SourceMapGlobal.shared.registerWindow(window, scope: scope)
			}
		}
	}
}

public struct InspectionLegend: View {
	private var global: SourceMapGlobal { SourceMapGlobal.shared }
	private var engine: SourceMapEngine { global.engine }

	public init() {}

	public var body: some View {
		HStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "eye.fill")
					.font(.system(size: 12))
					.foregroundColor(.secondary)
				if let active = engine.activeHover {
					HStack(spacing: 6) {
						RoundedRectangle(cornerRadius: 2)
							.fill(global.registry.color(for: active))
							.frame(width: 14, height: 14)
						Text(active)
							.font(.system(size: 13, weight: .bold, design: .monospaced))
							.foregroundColor(.primary)
					}
					if let source = engine.activeSource {
						Text(source)
							.font(.system(size: 10, design: .monospaced))
							.foregroundColor(.secondary.opacity(0.8))
					}
					if engine.depthStack.count > 1 {
						Text("\u{2191}\u{2193} \(engine.depthIndex + 1)/\(engine.depthStack.count)")
							.font(.system(size: 10, design: .monospaced))
							.foregroundColor(.secondary)
						Text("\u{00B7}").foregroundColor(.secondary)
						ForEach(Array(engine.depthStack.enumerated()), id: \.offset) { i, name in
							if i != engine.depthIndex {
								Text(name)
									.font(.system(size: 10, design: .monospaced))
									.foregroundColor(.secondary.opacity(0.6))
							}
						}
					}
				} else {
					Text("hover to inspect")
						.font(.system(size: 11, design: .monospaced))
						.foregroundColor(.secondary.opacity(0.5))
				}
			}
			.padding(.leading, 16)

			Spacer()

			HStack(spacing: 10) {
				if let copied = engine.copiedName {
					Label("copied: \(copied)", systemImage: "doc.on.clipboard.fill")
						.font(.system(size: 10, weight: .semibold, design: .monospaced))
						.foregroundColor(.green)
						.transition(.opacity)
				} else if engine.activeHover != nil {
					Label("\u{2325}C copy", systemImage: "doc.on.doc")
						.font(.system(size: 10, design: .monospaced))
						.foregroundColor(.secondary)
					if engine.depthStack.count > 1 {
						Label("\u{2325}scroll depth", systemImage: "arrow.up.arrow.down")
							.font(.system(size: 10, design: .monospaced))
							.foregroundColor(.secondary)
					}
				} else {
					Text("\u{2325}I toggle \u{00B7} \u{2325}C copy \u{00B7} \u{2325}scroll depth")
						.font(.system(size: 10, design: .monospaced))
						.foregroundColor(.secondary.opacity(0.4))
				}
			}
			.padding(.trailing, 16)
			.animation(.easeOut(duration: 0.15), value: engine.copiedName)
		}
		.frame(height: 32)
		.background(.ultraThinMaterial)
	}
}
