import AppKit
import ScreenCaptureKit
// Picture presets (brightness, contrast, saturation, gamma, hue), per clip, parked and muted:   Bench/picturetest/picturetest [out-dir] clip…
// Reads the middle of a capture: a preset left at zero changes nothing, each slider moves the picture the right way (playing, paused,
// and paused past the 3 s idle trim, changed the way a slider drag does), and Default brings the first picture back. Then the mode order.
NSApplication.shared.setActivationPolicy(.prohibited)
PlayerView.startMuted = true
HDRMode.forTest = true
HDRMode.current = .standard
VividRenderer.pinned = .init(edr: false, peak: 203)
let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "picture test")
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
var args = Array(CommandLine.arguments.dropFirst())
var outDir: URL?
if let f = args.first, (try? URL(fileURLWithPath: f).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true || !FileManager.default.fileExists(atPath: f) {
    outDir = URL(fileURLWithPath: f); try? FileManager.default.createDirectory(at: outDir!, withIntermediateDirectories: true); args.removeFirst()
}
/// Mean red, green, blue (0…255) and mean colourfulness (max − min per pixel) of the middle half of the window.
func read(_ w: NSWindow, save: String? = nil) -> (r: Double, g: Double, b: Double, sat: Double, luma: Double) {
    let cfg = SCStreamConfiguration(); cfg.width = 480; cfg.height = 270; cfg.colorSpaceName = CGColorSpace.sRGB; cfg.showsCursor = false
    guard let img = capture(w, cfg) else { return (-1, -1, -1, -1, -1) }
    if let save, let outDir { try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent(save + ".png")) }
    var px = [UInt8](repeating: 0, count: img.width * img.height * 4)
    let ctx = CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    var r = 0.0, g = 0.0, b = 0.0, s = 0.0, n = 0.0
    for y in img.height / 4..<img.height * 3 / 4 { for x in img.width / 4..<img.width * 3 / 4 {
        let i = (y * img.width + x) * 4, R = Double(px[i]), G = Double(px[i + 1]), B = Double(px[i + 2])
        r += R; g += G; b += B; s += max(R, G, B) - min(R, G, B); n += 1
    } }
    return (r / n, g / n, b / n, s / n, (0.2126 * r + 0.7152 * g + 0.0722 * b) / n)
}
func f(_ v: Double) -> String { String(format: "%.1f", v) }
var one = PicturePreset(name: "Test")
Picture.setForTest([one]); one = Picture.presets[0]
/// The test preset with these figures, the way a slider sends them.
func set(_ change: (inout PicturePreset) -> Void, wait: Double = 0.6) { var p = PicturePreset(name: "Test"); p.id = one.id; change(&p); Picture.update(p, live: true); spin(wait) }

