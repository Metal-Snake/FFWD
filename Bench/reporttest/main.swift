import AppKit
// The bug report's "Videos open" section for each clip, from a parked, muted player.   Bench/build-harness.sh reporttest && Bench/reporttest/reporttest clip…
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true; PlayerView.noSystemUI = true
OpenPrefs.resume = false
FrameStats.on = true
var bad = 0
for path in CommandLine.arguments.dropFirst() {
    let wc = PlayerWindowController(url: URL(fileURLWithPath: path))
    _ = adopt(wc.window!)
    var waited = 0.0
    while wc.view.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
    spin(2.5)
    var text: String?
    Task { @MainActor in text = await VideoReport.text() }
    waited = 0
    while text == nil && waited < 20 { spin(0.1); waited += 0.1 }
    let t = text ?? "", name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    let ok = t.contains("Player: ") && t.contains("Screen: ") && t.contains("Pictures handed to the screen") && !t.contains(name)
    print("--- \(URL(fileURLWithPath: path).pathExtension) ---\n\(t)\(ok ? "ok" : "FAIL (a line is missing, or the file's name is in the report)")\n")
    if !ok { bad += 1 }
    wc.close(); spin(0.3)
}
exit(bad == 0 ? 0 : 1)
