import AppKit
// The last volume set is used by the next video opened (and, through defaults, the next launch).
//   CFFIXED_USER_HOME=… Bench/volumetest/volumetest clip
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
let url = URL(fileURLWithPath: CommandLine.arguments[1])
UserDefaults.standard.removeObject(forKey: "volume")
var fails = 0
func open() -> PlayerWindowController {
    let wc = PlayerWindowController(url: url); _ = adopt(wc.window!)
    var t = 0.0; while wc.view.backend == nil && t < 10 { spin(0.1); t += 0.1 }
    return wc
}
func close(_ wc: PlayerWindowController) { wc.window!.orderOut(nil); wc.view.teardown(); spin(0.3) }
var wc = open()
print("first open:", wc.view.volumeForTest); if wc.view.volumeForTest != 1 { fails += 1 }
wc.view.setVolumeForTest(0.37); close(wc)
wc = open()
print("after 0.37:", wc.view.volumeForTest); if abs(wc.view.volumeForTest - 0.37) > 0.001 { fails += 1 }
wc.view.setVolumeForTest(1.6); close(wc)
wc = open()
print("after 1.6:", wc.view.volumeForTest, "saved", UserDefaults.standard.float(forKey: "volume")); if abs(wc.view.volumeForTest - 1.6) > 0.001 { fails += 1 }
close(wc)
print(fails == 0 ? "PASS" : "FAIL \(fails)"); exit(fails == 0 ? 0 : 1)
