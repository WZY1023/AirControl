import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let model = Model()

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView:Panel(model:model))
        guard let button = status.button else { return }
        button.image = NSImage(systemSymbolName:"fanblades.fill",accessibilityDescription:"风控")
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(toggle)
        model.statusChanged = { [weak self] in self?.refreshStatus() }
        refreshStatus()
        if !CommandLine.arguments.contains("--login") {
            toggle()
        }
    }

    private func refreshStatus() {
        status.button?.contentTintColor = model.hot ? .systemOrange : nil
        status.button?.toolTip = model.fans.enumerated().map { i, fan in
            sides[i] + (fan.valid ? " \(fan.actual/4) RPM" : " —")
        }.joined(separator:"  ")
    }

    @objc func toggle() {
        guard let button = status.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else {
            NSApp.activate(ignoringOtherApps:true)
            popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.disconnect("")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
