import AppKit
import SwiftUI

@MainActor
public final class SourceMapHUD {
	public static let shared = SourceMapHUD()
	private var panel: NSPanel?

	private init() {}

	public func show(on screen: NSScreen?) {
		let p = panel ?? makePanel()
		panel = p
		reposition(p, on: screen)
		p.orderFrontRegardless()
	}

	public func hide() {
		panel?.orderOut(nil)
	}

	private func makePanel() -> NSPanel {
		let p = NSPanel(
			contentRect: NSRect(x: 0, y: 0, width: 640, height: 32),
			styleMask: [.borderless, .nonactivatingPanel],
			backing: .buffered,
			defer: false
		)
		p.level = .statusBar
		p.isOpaque = false
		p.backgroundColor = .clear
		p.hasShadow = true
		p.isReleasedWhenClosed = false
		p.ignoresMouseEvents = true

		p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]

		let blur = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 640, height: 32))
		blur.material = .hudWindow
		blur.blendingMode = .behindWindow
		blur.state = .active
		blur.wantsLayer = true
		blur.layer?.cornerRadius = 8
		blur.layer?.masksToBounds = true
		blur.autoresizingMask = [.width, .height]
		p.contentView = blur

		let host = NSHostingView(rootView: AnyView(InspectionLegend()))
		host.translatesAutoresizingMaskIntoConstraints = false
		blur.addSubview(host)
		NSLayoutConstraint.activate([
			host.topAnchor.constraint(equalTo: blur.topAnchor),
			host.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
			host.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
			host.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
		])
		return p
	}

	private func reposition(_ p: NSPanel, on screen: NSScreen?) {
		guard let screen else { return }
		let f = screen.visibleFrame
		let w = min(640, f.width - 40)
		p.setFrame(NSRect(x: f.midX - w / 2, y: f.minY + 12, width: w, height: 32), display: true)
	}
}
