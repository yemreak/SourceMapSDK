import AppKit
import SwiftUI

public class SourceMapOverlayView: NSHostingView<AnyView> {

	public init(name: String, scope: String = "FB", position: LabelPosition = .topLeading,
	            fileID: String = #fileID, line: Int = #line) {
		let view = AnyView(
			Color.clear
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.sourceMap(name, position, fileID: fileID, line: line)
				.sourceMapHost(scope)
		)
		super.init(rootView: view)
		translatesAutoresizingMaskIntoConstraints = false
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }
	required init(rootView: AnyView) { super.init(rootView: rootView) }

	override public func hitTest(_ point: NSPoint) -> NSView? { nil }
}
