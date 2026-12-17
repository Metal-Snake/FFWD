import AppKit
import ScreenCaptureKit
// Settings › Shortcuts › Add Shortcut: the list scrolls to its end and the new row is on screen. (It used to scroll the
// whole list out of sight until the next scroll-wheel turn: the list was pinned to the clip view's top, so the layout
// pass after the scroll moved it along with the scroll.) Also checks that editing a row keeps the list where it was.
//   Bench/build-harness.sh addshortcuttest && Bench/addshortcuttest/addshortcuttest [out-dir]   (writes its own defaults domain)
NSApplication.shared.setActivationPolicy(.prohibited)
var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1 }; print((ok ? "ok    " : "FAIL  ") + what) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : nil
func save(_ w: NSWindow, _ name: String) {
    guard let out else { return }
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    let cfg = SCStreamConfiguration(); cfg.width = Int(w.frame.width * 2); cfg.height = Int(w.frame.height * 2)
    guard let img = capture(w, cfg) else { print("      no capture \(name)"); return }
    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}
func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }

Shortcuts.shared.items = Shortcuts.defaults
let sw = SettingsWindowController.shared
_ = adopt(sw.window!)
sw.showWindow(nil); spin(0.5)
sw.select(tab: 1); spin(1.5)                                     // the rows are made a few per turn of the run loop
let views = all(sw.window!.contentView!)
guard let scroll = views.compactMap({ $0 as? NSScrollView }).first(where: { !$0.isHiddenOrHasHiddenAncestor && $0.documentView is NSStackView }),
      let list = scroll.documentView as? NSStackView,
      let add = views.compactMap({ $0 as? NSButton }).first(where: { $0.action == NSSelectorFromString("addRow") }) else {
    print("FAIL  no shortcut list or Add Shortcut button"); exit(1)
}

/// The rows the clip view shows, as a share of its height (about 0.7 with the gaps between rows; 0: nothing to see).
func shownShare() -> CGFloat {
    let clip = scroll.contentView, visible = clip.bounds
    let rows = list.arrangedSubviews.filter { !$0.isHidden }.map { clip.convert($0.bounds, from: $0) }
    let covered = rows.map { $0.intersection(visible).height }.reduce(0, +)
    return covered / visible.height
}
func lastRowShown() -> Bool {
    guard let last = list.arrangedSubviews.last(where: { !$0.isHidden }) else { return false }
    let r = scroll.contentView.convert(last.bounds, from: last)
    return scroll.contentView.bounds.contains(NSPoint(x: r.midX, y: r.midY))
}

let before = list.arrangedSubviews.count
check(shownShare() > 0.5, "before: the list fills its box (\(Int(shownShare() * 100)) %)")
for n in 1...3 {
    add.performClick(nil); spin(0.6)
    check(list.arrangedSubviews.count == before + n, "Add Shortcut \(n): a row was added (\(list.arrangedSubviews.count) rows)")
    check(shownShare() > 0.5, "Add Shortcut \(n): the list is still on screen (\(Int(shownShare() * 100)) % of the box shows rows)")
    check(lastRowShown(), "Add Shortcut \(n): the new row is in sight")
    save(sw.window!, "add-\(n)")
}
// scrolled to the top, then a row changed: the list stays at the top
scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView); spin(0.3)
let topY = scroll.contentView.bounds.origin.y
Shortcuts.shared.items[0].value += 0.1
spin(0.6)
check(abs(scroll.contentView.bounds.origin.y - topY) < 1 && shownShare() > 0.5, "a changed row keeps the list where it was")
Shortcuts.shared.items = Shortcuts.defaults
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
