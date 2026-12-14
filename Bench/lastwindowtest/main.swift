import AppKit
// Closing the last video leaves the blank player; closing the blank player (or a blank window at launch) quits.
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

// 1. one video, closed: the blank player takes its place and FFWD would not quit
d.open([clip]); spin(2)
check(players().count == 1 && players().first?.isEmpty == false, "a video opens in one window")
players().first?.window?.close(); spin(0.5)
check(players().count == 1 && players().first?.isEmpty == true, "closing the last video leaves the blank player")
check(players().first?.window?.isVisible == true, "the blank player is on show")
// 2. the blank player closed: nothing left, and FFWD quits after its last window
players().first?.window?.close(); spin(0.3)
check(players().isEmpty, "closing the blank player leaves no player")
check(d.applicationShouldTerminateAfterLastWindowClosed(app), "and FFWD then quits after its last window")
// 3. two videos in two windows: closing one leaves the other, no blank window
let second = clips.count > 1 ? clips[1] : clip
d.open([clip]); spin(1); d.open([second]); spin(1.5)
check(players().count == 2 && players().allSatisfy { !$0.isEmpty }, "two videos open in two windows")
players().first?.window?.close(); spin(0.5)
check(players().count == 1 && players().first?.isEmpty == false, "closing one of two leaves the other and no blank window")
// 4. the blank player then fills with the next video instead of a second window
players().first?.window?.close(); spin(0.5)
check(players().count == 1 && players().first?.isEmpty == true, "the last of them closed: the blank player")
d.open([clip]); spin(1.5)
check(players().count == 1 && players().first?.isEmpty == false, "the next video fills the blank player")
players().forEach { $0.window?.close() }; spin(0.3)
players().forEach { $0.window?.close() }; spin(0.3)

// 5. ⌘W with a playlist: the video leaves the list and the next plays; the last one empties the window in place
let a = clip, b = second, c = clips.count > 2 ? clips[2] : clip
d.open([a, b, c]); spin(2)
let pl = players().first
check(players().count == 1 && pl?.items.count == 3, "three files open as one playlist")
check(pl?.closeVideo() == true, "⌘W with a playlist is handled by the player"); spin(1.5)
check(pl?.items.count == 2 && pl?.url == b && pl?.window?.isVisible == true, "the video leaves the list and the next one is up (\(pl?.url?.lastPathComponent ?? "-"))")
check(pl?.view.isPlayingNow == true, "and plays")
_ = pl?.closeVideo(); spin(1.5)
check(pl?.items.count == 1 && pl?.url == c, "again: one left")
check(pl?.closeVideo() == true, "⌘W on the last video, no other player: handled"); spin(0.5)
check(players().count == 1 && players().first === pl && pl?.isEmpty == true && pl?.prompt != nil && pl?.window?.isVisible == true,
      "the same window is now the blank player with its prompt")
check(pl?.closeVideo() == false, "⌘W on the blank player closes it (not handled)")
pl?.window?.close(); spin(0.3)
// 6. two players, one video each, no Library: ⌘W closes that window
d.open([a]); spin(1); d.open([b]); spin(1.5)
print("  players: \(players().count), items: \(players().map(\.items.count)), Library with one: \(Library.made && players().contains { Library.shared.isWith($0) })")
check(players().count == 2 && players().first?.closeVideo() == false, "two players: ⌘W closes the window, not just the video")
players().forEach { $0.window?.close() }; spin(0.3)
players().forEach { $0.window?.close() }; spin(0.3)
// 7. the Library open beside one of two players (only with a throwaway home: CFFIXED_USER_HOME)
if ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil {
    d.open([a]); spin(1); d.open([b]); spin(1.5)
    Library.shared.move(to: .left); spin(1.5)     // opens it at an edge (a run before may have left it in its own window)
    let with = players().first { Library.shared.isWith($0) }
    check(with != nil, "the Library docks with a player")
    check(with?.closeVideo() == true, "⌘W there empties that player"); spin(0.5)
    check(with?.isEmpty == true && with?.window?.isVisible == true && Library.shared.isWith(with!), "and the Library stays with it")
    Library.shared.toggle(); spin(0.5)
    players().forEach { $0.window?.close() }; spin(0.3)
    players().forEach { $0.window?.close() }; spin(0.3)
    // 8. the Library in its own window (owner, 2026-12-14: ⌘W on the last video quit FFWD): ⌘W closes the player, the Library stays, no quit
    Library.windowHook = { w in observers += adopt(w) }
    d.open([a]); spin(1.5)
    Library.shared.move(to: .window); spin(1)
    check(Library.shared.standsAlone, "the Library is open in its own window")
    let only = players().first
    check(players().count == 1 && only?.closeVideo() == false, "⌘W on the last video then closes the player window")
    only?.window?.close(); spin(0.5)          // (a parked window is borderless: performClose would refuse it)
    check(players().isEmpty, "no blank player is put up")
    check(Library.shared.standsAlone, "the Library's window stays")
    check(!d.applicationShouldTerminateAfterLastWindowClosed(app), "and FFWD does not quit")
    d.open([b]); spin(1.5)
    check(players().count == 1 && players().first?.isEmpty == false, "a video opens again beside it")
    Library.shared.close(); spin(0.3)
    players().forEach { $0.window?.close() }; spin(0.3)
    players().forEach { $0.window?.close() }; spin(0.3)
} else { print("skip the Library case: set CFFIXED_USER_HOME") }
print("came on screen: \(cameOnScreen)")
print(fails == 0 ? "ALL OK" : "\(fails) FAILED")
ProcessInfo.processInfo.endActivity(activity)
exit(fails == 0 && cameOnScreen == 0 ? 0 : 1)
