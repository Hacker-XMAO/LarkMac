import AppKit

@MainActor
final class PopoverDismissal {
    private var global: Any?
    private var local: Any?

    func start(_ popover: NSPopover, button: NSStatusBarButton) {
        stop()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Other apps' clicks never reach a local event monitor.
        global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak popover] _ in
            popover?.performClose(nil)
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [clicks, .keyDown]) { [weak popover, weak button] event in
            guard let popover, popover.isShown else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 {
                    popover.performClose(nil)
                    return nil
                }
            } else if let window = popover.contentViewController?.view.window,
                      Self.isOutside(event.window, panel: window, anchor: button?.window) {
                popover.performClose(nil)
            }
            return event
        }
    }

    static func isOutside(_ target: NSWindow?, panel: NSWindow, anchor: NSWindow?) -> Bool {
        var current = target
        while let window = current {
            if window === panel || window === anchor { return false }
            current = window.parent
        }
        return true
    }

    func stop() {
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil
        local = nil
    }
}
