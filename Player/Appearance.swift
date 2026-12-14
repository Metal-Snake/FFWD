import AppKit

/// How the player's controls look (owner 2026-12-12: an alternate theme in the browser extension's style, Settings › Appearance).
/// Both fade up from the bottom edge. Standard is white; FFWD only recolours the speed and the played part of the seek bar in
/// FFWD's coral, as the extension's overlay draws them (owner 2026-12-12: no dark bar, no new elements).
enum PlayerStyle: Int {
    case standard, ffwd
    static let changed = Notification.Name("FFWDPlayerStyleChanged")
    private static let key = "playerStyle"
    static var current: PlayerStyle {
        get { PlayerStyle(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key); NotificationCenter.default.post(name: changed, object: nil) }
    }
    /// FFWD's coral (the extension's #ff7a5c).
    static let coral = NSColor(srgbRed: 1, green: 0x7a / 255.0, blue: 0x5c / 255.0, alpha: 1)
    /// The pill's fill: near black, a little more opaque under Increase Contrast, solid under Reduce Transparency.
    static func pillColor() -> CGColor {
        let w = NSWorkspace.shared
        return NSColor(srgbRed: 15 / 255.0, green: 15 / 255.0, blue: 16 / 255.0,
                       alpha: w.accessibilityDisplayShouldReduceTransparency ? 1 : w.accessibilityDisplayShouldIncreaseContrast ? 0.97 : 0.86).cgColor
    }
}

/// Settings › Appearance: how the controls look, and the picture (Default, Vivid and the owner's presets, 2026-12-13: sliders
/// that change the playing video as they move).
final class AppearancePane: NSObject {
    let view: NSView
    private let popup = NSPopUpButton()
    private var observers: [NSObjectProtocol] = []
    private let mode = NSPopUpButton(), base = NSPopUpButton(), rename = NSButton(), remove = NSButton(), reset = NSButton()
    private let baseLabel = NSTextField(labelWithString: "")
    private var sliders: [NSSlider] = [], figures: [NSTextField] = []
    private static let rows: [(String, Double, WritableKeyPath<PicturePreset, Double>)] = [
        ("Brightness:", 100, \.brightness), ("Contrast:", 100, \.contrast), ("Saturation:", 100, \.saturation), ("Gamma:", 100, \.gamma), ("Hue:", 180, \.hue)]

    override init() {
        func heading(_ t: String) -> NSTextField { let h = NSTextField(labelWithString: t); h.font = .systemFont(ofSize: 15, weight: .semibold); return h }
        func hint(_ t: String) -> NSTextField {
            let h = NSTextField(wrappingLabelWithString: t); h.font = .systemFont(ofSize: 11); h.textColor = .secondaryLabelColor
            h.preferredMaxLayoutWidth = 520; h.widthAnchor.constraint(equalToConstant: 520).isActive = true; return h
        }
        popup.addItems(withTitles: [L("Standard"), L("FFWD")])
        let row = NSStackView(views: [NSTextField(labelWithString: L("Controls:")), popup]); row.spacing = 8
        let styleHint = hint(L("Standard: white controls. FFWD: the speed and the played part of the seek bar in FFWD’s coral, like the browser extension."))

        for b in [rename, remove, reset] { b.bezelStyle = .rounded }
        rename.title = L("Rename…"); remove.title = L("Delete"); reset.title = L("Reset Sliders")
        let modeRow = NSStackView(views: [NSTextField(labelWithString: L("Mode:")), mode, rename, remove]); modeRow.spacing = 8
        base.addItems(withTitles: [L("As macOS shows it (Default)"), L("Mapped by FFWD (Vivid)")])
        baseLabel.stringValue = L("HDR video:")
        let grid = NSGridView()
        grid.rowSpacing = 8; grid.columnSpacing = 8
        grid.addRow(with: [baseLabel, base])
        for (n, r) in Self.rows.enumerated() {
            let sl = NSSlider(value: 0, minValue: -r.1, maxValue: r.1, target: nil, action: nil)
            sl.isContinuous = true; sl.tag = n; sl.widthAnchor.constraint(equalToConstant: 300).isActive = true
            sl.numberOfTickMarks = 3; sl.allowsTickMarkValuesOnly = false                 // the middle mark is "untouched"
            let fig = NSTextField(labelWithString: "0"); fig.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); fig.alignment = .right
            fig.widthAnchor.constraint(equalToConstant: 44).isActive = true
            let label = NSTextField(labelWithString: L(r.0))
            sl.setAccessibilityLabel(L(r.0).replacingOccurrences(of: ":", with: ""))
            sliders.append(sl); figures.append(fig)
            grid.addRow(with: [label, sl, fig])
        }
        grid.addRow(with: [NSGridCell.emptyContentView, reset])
        grid.column(at: 0).xPlacement = .trailing
        for r in 0..<grid.numberOfRows { grid.row(at: r).yPlacement = .center }
        let modeHint = hint(L("Default: macOS shows HDR video with your screen's extra brightness. Vivid: FFWD maps HDR itself for brighter mid-tones and fuller colour, and shows standard video with deeper shadows and richer colour. On standard video Vivid is the same as Gamma −8 with Saturation +3, which the sliders show while Vivid is chosen. Moving one there makes a preset that starts from those figures and leaves Vivid as it is."))
        let pictureHint = hint(L("Move a slider and the playing video changes with it. Moving one in Default or Vivid makes a new preset. View › Picture lists them, and Next Picture Mode steps through Default, Vivid and each preset. Web videos, AirPlay and a few files macOS plays itself (rotated ones, ones with built-in captions) stay unadjusted, and so do screenshots."))
        let stack = NSStackView(views: [heading(L("Player")), row, styleHint, heading(L("Picture")), modeRow, modeHint, grid, pictureHint])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.setCustomSpacing(24, after: styleHint); stack.setCustomSpacing(12, after: modeHint); stack.setCustomSpacing(12, after: grid)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        view = stack
        super.init()
        popup.target = self; popup.action = #selector(changed)
        mode.target = self; mode.action = #selector(modeChanged)
        base.target = self; base.action = #selector(baseChanged)
        rename.target = self; rename.action = #selector(renamePreset)
        remove.target = self; remove.action = #selector(removePreset)
        reset.target = self; reset.action = #selector(resetSliders)
        for sl in sliders { sl.target = self; sl.action = #selector(slid(_:)) }
        sync(); syncPicture()
        let nc = NotificationCenter.default
        observers = [nc.addObserver(forName: PlayerStyle.changed, object: nil, queue: .main) { [weak self] _ in self?.sync() },
                     nc.addObserver(forName: HDRMode.changed, object: nil, queue: .main) { [weak self] _ in self?.syncPicture() }]
    }
    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
    var popupForTest: NSPopUpButton { popup }
    var slidersForTest: [NSSlider] { sliders }
    var modeTitlesForTest: [String] { mode.itemTitles }
    func sync() { popup.selectItem(at: PlayerStyle.current.rawValue) }
    @objc private func changed() { PlayerStyle.current = PlayerStyle(rawValue: popup.indexOfSelectedItem) ?? .standard }

