import SwiftUI
import AppKit

@main
struct DuoPods {
    static func main() {
        let app = NSApplication.shared
        let controller = AppDelegate()
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(controller) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let mixer = Mixer()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        icon(false)
        mixer.onChange = { [weak self] in self?.icon($0) }
        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: Panel(mixer: mixer))
        let size = Panel.size
        content.view.setFrameSize(size)
        content.preferredContentSize = size
        popover.contentViewController = content
        popover.contentSize = size
        #if SMOKETEST
        let original = HAL.current
        #else
        mixer.launch()
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now()+0.24) { self.show() }
        #if SMOKETEST
        DispatchQueue.main.asyncAfter(deadline: .now()+0.85) {
            let shown = self.popover.isShown
            let icon = self.item.button?.image != nil
            let view = self.popover.contentViewController!.view
            let rect = view.bounds
            if let rep = view.bitmapImageRepForCachingDisplay(in:rect) {
                view.cacheDisplay(in:rect,to:rep)
                try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"startup.png"))
            }
            print("Status icon:",icon,"Visible:",shown,"Size:",rect.size,"Unchanged output:",HAL.current == original)
            self.popover.performClose(nil)
            NSApp.terminate(nil)
        }
        #endif
    }
    func icon(_ enabled: Bool) {
        let label = enabled ? "DuoPods · Teilen aktiv" : "DuoPods"
        item.button?.image = NSImage(systemSymbolName: enabled ? "waveform.circle.fill" : "airpodspro", accessibilityDescription: label)
        item.button?.toolTip = label
    }
    func show() {
        guard let button = item.button else { return }
        mixer.visible = true
        mixer.refresh()
        NSApp.activate(ignoringOtherApps: true)
        #if SMOKETEST
        print("Button",button.bounds,"Status window",button.window?.frame as Any,"Visible",button.window?.isVisible as Any,"Screen",button.window?.screen?.frame as Any)
        #endif
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        #if SMOKETEST
        print("Shown immediately",popover.isShown, "size",popover.contentSize)
        #endif
    }
    @objc func toggle() {
        if popover.isShown { popover.performClose(nil) } else { show() }
    }
    func popoverDidClose(_ notification: Notification) { mixer.visible = false; mixer.editing = nil }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { mixer.shutdown() }
}
