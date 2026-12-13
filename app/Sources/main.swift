// Entry point of the hn Audio 8 DJ menu bar app: an accessory app (no Dock
// icon) whose only UI is the StatusMenu item and its settings window.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Accessory apps show no menu bar, but key equivalents still route through the
// main menu: without an Edit menu Cmd+A/C/V/X/Z do nothing in the settings window.
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
let editItem = NSMenuItem()
editItem.submenu = edit
app.mainMenu = NSMenu()
app.mainMenu?.addItem(editItem)

let statusMenu = StatusMenu()
app.run()