    /// The menu and the sliders as the mode in use has them (not while a slider is being dragged: `slid` shows its own figure).
    func syncPicture() {
        mode.removeAllItems(); mode.addItems(withTitles: Picture.titles)
        if !Picture.presets.isEmpty { mode.menu?.insertItem(.separator(), at: 2) }
        mode.menu?.addItem(.separator()); mode.addItem(withTitle: L("New Preset")); mode.lastItem?.tag = -1
        for (n, i) in mode.itemArray.filter({ !$0.isSeparatorItem && $0.tag != -1 }).enumerated() { i.tag = n }
        mode.selectItem(withTag: Picture.index)
        let p = Picture.active
        rename.isEnabled = p != nil; remove.isEnabled = p != nil; reset.isEnabled = p.map { !$0.isNeutral } ?? false
        base.isEnabled = p != nil; baseLabel.textColor = p != nil ? .labelColor : .tertiaryLabelColor
        base.selectItem(at: HDRMode.current.rawValue)
        // Vivid itself can't be edited, but its sliders show what it does to standard video: the baseline a preset made from it starts at
        let shown = p ?? Self.baseline
        for (n, r) in Self.rows.enumerated() { let v = shown[keyPath: r.2]; sliders[n].doubleValue = v; figures[n].stringValue = Self.figure(n, v) }
    }
    /// What the sliders show with no preset chosen: zeros in Default, Vivid's look in Vivid.
    private static var baseline: PicturePreset {
        var b = PicturePreset(name: "")
        if HDRMode.current == .vivid { b.gamma = Picture.vividLook.gamma; b.saturation = Picture.vividLook.saturation }
        return b
    }
    private static func figure(_ n: Int, _ v: Double) -> String { let i = Int(v.rounded()); return n == 4 ? "\(i)°" : i > 0 ? "+\(i)" : "\(i)" }
    @objc private func modeChanged() { if mode.selectedTag() == -1 { Picture.add() } else { Picture.index = mode.selectedTag() } }
    @objc private func baseChanged() { guard var p = Picture.active else { return }; p.vivid = base.indexOfSelectedItem == 1; Picture.update(p, live: false) }
    /// Every move of a slider goes to the video at once. In Default or Vivid the first move makes a preset from that mode.
    @objc private func slid(_ s: NSSlider) {
        let n = s.tag, r = Self.rows[n]
        let v = s.doubleValue.rounded()                              // every whole figure can be chosen (a hold at the middle skipped ±1 and ±2: owner 2026-12-13)
        if Picture.active == nil { guard v != Self.baseline[keyPath: r.2] else { return }; Picture.add(); s.doubleValue = v }
        guard var p = Picture.active else { return }
        p[keyPath: r.2] = v; figures[n].stringValue = Self.figure(n, v); reset.isEnabled = !p.isNeutral
        Picture.update(p, live: true)
    }
    @objc private func resetSliders() {
        guard var p = Picture.active else { return }
        for r in Self.rows { p[keyPath: r.2] = 0 }
        Picture.update(p, live: true); syncPicture()
    }
    @objc private func removePreset() { Picture.removeActive() }
    @objc private func renamePreset() {
        guard let p = Picture.active, let w = view.window else { return }
        let a = NSAlert(); a.messageText = L("Rename Preset")
        let f = NSTextField(string: p.name); f.frame = NSRect(x: 0, y: 0, width: 240, height: 24); a.accessoryView = f
        a.addButton(withTitle: L("Rename")); a.addButton(withTitle: L("Cancel")); a.window.initialFirstResponder = f
        a.beginSheetModal(for: w) { r in
            let name = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard r == .alertFirstButtonReturn, !name.isEmpty, var q = Picture.active, q.id == p.id else { return }
            q.name = String(name.prefix(40)); Picture.update(q, live: false)
        }
    }
}
