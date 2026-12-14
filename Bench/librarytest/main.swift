import AppKit
import ScreenCaptureKit
// Pictures of the Library panel (View › Library) docked at each edge of a parked, muted, paused player window, and in
// its own window (kept transparent; drawn into a bitmap). No focus, no sound, nothing on the mouse's screen.
//   librarytest out-dir media-dir clip        run with CFFIXED_USER_HOME=<scratch> so Library.json is not the user's
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
let out = URL(fileURLWithPath: CommandLine.arguments[1]), media = URL(fileURLWithPath: CommandLine.arguments[2])
let clip = URL(fileURLWithPath: CommandLine.arguments[3])
print("library file home:", FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path)
func all<T: NSView>(_ t: T.Type, in v: NSView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all(t, in: $0) } }
func png(_ img: CGImage, _ name: String) {
    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    print("wrote", name, img.width, img.height)
}
var floatingWindow: NSWindow?
Library.windowHook = { w in w.alphaValue = 0; w.ignoresMouseEvents = true; floatingWindow = w }
var drawerWindow: NSWindow?
Library.drawerHook = { w in w.alphaValue = 0; w.ignoresMouseEvents = true; drawerWindow = w }   // beside a parked window it could reach the screen
Library.alwaysFits = true

PlayerSize.width = 1100
UserDefaults.standard.set(false, forKey: "autoplayOnOpen")      // opens paused on its first picture
let wc = PlayerWindowController(url: clip)
let win = wc.window!
let obs = adopt(win)
var waited = 0.0
while wc.view.backend == nil && waited < 20 { spin(0.1); waited += 0.1 }
spin(1.0)
if wc.view.isPlayingNow { wc.view.togglePlay() }
spin(0.5)
func shot(_ name: String) {       // the drawer is a window of its own beside the parked player: drawn into a bitmap, its place printed
    spin(0.6)
    guard let d = drawerWindow, d.isVisible, let v = d.contentView else { print("no drawer for", name); return }
    let f = win.frame, g = d.frame
    print(name, "drawer", Int(g.width), "x", Int(g.height), "left of window edge:", Int(f.minX - g.minX), "right past:", Int(g.maxX - f.maxX), "below:", Int(f.minY - g.minY), "child:", d.parent === win)
    v.layoutSubtreeIfNeeded()
    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png")); print("wrote", name) }
}
let lib = Library.shared
let files = (try? FileManager.default.contentsOfDirectory(at: media, includingPropertiesForKeys: nil))?.sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
lib.move(to: .left, in: wc); spin(0.6)
shot("1-left-empty")
lib.add(files); spin(2.0)
if let a = files.first(where: { $0.lastPathComponent.hasPrefix("Lecture 01") }) { PlaybackMemory.save(a, at: 7, duration: 0) }
if let b = files.first(where: { $0.lastPathComponent.hasPrefix("Family") }) { PlaybackMemory.save(b, at: 5, duration: 0) }
let gone = files.first { $0.lastPathComponent.hasPrefix("Moved Away") }
if let gone { try? FileManager.default.moveItem(at: gone, to: out.appendingPathComponent("moved-away.tmp")) }
lib.refresh(); spin(0.8)
let table = all(NSTableView.self, in: lib.panel).first!
table.selectRowIndexes([2], byExtendingSelection: false)
table.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]; spin(0.3)
shot("2-left")
print("sheets at the edge hang from the player window:", lib.sheetHost === win)
lib.move(to: .right, in: wc); spin(0.8)
shot("3-right")
lib.move(to: .bottom, in: wc); spin(0.8)
table.tableColumns.forEach { $0.isHidden = false }; table.sizeToFit(); lib.refresh(); spin(0.5)
shot("4-bottom-all-columns")
let search = all(NSSearchField.self, in: lib.panel).first!
search.stringValue = "lecture"; search.sendAction(search.action, to: search.target); spin(0.3)
shot("5-bottom-search")
search.stringValue = ""; search.sendAction(search.action, to: search.target)
// its own window: transparent on screen, drawn into a bitmap
lib.move(to: .window, in: wc); spin(0.8)
print("sheets of the separate window hang from it:", lib.sheetHost === floatingWindow)
if let w = floatingWindow, let f = w.contentView?.superview {
    w.alphaValue = 0
    f.layoutSubtreeIfNeeded(); spin(0.3)
    if let rep = f.bitmapImageRepForCachingDisplay(in: f.bounds) {
        f.cacheDisplay(in: f.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("6-separate-window.png"))
        print("wrote 6-separate-window", rep.pixelsWide, rep.pixelsHigh)
    }
} else { print("no separate window") }
let m = NSMenu(); lib.fill(m)
print("options:", m.items.map { $0.isSeparatorItem ? "—" : ($0.state == .on ? "✓ " : "") + $0.title })
if let gone { try? FileManager.default.moveItem(at: out.appendingPathComponent("moved-away.tmp"), to: gone) }
print("came on the mouse's screen:", cameOnScreen)
lib.close()
obs.forEach { NotificationCenter.default.removeObserver($0) }
wc.view.teardown(); wc.close()
exit(0)
