import AppKit
import ScreenCaptureKit
// View › Rotate Clockwise / Counterclockwise (owner, 2026-12-13): a parked, muted player is turned through every quarter
// and pictured (out-dir/rot-<quarter>-<state>.png), paused (the scrub layer) and playing (the backend's layer).
//   Bench/build-harness.sh rotatetest && Bench/rotatetest/rotatetest out-dir clip…
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
let outDir = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
func shot(_ w: NSWindow, _ name: String) {
    let cfg = SCStreamConfiguration(); cfg.width = Int(w.frame.width); cfg.height = Int(w.frame.height)
    guard let img = capture(w, cfg) else { print("no capture", name); return }
    if let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png")) }
}
var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1 }; print((ok ? "ok    " : "FAIL  ") + what) }
for (n, path) in CommandLine.arguments.dropFirst(2).enumerated() {
    let wc = PlayerWindowController(url: URL(fileURLWithPath: path)), w = wc.window!, v = wc.view
    let obs = adopt(w)
    var waited = 0.0
    while v.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
    spin(1.0)
    let s0 = w.frame.size, a0 = s0.width / s0.height
    for q in 0..<4 {
        if q > 0 { v.rotate(by: 1); spin(0.6) }
        let f = w.frame.size, a = f.width / f.height
        check(v.quarter == q && abs(a - (q % 2 == 1 ? 1 / a0 : a0)) < 0.03, "clip \(n) quarter \(q): window \(Int(f.width))×\(Int(f.height))")
        shot(w, "rot-\(n)-\(q)-playing")
        v.togglePlay(); spin(4.0)                      // paused, past the idle trim: the scrub layer holds the picture
        shot(w, "rot-\(n)-\(q)-paused")
        v.togglePlay(); spin(0.5)
    }
    v.rotate(by: -1); spin(0.3); check(v.quarter == 2, "counterclockwise from 3 is 2")
    v.rotate(by: 1); v.rotate(by: 1); spin(0.3); check(v.quarter == 0 && abs(w.frame.width / w.frame.height - a0) < 0.03, "a full turn is the start again")
    let home = w.frame
    var mids: [String] = []
    for _ in 0..<8 { v.rotate(by: 1); spin(0.2); mids.append("\(Int(w.frame.midX - home.midX)),\(Int(w.frame.midY - home.midY)) \(Int(w.frame.width))×\(Int(w.frame.height))") }
    check(w.frame == home, "two full turns: the same frame again (\(mids.joined(separator: " | ")))")
    obs.forEach { NotificationCenter.default.removeObserver($0) }
    v.teardown(); wc.close()
}
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
