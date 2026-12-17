import AppKit
// View › Half Size, Actual Size and Double Size: a parked, muted player is set to each size and its window measured.
// At 1× one video pixel is one screen pixel (the window is the video's height divided by the screen's backing scale);
// the window keeps the picture's shape; a size too big for the screen is the largest that fits; too small stops at
// PlayerSize.floor. The commands go through the shortcut table as a key would (`run`). With Settings › General ›
// "Actual Size uses the screen's own pixels" off, 1× is one video pixel per point instead.
//   Bench/build-harness.sh windowsizetest && Bench/windowsizetest/windowsizetest clip…
//     clips: any videos; one of 4K makes Double Size too big for the screen, one of 320×240 makes Half Size too small
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1 }; print((ok ? "ok    " : "FAIL  ") + what) }

// the table offers the three sizes: Half Size with no key, Actual Size on ⌘1, Double Size on ⌘2
let cmd = NSEvent.ModifierFlags.command.rawValue
check(Shortcuts.defaults.contains { $0.action == .windowSize && $0.value == 0.5 && $0.key.isEmpty }, "Half Size is a default row with no key")
check(Shortcuts.defaults.contains { $0.action == .windowSize && $0.value == 1 && $0.key == "1" && $0.modifiers == cmd }, "Actual Size is on ⌘1")
check(Shortcuts.defaults.contains { $0.action == .windowSize && $0.value == 2 && $0.key == "2" && $0.modifiers == cmd }, "Double Size is on ⌘2")
check(Shortcuts.title(.windowSize, 1) == L("Actual Size") && Shortcuts.title(.windowSize, 1.5) == String(format: L("Size %g×"), 1.5), "menu titles for 1× and any other value")

for path in CommandLine.arguments.dropFirst() {
    let name = (path as NSString).lastPathComponent
    let wc = PlayerWindowController(url: URL(fileURLWithPath: path)), w = wc.window!, v = wc.view
    let obs = adopt(w)
    var waited = 0.0
    while v.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
    spin(1.0)
    guard let screen = w.screen else { check(false, "\(name): the window is on no screen"); continue }
    let scale = screen.backingScaleFactor, visible = screen.visibleFrame
    let videoShape = v.videoSize.width / v.videoSize.height          // no aspect ratio chosen: the video's own shape
    print("      \(name): shape \(Int(v.videoSize.width))×\(Int(v.videoSize.height)), \(Int(v.videoPixelHeight)) pixels tall; screen \(Int(visible.width))×\(Int(visible.height)) pt at \(scale)×")
    /// What the window should be: `pixels` tall in screen pixels, in `shape`, cut to the screen, raised to the floor.
    func expected(_ pixels: CGFloat, _ shape: CGFloat, perPoint: CGFloat = scale) -> (NSSize, String) {
        var height = pixels / perPoint, width = height * shape
        let shrink = min(1, visible.width / width, visible.height / height); width *= shrink; height *= shrink
        let grow = max(1, PlayerSize.floor / width); width *= grow; height *= grow
        return (NSSize(width: width.rounded(), height: height.rounded()), shrink < 1 ? " (cut to the screen)" : grow > 1 ? " (raised to the floor)" : "")
    }
    for factor in [1.0, 0.5, 2.0] {
        v.run(.windowSize, value: factor); spin(0.3)
        let f = w.frame.size, (want, note) = expected(v.videoPixelHeight * factor, videoShape)
        check(abs(f.height - want.height) <= 1 && abs(f.width - want.width) <= 1,
              "\(name) \(factor)×: window \(Int(f.width))×\(Int(f.height)), expected \(Int(want.width))×\(Int(want.height))\(note)")
    }
    // turned a quarter, Actual Size stands the window up: the video's pixels across become the height
    v.rotate(by: 1); spin(0.5)
    v.run(.windowSize, value: 1); spin(0.3)
    let turned = w.frame.size, (wantTurned, noteTurned) = expected(v.videoPixelHeight * videoShape, 1 / videoShape)
    check(abs(turned.height - wantTurned.height) <= 1 && abs(turned.width - wantTurned.width) <= 1,
          "\(name) turned: window \(Int(turned.width))×\(Int(turned.height)), expected \(Int(wantTurned.width))×\(Int(wantTurned.height))\(noteTurned)")
    // the setting off: one video pixel per point, as QuickTime Player does
    v.rotate(by: -1); spin(0.5)
    PlayerSize.actualSizeInScreenPixels = false
    v.run(.windowSize, value: 1); spin(0.3)
    let points = w.frame.size, (wantPoints, notePoints) = expected(v.videoPixelHeight, videoShape, perPoint: 1)
    check(abs(points.height - wantPoints.height) <= 1 && abs(points.width - wantPoints.width) <= 1,
          "\(name) 1× in points: window \(Int(points.width))×\(Int(points.height)), expected \(Int(wantPoints.width))×\(Int(wantPoints.height))\(notePoints)")
    PlayerSize.actualSizeInScreenPixels = true
    obs.forEach { NotificationCenter.default.removeObserver($0) }
    v.teardown(); wc.close()
}
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
