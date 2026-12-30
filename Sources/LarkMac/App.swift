import AppKit
import SwiftUI

@main
@MainActor
final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = CalendarModel()
    private let popover = NSPopover()
    private let dismissal = PopoverDismissal()
    private var item: NSStatusItem!
    private var timer: Timer?
    private var stamp: Int?

    static func main() {
        let application = NSApplication.shared
        let delegate = App()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NSHostingController(rootView: Panel(model: model))
        controller.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        popover.contentViewController = controller
        popover.behavior = .applicationDefined
        popover.delegate = self

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "LarkMac · 飞书日历和任务"
        updateIcon()
        model.restore()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateIcon()
                if self?.popover.isShown == true { self?.model.tick() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateIcon),
                                                           name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(closePanel),
                                                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    @objc private func updateIcon() {
        let day = Calendar.local.component(.day, from: .now)
        guard stamp != day else { return }
        stamp = day
        let image = NSImage(size: .init(width: 19, height: 19), flipped: false) { _ in
            NSColor.black.setStroke()
            let outline = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 1.25, width: 15.5, height: 15),
                                       xRadius: 3, yRadius: 3)
            outline.lineWidth = 1.45
            outline.lineCapStyle = .round
            for x in [CGFloat(6), 13] {
                outline.move(to: NSPoint(x: x, y: 15))
                outline.line(to: NSPoint(x: x, y: 17.75))
            }
            outline.stroke()
            let label = String(day) as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .bold), .foregroundColor: NSColor.black,
            ]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: (19 - size.width)/2, y: (16 - size.height)/2), withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LarkMac，今天\(day)日"
        item.button?.image = image
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            let menu = NSMenu()
            if model.state == .calendar {
                menu.addItem(withTitle: model.tab == .tasks ? "刷新任务" : "刷新日程",
                             action: #selector(refresh), keyEquivalent: "r").target = self
                menu.addItem(withTitle: "退出登录", action: #selector(logout), keyEquivalent: "").target = self
                menu.addItem(.separator())
            }
            menu.addItem(withTitle: "退出 LarkMac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            button.performClick(nil)
            item.menu = nil
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            model.tick(opening: true)
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            if popover.isShown { dismissal.start(popover, button: button) }
        }
    }

    @objc private func closePanel() { popover.performClose(nil) }
    func applicationDidResignActive(_ notification: Notification) { closePanel() }
    func popoverDidClose(_ notification: Notification) { dismissal.stop() }
    @objc private func refresh() { model.refreshTab() }
    @objc private func logout() { model.logout() }
    func applicationWillTerminate(_ notification: Notification) { dismissal.stop(); model.stop() }
}
