import AppKit
// Draws About.credits() as the About panel would (its credits view is about 300 pt wide), in dark and light, to PNGs.
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
_ = NSApplication.shared
for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
    let ap = NSAppearance(named: look)!
    ap.performAsCurrentDrawingAppearance {
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 10))
        tv.appearance = ap
        tv.textStorage?.setAttributedString(About.credits())
        tv.textContainer!.containerSize = NSSize(width: 300, height: 1e6); tv.layoutManager!.ensureLayout(for: tv.textContainer!)
        tv.drawsBackground = true; tv.backgroundColor = look == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)
        let h = tv.layoutManager!.usedRect(for: tv.textContainer!).height + 16
        tv.setFrameSize(NSSize(width: 300, height: h))
        let rep = tv.bitmapImageRepForCachingDisplay(in: tv.bounds)!
        tv.cacheDisplay(in: tv.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/about-\(name).png"))
        print("about-\(name).png", Int(h))
    }
}
print(About.credits().string)
