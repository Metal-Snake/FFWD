import AppKit
// Frame stepping (, and .) lands on the next or previous picture and stays there once the player takes the screen back,
// also on a variable-rate screen recording (owner, 2026-12-14: each step jumped one frame further after a moment).
//   Bench/build-harness.sh steptest && Bench/steptest/steptest clip…
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1 }; print((ok ? "ok    " : "FAIL  ") + what) }
func step(_ v: PlayerView, _ a: ShortcutAction) { let i = NSMenuItem(); i.representedObject = Command(a, 0); v.performShortcutItem(i) }
for path in CommandLine.arguments.dropFirst() {
    let name = (path as NSString).lastPathComponent
    let wc = PlayerWindowController(url: URL(fileURLWithPath: path)), w = wc.window!, v = wc.view
    let obs = adopt(w)
    var waited = 0.0
    while v.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
    spin(1.0)
    if v.isPlayingNow { v.togglePlay() }
    spin(1.5)
    func panel(_ x: NSView) -> InfoPanel? { (x as? InfoPanel) ?? x.subviews.lazy.compactMap(panel).first }
    func row(_ s: String) -> String { s.components(separatedBy: "\n").first { $0.hasPrefix("Frame") } ?? "-" }
    guard let start = v.frameOrdinal else {             // no frame table (FFmpeg): the row is worked out from the frame rate
        step(v, .toggleInfo); spin(2.5)
        let r = row((panel(w.contentView!)?.accessibilityValue() as? String) ?? "")
        check(r.contains("≈"), "\(name): no frame table, info panel \(r.replacingOccurrences(of: "\t", with: " "))")
        obs.forEach { NotificationCenter.default.removeObserver($0) }; v.teardown(); wc.close(); spin(0.3); continue
    }
    var seen: [Int] = [], want: [Int] = []
    for (k, a) in ([ShortcutAction](repeating: .nextFrame, count: 6) + [ShortcutAction](repeating: .previousFrame, count: 4)).enumerated() {
        step(v, a); spin(1.3)                             // past the settle (0.4 s + 0.35 s) and the player's own seek
        seen.append(v.frameOrdinal ?? -1)
        want.append(start + (k < 6 ? k + 1 : 6 - (k - 5)))
    }
    check(seen == want, "\(name): from frame \(start + 1), stepped to \((seen.map { "\($0 + 1)" }).joined(separator: " ")) (want \((want.map { "\($0 + 1)" }).joined(separator: " ")))")
    // the info panel's Frame row follows the steps
    step(v, .toggleInfo); spin(2.5)
    let before = (panel(w.contentView!)?.accessibilityValue() as? String) ?? ""
    step(v, .nextFrame); spin(1.3)
    let after = (panel(w.contentView!)?.accessibilityValue() as? String) ?? ""
    let o = (v.frameOrdinal ?? -2) + 1
    check(row(after).contains("\(o.formatted()) of") && row(before) != row(after), "\(name): info panel \(row(before).replacingOccurrences(of: "\t", with: " ")) → \(row(after).replacingOccurrences(of: "\t", with: " "))")
    obs.forEach { NotificationCenter.default.removeObserver($0) }
    v.teardown(); wc.close(); spin(0.3)
}
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
