import AppKit
import AVFoundation
// Issue 6 (2026-12-14: "with .mkv I have no sound"): opens each file as the app would, plays it muted for 2.5 s and
// reports the backend, the audio track chosen and how loud the sound on its way out was (`AudioOut.probe`, a tap before
// the volume, so nothing is heard). "SILENT" = the player plays but no sound reached the output. Never takes focus.
//   Bench/build-harness.sh mkvsoundtest && Bench/mkvsoundtest/mkvsoundtest file…
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "sound test")
let peak = Locked(Float(0)), frames = Locked(0)
AudioOut.probe = { b in
    guard let d = b.floatChannelData else { return }
    let n = Int(b.frameLength)
    var m: Float = 0
    for c in 0..<Int(b.format.channelCount) { for j in 0..<n { m = max(m, abs(d[c][j])) } }
    peak.value = max(peak.value, m); frames.value += n
}
var failed = 0
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    peak.value = 0; frames.value = 0
    let wc = PlayerWindowController(url: url)
    let w = wc.window!
    let observers = adopt(w)
    var waited = 0.0
    while wc.view.backend == nil && !wc.view.openFailed && waited < 20 { spin(0.1); waited += 0.1 }
    guard let b = wc.view.backend else { print("NO PLAYER  \(url.lastPathComponent)"); failed += 1; w.close(); continue }
    b.play(rate: 1)
    spin(2.5)
    let db = peak.value > 0 ? 20 * log10(peak.value) : -200
    let ok = frames.value > 0 && db > -40
    if !ok { failed += 1 }
    print(String(format: "%@  %-44@ %-22@ audio %@  out %6d frames, peak %6.1f dBFS", ok ? "ok    " : "SILENT", url.lastPathComponent as NSString,
                 String(describing: type(of: b)) as NSString, (wc.view.audioNames.isEmpty ? "-" : wc.view.audioNames.joined(separator: "|")) as NSString, frames.value, db))
    wc.view.teardown(); w.close(); _ = observers
    spin(0.3)
}
print(failed == 0 ? "ALL OK" : "\(failed) silent or failed")
_ = awake
exit(failed == 0 ? 0 : 1)
