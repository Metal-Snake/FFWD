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

// The real panel, transparent (a harness has no Info.plist, so the © text is passed in), to check the © line gets its link.
NSApp.setActivationPolicy(.accessory)
let copy = "© AmplifyInteractions.com"
NSApp.orderFrontStandardAboutPanel(options: [.credits: About.credits(), NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): copy])
let panel = NSApp.windows.first { $0.isVisible && !($0 is NSMenu) }
panel?.alphaValue = 0
if let f = About.linkCopyright(copy) {
    let a = f.attributedStringValue
    let link = a.length > 0 ? a.attribute(.link, at: 0, effectiveRange: nil) : nil
    print("copyright field:", f.stringValue, "link:", link.map { "\($0)" } ?? "NONE", "selectable:", f.isSelectable)
    if let w = panel, let v = w.contentView {
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/about-panel.png"))
        print("about-panel.png")
    }
} else { print("copyright field: NOT FOUND") }
panel?.close()

// Layout of the panel's bottom strip: the © label, the line above it, and what holds the label in place.
NSApp.orderFrontStandardAboutPanel(options: [.credits: About.credits(), NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): copy])
if let w = NSApp.windows.first(where: { $0.isVisible && $0.title.isEmpty || $0.isVisible }), let v = w.contentView {
    w.alphaValue = 0
    let f = About.linkCopyright(copy); v.layoutSubtreeIfNeeded(); if let st = v.subviews.first as? NSStackView { print("insets", st.edgeInsets, "spacing", st.spacing) }
    func dump(_ x: NSView, _ d: Int) {
        print(String(repeating: "  ", count: d), type(of: x), x.frame, x.translatesAutoresizingMaskIntoConstraints ? "tamic" : "AL", (x as? NSTextField)?.stringValue.prefix(30) ?? "")
        x.subviews.forEach { dump($0, d + 1) }
    }
    dump(v, 0)
    if let f, let s = f.superview {
        print("field cell:", type(of: f.cell!), "font:", f.font!.pointSize, "fitting:", f.fittingSize, "intrinsic:", f.intrinsicContentSize)
        for c in s.constraints where c.firstItem === f || c.secondItem === f { print(" ", c) }
        for c in f.constraints { print(" own", c) }
    }
    w.close()
}
