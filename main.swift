import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let model = Model()

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.delegate = self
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
        guard let button = status.button else { return }
        if model.hot != (button.contentTintColor != nil) {
            button.contentTintColor = model.hot ? .systemOrange : nil
        }
        let tooltip = model.fans.enumerated().map { i, fan in
            sides[i] + (fan.valid ? " \(fan.actual/4) RPM" : " —")
        }.joined(separator:"  ")
        if button.toolTip != tooltip { button.toolTip = tooltip }
    }

    func popoverWillShow(_ notification: Notification) {
        model.setPanelVisible(true)
    }

    func popoverDidClose(_ notification: Notification) {
        model.setPanelVisible(false)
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
