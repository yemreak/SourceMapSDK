import AppKit

@MainActor
public enum SourceMapHostKit {
	private static var keyMonitor: Any?

	public static func install() {
		guard keyMonitor == nil else { return }
		keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
			let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
			guard flags == [.option] else { return event }
			switch event.keyCode {
			case 34:
				SourceMapGlobal.shared.cycle()
				return nil
			case 8:
				guard SourceMapGlobal.shared.anyActive else { return event }
				SourceMapGlobal.shared.engine.copyActive()
				return nil
			default:
				return event
			}
		}
	}
}
