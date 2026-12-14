import AppKit
// ⌘W and closing windows (owner, 2026-12-14): a playlist steps on; the last window closed quits unless the Library is open, which stays.
// Every player window is parked before it shows (Bench/Park.swift) and muted. Usage: lastwindowtest clip [clip2]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "test")
PlayerView.startMuted = true
var observers: [NSObjectProtocol] = []
AppDelegate.beforeShowing = { w in observers += adopt(w) }
let clips = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard let clip = clips.first else { print("usage: lastwindowtest clip [clip2]"); exit(2) }
var fails = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
let d = AppDelegate()
app.delegate = d          // the player and the Library find the other players through it, as in the app
func players() -> [PlayerWindowController] { d.windows }

// 1. one video, closed, no Library: no player left, and FFWD quits (owner, 2026-12-14: with the Library closed, quit)
d.open([clip]); spin(2)
check(players().count == 1 && players().first?.isEmpty == false, "a video opens in one window")
check(players().first?.closeVideo() == false, "⌘W on the only video closes its window")
players().first?.window?.close(); spin(0.5)
check(players().isEmpty, "closing the last video leaves no player")
check(d.applicationShouldTerminateAfterLastWindowClosed(app), "and FFWD then quits")
// 2. two videos in two windows: closing one leaves the other
let second = clips.count > 1 ? clips[1] : clip
d.open([clip]); spin(1); d.open([second]); spin(1.5)
check(players().count == 2 && players().allSatisfy { !$0.isEmpty }, "two videos open in two windows")
check(players().first?.closeVideo() == false, "two players: ⌘W closes the window, not just the video")
players().first?.window?.close(); spin(0.5)
check(players().count == 1 && players().first?.isEmpty == false, "closing one of two leaves the other")
players().forEach { $0.window?.close() }; spin(0.3)
// 3. ⌘W with a playlist: the video leaves the list and the next plays; on the last one the window closes
let a = clip, b = second, c = clips.count > 2 ? clips[2] : clip
d.open([a, b, c]); spin(2)
let pl = players().first
check(players().count == 1 && pl?.items.count == 3, "three files open as one playlist")
check(pl?.closeVideo() == true, "⌘W with a playlist is handled by the player"); spin(1.5)
check(pl?.items.count == 2 && pl?.url == b && pl?.window?.isVisible == true, "the video leaves the list and the next one is up (\(pl?.url?.lastPathComponent ?? "-"))")
check(pl?.view.isPlayingNow == true, "and plays")
_ = pl?.closeVideo(); spin(1.5)
check(pl?.items.count == 1 && pl?.url == c, "again: one left")
check(pl?.closeVideo() == false, "⌘W on the last video of the list closes the window")
pl?.window?.close(); spin(0.3)
// 4. the Library (only with a throwaway home: CFFIXED_USER_HOME). A parked window is borderless, so windows close with close().
if ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil {
    Library.windowHook = { w in observers += adopt(w) }
    // docked beside the only player: ⌘W closes the player, the Library stays open in its own window, FFWD does not quit
    d.open([a]); spin(1.5)
    Library.shared.move(to: .left); spin(1.5)     // opens it at an edge (a run before may have left it in its own window)
    let with = players().first { Library.shared.isWith($0) }
    check(with != nil, "the Library docks with the player")
    check(with?.closeVideo() == false, "⌘W there closes the player window")
    with?.window?.close(); spin(0.8)
    check(players().isEmpty, "no player is left")
    check(Library.shared.standsAlone, "the Library stays open in its own window")
    check(!d.applicationShouldTerminateAfterLastWindowClosed(app), "and FFWD does not quit")
    d.open([b]); spin(1); Library.shared.settle(); spin(1)   // what Library.playerOpened does in the app (it skips a harness: no bundle ID)
    check(players().count == 1 && Library.shared.isWith(players()[0]), "the next video opens and the Library docks with it again")
    // closed (contracted) Library: closing the last player quits
    Library.shared.toggle(); spin(0.5)
    check(!Library.shared.isOpen, "the Library closed")
    players().first?.window?.close(); spin(0.5)
    check(players().isEmpty && d.applicationShouldTerminateAfterLastWindowClosed(app), "closing the last player with the Library closed quits")
    // its own window: ⌘W closes the player, the Library stays
    d.open([a]); spin(1.5)
    Library.shared.move(to: .window); spin(1)
    check(Library.shared.standsAlone, "the Library is open in its own window")
    check(players().first?.closeVideo() == false, "⌘W on the last video closes the player window")
    players().first?.window?.close(); spin(0.5)
    check(players().isEmpty && Library.shared.standsAlone, "the Library's window stays")
    check(!d.applicationShouldTerminateAfterLastWindowClosed(app), "and FFWD does not quit")
    d.open([b]); spin(1.5)
    check(players().count == 1 && players().first?.isEmpty == false, "a video opens again beside it")
    Library.shared.move(to: .left); Library.shared.close(); spin(0.3)
    players().forEach { $0.window?.close() }; spin(0.3)
} else { print("skip the Library cases: set CFFIXED_USER_HOME") }
print("came on screen: \(cameOnScreen)")
print(fails == 0 ? "ALL OK" : "\(fails) FAILED")
ProcessInfo.processInfo.endActivity(activity)
exit(fails == 0 && cameOnScreen == 0 ? 0 : 1)