for path in args {
    let url = URL(fileURLWithPath: path), name = url.lastPathComponent
    Picture.index = 0
    let wc = PlayerWindowController(url: url)
    let w = wc.window!
    let obs = adopt(w)
    var waited = 0.0
    while wc.view.backend == nil && !wc.view.openFailed && waited < 15 { spin(0.1); waited += 0.1 }
    guard let b = wc.view.backend else { check(false, "\(name) opens"); continue }
    let kind = String(describing: type(of: b)), av = b is AVPlayerPlayback, tol = av ? 6.0 : 1.5
    spin(1.2)
    if av {     // macOS plays this one itself: a preset must leave it exactly as it was (and upright)
        let a0 = read(w, save: name + "-default"); Picture.index = 2; set { $0.brightness = 50; $0.hue = 120 }; let a1 = read(w, save: name + "-preset")
        check(abs(a0.luma - a1.luma) <= 6 && abs(a0.sat - a1.sat) <= 6 && !wc.view.pictureAdjustable, "\(name) \(kind): left as it was by a preset (luma \(f(a0.luma)) → \(f(a1.luma)))")
        obs.forEach { NotificationCenter.default.removeObserver($0) }; w.orderOut(nil); wc.view.teardown(); spin(0.3); continue
    }
    // playing: a switch to a bright preset shows within half a second and the clock keeps going
    let p0 = read(w), t0 = b.currentSeconds
    Picture.index = 2; set { $0.brightness = 50 }
    let p1 = read(w)
    check(p1.luma > p0.luma + 12 && b.isPlaying && b.currentSeconds > t0 + 0.3, "\(name) \(kind): playing, brightness +50 lifts the picture (\(f(p0.luma)) → \(f(p1.luma))) and it plays on")
    wc.view.togglePlay(); spin(0.8)
    Picture.index = 0; spin(0.8)
    let d = read(w, save: name + "-default")
    Picture.index = 2; set { _ in }
    let z = read(w)
    check(abs(z.luma - d.luma) <= tol && abs(z.sat - d.sat) <= tol, "\(name): a preset left at zero changes nothing (luma \(f(d.luma)) → \(f(z.luma)), colour \(f(d.sat)) → \(f(z.sat)))")
    set { $0.brightness = 50 }; let br = read(w, save: name + "-brightness")
    set { $0.brightness = -50 }; let bd = read(w)
    check(br.luma > d.luma + 12 && bd.luma < d.luma - 12, "\(name): brightness ±50 (\(f(bd.luma)) / \(f(d.luma)) / \(f(br.luma)))")
    set { $0.saturation = -100 }; let grey = read(w, save: name + "-grey")
    set { $0.saturation = 60 }; let rich = read(w)
    check(grey.sat < (av ? 8 : 4) && rich.sat > d.sat + 5, "\(name): saturation −100 is grey, +60 is richer (colour \(f(grey.sat)) / \(f(d.sat)) / \(f(rich.sat)))")
    set { $0.contrast = 60 }; let hi = read(w)
    set { $0.contrast = -60 }; let lo = read(w, save: name + "-lowcontrast")
    check(hi.sat > d.sat + 3 && lo.sat < d.sat - 3, "\(name): contrast ±60 spreads and flattens (colour \(f(lo.sat)) / \(f(d.sat)) / \(f(hi.sat)))")
    set { $0.gamma = 50 }; let gl = read(w)
    set { $0.gamma = -50 }; let gd = read(w)
    check(gl.luma > d.luma + 8 && gd.luma < d.luma - 8, "\(name): gamma ±50 (\(f(gd.luma)) / \(f(d.luma)) / \(f(gl.luma)))")
    set { $0.hue = 120 }; let hu = read(w, save: name + "-hue")
    let moved = abs(hu.r - d.r) + abs(hu.g - d.g) + abs(hu.b - d.b)
    check(moved > 8 && abs(hu.luma - d.luma) < 25, "\(name): hue 120° turns the colours (channels moved \(f(moved)), luma \(f(d.luma)) → \(f(hu.luma)))")
    // Vivid on standard video, and a preset with the figures one made from Vivid starts with: the same look
    Picture.index = 1; spin(0.8); let viv = read(w, save: name + "-vivid")
    Picture.index = 2; set { $0.vivid = true; $0.gamma = -8; $0.saturation = 3 }; let like = read(w, save: name + "-vivid-as-sliders")
    check(viv.luma < d.luma - 2 && abs(like.luma - viv.luma) <= 2.5 && abs(like.sat - viv.sat) <= 4, "\(name): Gamma −8, Saturation +3 looks like Vivid (luma \(f(d.luma)) Default, \(f(viv.luma)) Vivid, \(f(like.luma)) sliders; colour \(f(d.sat)) / \(f(viv.sat)) / \(f(like.sat)))")
    set { _ in }
    spin(4.5)                                  // past the 3 s idle trim
    set { $0.brightness = 50 }
    let late = read(w)
    check(late.luma > d.luma + 12 && !b.isPlaying, "\(name): after the idle trim a slider still changes the paused picture (\(f(d.luma)) → \(f(late.luma)))")
    Picture.index = 0; spin(0.8)
    let back = read(w)
    check(abs(back.luma - d.luma) <= tol && abs(back.sat - d.sat) <= tol, "\(name): Default brings the picture back (luma \(f(back.luma)) vs \(f(d.luma)))")
    obs.forEach { NotificationCenter.default.removeObserver($0) }
    w.orderOut(nil); wc.view.teardown(); spin(0.3)
}
// the order one steps through, a preset made from the mode in use, and a removed one falling back to its base
Picture.setForTest([]); Picture.index = 1
let made = Picture.add()
check(made.vivid && Picture.index == 2 && Picture.titles == ["Default", "Vivid", "Preset 1"], "a new preset starts from the mode in use (Vivid) and is chosen: \(Picture.titles)")
Picture.add(); var order: [Int] = []
for _ in 0..<5 { Picture.next(); order.append(Picture.index) }
check(order == [0, 1, 2, 3, 0], "Next Picture Mode steps Default, Vivid, each preset, round again: \(order)")
Picture.index = 2; Picture.removeActive()
check(Picture.index == 1 && Picture.titles == ["Default", "Vivid", "Preset 2"], "a deleted preset leaves its base: \(Picture.titles), mode \(Picture.index)")
let pane = AppearancePane()
check(pane.modeTitlesForTest.filter { !$0.isEmpty } == ["Default", "Vivid", "Preset 2", "New Preset"], "Settings lists them: \(pane.modeTitlesForTest)")
Picture.index = 0
pane.slidersForTest[0].doubleValue = 40; _ = pane.slidersForTest[0].sendAction(pane.slidersForTest[0].action, to: pane.slidersForTest[0].target)
check(Picture.index == 3 && Picture.active?.brightness == 40 && Picture.active?.vivid == false, "a slider moved in Default makes a preset with that figure: \(Picture.titles), brightness \(Picture.active?.brightness ?? -1)")
print(failures == 0 ? "all passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
