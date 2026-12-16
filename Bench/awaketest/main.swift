import AppKit
// StayAwake: which hold for which players, and that macOS sees it (pmset). No window, no sound.
//   Bench/build-harness.sh awaketest && CFFIXED_USER_HOME=<scratch> Bench/awaketest/awaketest [clip]   (with a clip: a parked, muted player)
NSApplication.shared.setActivationPolicy(.prohibited)
var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failed += 1 } }
func pmset() -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-g", "assertions"]
    let o = Pipe(); p.standardOutput = o; try? p.run(); p.waitUntilExit()
    return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .split(separator: "\n").filter { $0.contains("pid \(getpid())(") }.joined(separator: "\n")
}
typealias P = (playing: Bool, onScreen: Bool)
check(StayAwake.level(for: []) == .none, "no players: nothing held")
check(StayAwake.level(for: [(false, true)]) == .none, "paused on screen: nothing held")
check(StayAwake.level(for: [(true, true)]) == .display, "playing on screen: display kept on")
check(StayAwake.level(for: [(true, false)]) == .system, "playing minimised or hidden: only the Mac kept awake")
check(StayAwake.level(for: [(true, false), (false, true), (true, true)]) == .display, "any window playing on screen wins")

let s = StayAwake.shared
StayAwake.every = 2                                                   // the app looks every 45 s
var now: [P] = [(true, true)]
s.players = { now }
s.update(); let a = pmset()
check(s.level == .display && s.holdsForTest && a.contains("PreventUserIdleDisplaySleep") && a.contains("FFWD is playing a video"), "macOS sees the display hold\n      \(a)")
now = [(true, false)]; s.update(); let b = pmset()
check(s.level == .system && b.contains("PreventUserIdleSystemSleep") && !b.contains("PreventUserIdleDisplaySleep"), "minimised: the display hold becomes a system hold\n      \(b)")
now = [(false, true)]; s.update()
check(s.level == .none && !s.holdsForTest && pmset().isEmpty, "paused: everything let go")
// a stop nobody reported: the 10 s look again lets go
now = [(true, true)]; s.update(); now = []
let end = Date().addingTimeInterval(5); while s.level != .none && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
check(s.level == .none && pmset().isEmpty, "an unreported stop is let go within the backstop look")
// an unreported start (a resume plays only after its seek): picked up while a player window is open
now = [(false, true)]; s.update(); now = [(true, true)]
let end2 = Date().addingTimeInterval(5); while s.level != .display && Date() < end2 { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
check(s.level == .display, "an unreported start is picked up within the backstop look")
now = []; s.update()
if CommandLine.arguments.count > 1 {
    PlayerView.startMuted = true
    s.players = StayAwake().players                                   // the real list of player windows
    let wc = PlayerWindowController(url: URL(fileURLWithPath: CommandLine.arguments[1])); let w = wc.window!
    let obs = adopt(w)
    var waited = 0.0; while wc.view.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
    spin(1.0); s.update()
    let seen = s.players()
    check(seen.count == 1 && seen[0].playing && s.level != .none, "a real playing player is seen and held (\(seen), \(s.level))")
    wc.view.togglePlay(); spin(0.3); s.update()
    check(s.players().first?.playing == false && s.level == .none, "paused with Space: let go (\(s.level))")
    w.orderOut(nil); wc.view.teardown(); obs.forEach(NotificationCenter.default.removeObserver)
}
print(failed == 0 ? "ALL OK" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
