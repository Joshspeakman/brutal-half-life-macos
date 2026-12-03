import AppKit
import QuartzCore

// The launch window, laid out like the other native ports': the mod's emblem and title, rows that cycle through their
// choices (Start, Difficulty), a tile for each group of settings that opens it as a panel over the window (Back
// replaces Quit while one is open; Key Guide and Updates run their own action), Quit and Play. Arrows, Return and
// Escape work as in the ports; a controller too (main.swift).
// Dressed as the mod is, and moving: frames of the game itself (tools/bhl_frames.py, captured at install) and the mod's
// own menu art drifting and crossfading behind it in a blood-red grade, red smoke rolling, sparks flying and dust
// falling, the skull-faced Gordon in a Black Mesa frame (hazard stripes, rivets, an amber warning light turning),
// Play's red glow breathing. The still part (title, rows, tiles, buttons, an open panel) is drawn once into a picture
// and again only when it changes; the glows are sprites drawn once: 60 fps.

final class LaunchRow {
    struct Choice { let value: String; let label: String; let note: String }
    let title: String
    var choices: [Choice]
    var index: Int
    var activate: (() -> Void)?            // a row that runs something instead of cycling (Updates, Files)
    init(_ title: String, _ choices: [Choice], index: Int = 0) {
        self.title = title; self.choices = choices; self.index = min(max(index, 0), choices.count - 1)
    }
    var value: String { choices[index].value }
    var label: String { choices[index].label }
}

final class LaunchSection {
    let title: String
    let rows: [LaunchRow]
    var activate: (() -> Void)?
    var summary: (() -> String)?
    var caption: String?                   // a paragraph under the rows (Crash Log)
    init(_ title: String, rows: [LaunchRow] = []) { self.title = title; self.rows = rows }
}

private func hash01(_ x: Double) -> Double { let s = sin(x * 12.9898) * 43758.5453; return s - floor(s) }
let hevOrange = NSColor(srgbRed: 0.98, green: 0.58, blue: 0.12, alpha: 1)

final class LaunchView: NSView {
    var top: [LaunchRow] = []
    var sections: [LaunchSection] = []
    var open = -1                          // the open group, -1 none
    var focus = 0, hover = hitNone, pressed = hitNone
    var backdrop: NSImage?                 // the mod's menu art (the portrait is cut from it)
    var scenes: [NSImage] = []             // the backdrop's slides
    var emblem: NSImage?                   // the mod's λ emblem (launcherEmblem: cut from the menu art)
    var note = ""
    var playEnabled = true
    var t: Double = 0                      // the animation's clock
    var framesDrawn = 0
    var onPlay: (() -> Void)?, onQuit: (() -> Void)?, onChange: (() -> Void)?
    private var cache: [String: NSImage] = [:], uiSig = ""

    static let hitNone = -1, hitPlay = 100, hitQuit = 101, hitBack = 102, hitSection = 200   // rows: 10*row + 0/1/2
    let topY: CGFloat = 236

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var rows: [LaunchRow] { open >= 0 ? sections[open].rows : top }
    var items: Int { rows.count + (open >= 0 ? 0 : sections.count) }   // what the keyboard moves between
    var portraitRect: NSRect { NSRect(x: bounds.width - 48 - 292, y: 30, width: 292, height: 372) }
    var flyRect: NSRect {                                             // an open group's panel, sized to its rows, above Back and Play
        let need = 96 + 74 * CGFloat(open >= 0 ? sections[open].rows.count : 0), h = min(max(need, 490), 520)
        return NSRect(x: 48, y: 30, width: bounds.width - 96, height: h)
    }
    func rowRect(_ k: Int) -> NSRect {
        if open >= 0 { let f = flyRect; return NSRect(x: f.minX + 40, y: f.minY + 78 + 74 * CGFloat(k), width: f.width - 80, height: 64) }
        return NSRect(x: 66, y: topY + 14 + 74 * CGFloat(k), width: 528, height: 64)
    }
    func arrow(_ k: Int, right: Bool) -> NSRect {
        let r = rowRect(k); return NSRect(x: right ? r.maxX - 34 : r.maxX - 300, y: r.minY + 6, width: 30, height: 30)
    }
    func valueRect(_ k: Int) -> NSRect { let r = rowRect(k); return NSRect(x: r.maxX - 268, y: r.minY + 7, width: 232, height: 30) }
    func sectionRect(_ i: Int) -> NSRect {
        let n = max(1, sections.count), g: CGFloat = 12, w = (bounds.width - 96 - CGFloat(n - 1) * g) / CGFloat(n)
        return NSRect(x: 48 + CGFloat(i) * (w + g), y: 434, width: w, height: 84)
    }
    var playRect: NSRect { NSRect(x: bounds.width - 48 - 236, y: bounds.height - 94, width: 236, height: 58) }
    var quitRect: NSRect { NSRect(x: bounds.width - 48 - 236 - 16 - 190, y: bounds.height - 92, width: 190, height: 54) }

    func hit(_ p: NSPoint) -> Int {
        if playRect.contains(p) { return LaunchView.hitPlay }
        if quitRect.contains(p) { return open >= 0 ? LaunchView.hitBack : LaunchView.hitQuit }
        if open < 0 { for i in sections.indices where sectionRect(i).contains(p) { return LaunchView.hitSection + i } }
        for k in rows.indices {
            if arrow(k, right: false).contains(p) { return 10 * k }
            if arrow(k, right: true).contains(p) { return 10 * k + 2 }
            if valueRect(k).contains(p) { return 10 * k + 1 }
        }
        if open >= 0 && !flyRect.contains(p) { return LaunchView.hitBack }   // a click outside the panel closes it
        return LaunchView.hitNone
    }
    func openSection(_ i: Int) {
        let s = sections[i]; focus = top.count + i
        if let run = s.activate { run(); needsDisplay = true; return }
        open = i; focus = 0; hover = LaunchView.hitNone; needsDisplay = true
    }
    func closeSection() {
        guard open >= 0 else { return }
        focus = top.count + open; open = -1; hover = LaunchView.hitNone; needsDisplay = true
    }
    override func updateTrackingAreas() {
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseMoved(with e: NSEvent) {
        let h = hit(convert(e.locationInWindow, from: nil)); if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseDown(with e: NSEvent) { pressed = hit(convert(e.locationInWindow, from: nil)); needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        let h = hit(convert(e.locationInWindow, from: nil)), p = pressed; pressed = LaunchView.hitNone; needsDisplay = true
        guard h == p, h != LaunchView.hitNone else { return }
        switch h {
        case LaunchView.hitPlay: if playEnabled { onPlay?() }
        case LaunchView.hitQuit: onQuit?()
        case LaunchView.hitBack: closeSection()
        case LaunchView.hitSection...: openSection(h - LaunchView.hitSection)
        default:
            let k = h / 10; focus = k
            if let run = rows[k].activate { run(); needsDisplay = true; return }
            step(k, by: h % 10 == 0 ? -1 : 1)
        }
    }
    func step(_ k: Int, by dir: Int) {
        if k >= rows.count { let n = items; focus = (focus + dir + n) % n; needsDisplay = true; return }   // the group tiles
        let r = rows[k]
        if let run = r.activate { run(); needsDisplay = true; return }
        r.index = (r.index + dir + r.choices.count) % r.choices.count; needsDisplay = true
        onChange?()
    }
    override func keyDown(with e: NSEvent) {
        let n = items, rc = rows.count
        switch e.keyCode {
        case 0x24, 0x4c:                                           // Return, Enter
            if focus >= rc { openSection(focus - rc); return }
            if let run = rows[focus].activate { run(); needsDisplay = true; return }
            if open >= 0 { closeSection(); return }
            if playEnabled { onPlay?() }
        case 0x35: if open >= 0 { closeSection() } else { onQuit?() }   // Escape
        case 0x7e: focus = (focus + n - 1) % n; needsDisplay = true
        case 0x7d: focus = (focus + 1) % n; needsDisplay = true
        case 0x7b: step(focus, by: -1)
        case 0x7c: step(focus, by: 1)
        default: super.keyDown(with: e)
        }
    }

    // ------------------------------------------------------------ drawing helpers
    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }
    /// a picture drawn once (at the display's scale), its context flipped like the view
    private func offscreen(_ size: NSSize, _ scale: CGFloat, _ draw: () -> Void) -> NSImage {
        let rep0 = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded(.up)), pixelsHigh: Int((size.height * scale).rounded(.up)),
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let rep = rep0.retagging(with: .sRGB) ?? rep0
        rep.size = size
        let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        NSGraphicsContext.saveGraphicsState()
        cg.translateBy(x: 0, y: size.height); cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: size); img.addRepresentation(rep); return img
    }
    /// an image filling a rectangle, zoomed z, its aspect kept, cropped around (fx, fy) of the image (0...1, y down)
    private func fillZ(_ img: NSImage, _ r: NSRect, _ alpha: CGFloat, _ z: CGFloat, _ fx: CGFloat, _ fy: CGFloat, _ q: NSImageInterpolation = .medium) {
        let s = img.size; guard s.width > 0, s.height > 0 else { return }
        let k = max(r.width / s.width, r.height / s.height) * z, w = r.width / k, h = r.height / k
        img.draw(in: r, from: NSRect(x: (s.width - w) * fx, y: (s.height - h) * (1 - fy), width: w, height: h), operation: .sourceOver, fraction: alpha,
                 respectFlipped: true, hints: [.interpolation: q])
    }
    /// a soft round glow, drawn once small and scaled up
    private func sprite(_ key: String, _ colors: [NSColor]) -> NSImage {
        if let c = cache[key] { return c }
        let c = offscreen(NSSize(width: 128, height: 128), 1) {
            NSGradient(colors: colors)!.draw(fromCenter: NSPoint(x: 64, y: 64), radius: 0, toCenter: NSPoint(x: 64, y: 64), radius: 64, options: [])
        }
        cache[key] = c; return c
    }
    private func spriteAt(_ img: NSImage, _ c: NSPoint, _ rx: CGFloat, _ ry: CGFloat, _ alpha: CGFloat) {
        guard alpha > 0.002 else { return }
        img.draw(in: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry), from: .zero, operation: .sourceOver, fraction: min(1, alpha),
                 respectFlipped: true, hints: [.interpolation: NSImageInterpolation.low])
    }
    private func shadow(_ blur: CGFloat = 3, dy: CGFloat = -1, alpha: CGFloat = 0.9) -> NSShadow {
        let s = NSShadow(); s.shadowColor = NSColor(white: 0, alpha: alpha); s.shadowOffset = NSSize(width: 0, height: dy); s.shadowBlurRadius = blur; return s
    }
    private func text(_ s: String, _ font: NSFont, _ color: NSColor, _ r: NSRect, align: NSTextAlignment, shadow sh: NSShadow? = nil, kern: CGFloat = 0) {
        let ps = NSMutableParagraphStyle(); ps.alignment = align; ps.lineBreakMode = .byTruncatingTail
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: ps, .kern: kern]
        if let sh = sh { a[.shadow] = sh }
        (s as NSString).draw(in: r, withAttributes: a)
    }
    /// corner brackets, like the marks of the ports' launchers
    private func brackets(_ r: NSRect, _ len: CGFloat, _ w: CGFloat, _ c: NSColor) {
        c.setStroke(); let p = NSBezierPath(); p.lineWidth = w; p.lineCapStyle = .square
        let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
        p.move(to: NSPoint(x: x0, y: y0 + len)); p.line(to: NSPoint(x: x0, y: y0)); p.line(to: NSPoint(x: x0 + len, y: y0))
        p.move(to: NSPoint(x: x1 - len, y: y0)); p.line(to: NSPoint(x: x1, y: y0)); p.line(to: NSPoint(x: x1, y: y0 + len))
        p.move(to: NSPoint(x: x1, y: y1 - len)); p.line(to: NSPoint(x: x1, y: y1)); p.line(to: NSPoint(x: x1 - len, y: y1))
        p.move(to: NSPoint(x: x0 + len, y: y1)); p.line(to: NSPoint(x: x0, y: y1)); p.line(to: NSPoint(x: x0, y: y1 - len))
        p.stroke()
    }
    private func fillOver(_ r: NSRect) { r.fill(using: .sourceOver) }
    /// Black Mesa's hazard stripes, clipped to a rectangle
    private func hazard(_ r: NSRect, alpha: CGFloat = 1) {
        NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: r).addClip()
        NSColor(srgbRed: 0.06, green: 0.05, blue: 0.04, alpha: alpha).setFill(); r.fill()
        NSColor(srgbRed: 0.95, green: 0.72, blue: 0.10, alpha: alpha).setFill()
        var x = r.minX - r.height
        while x < r.maxX + r.height {
            let p = NSBezierPath(); p.move(to: NSPoint(x: x, y: r.maxY)); p.line(to: NSPoint(x: x + 9, y: r.maxY))
            p.line(to: NSPoint(x: x + 9 + r.height, y: r.minY)); p.line(to: NSPoint(x: x + r.height, y: r.minY)); p.close(); p.fill()
            x += 18
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    private func rivet(_ c: NSPoint) {
        let d = NSRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)
        NSGradient(colorsAndLocations: (NSColor(white: 0.85, alpha: 1), 0), (NSColor(white: 0.40, alpha: 1), 0.6), (NSColor(white: 0.12, alpha: 1), 1))!
            .draw(in: NSBezierPath(ovalIn: d), relativeCenterPosition: NSPoint(x: -0.35, y: 0.35))
    }
    /// a panel of the facility's steel: dark, a red hairline, brackets at the corners
    private func plate(_ r: NSRect, lit: Bool, focused: Bool) {
        NSGradient(colorsAndLocations: (NSColor(srgbRed: 0.10, green: 0.07, blue: 0.065, alpha: 0.86), 0), (NSColor(srgbRed: 0.04, green: 0.025, blue: 0.025, alpha: 0.92), 1))!
            .draw(in: r, angle: -90)
        if lit { accent.withAlphaComponent(0.16).setFill(); fillOver(r) }
        (focused ? NSColor.white : lit ? accent : accentDim.withAlphaComponent(0.85)).setStroke()
        let b = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); b.lineWidth = focused ? 1.5 : 1; b.stroke()
        brackets(r.insetBy(dx: -4, dy: -4), 10, 2, focused || lit ? accent : accentDim)
    }
    private func button(_ r: NSRect, _ title: String, code: Int, primary: Bool, enabled: Bool = true) {
        let hot = enabled && hover == code, down = enabled && pressed == code
        if primary {
            NSGradient(colorsAndLocations: (NSColor(srgbRed: down ? 0.45 : hot ? 0.78 : 0.66, green: 0.08, blue: 0.05, alpha: enabled ? 1 : 0.4), 0),
                       (NSColor(srgbRed: 0.36, green: 0.04, blue: 0.03, alpha: enabled ? 1 : 0.4), 1))!.draw(in: r, angle: down ? 90 : -90)
        } else {
            (down ? accent.withAlphaComponent(0.45) : hot ? accent.withAlphaComponent(0.28) : NSColor(white: 0, alpha: 0.66)).setFill(); fillOver(r)
        }
        let line = enabled && (primary || hot) ? accent : accentDim
        line.setStroke(); let b = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); b.lineWidth = 1; b.stroke()
        brackets(r.insetBy(dx: -4, dy: -4), 12, 2, primary && enabled ? hevOrange : line)
        let font = din(primary ? 32 : 26)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: !enabled ? dimColor : hot || primary ? NSColor.white : textColor,
                                                    .shadow: shadow(2, dy: -1.5), .kern: 5]
        let size = (title as NSString).size(withAttributes: attrs)          // the capitals centred on the button
        (title as NSString).draw(at: NSPoint(x: r.midX - size.width / 2, y: (r.midY + font.capHeight / 2 - font.ascender).rounded()), withAttributes: attrs)
    }
    private func drawArrow(_ r: NSRect, right: Bool, lit: Bool) {
        let p = NSBezierPath(), x0 = r.minX + 9, x1 = r.maxX - 9, y0 = r.minY + 7, y1 = r.maxY - 7, ym = r.midY
        if right { p.move(to: NSPoint(x: x0, y: y0)); p.line(to: NSPoint(x: x1, y: ym)); p.line(to: NSPoint(x: x0, y: y1)) }
        else { p.move(to: NSPoint(x: x1, y: y0)); p.line(to: NSPoint(x: x0, y: ym)); p.line(to: NSPoint(x: x1, y: y1)) }
        p.close(); (lit ? NSColor.white : accent).setFill(); p.fill()
    }
    private func drawRows(_ sh: NSShadow, lit: Bool) {
        for (k, row) in rows.enumerated() {
            let r = rowRect(k), choice = row.choices[row.index]
            if lit && k == focus {
                accent.withAlphaComponent(0.14).setFill(); fillOver(r.insetBy(dx: -10, dy: -2))
                accent.setFill(); NSRect(x: r.minX - 10, y: r.minY - 2, width: 3, height: r.height + 4).fill()
            }
            text(row.title.uppercased(), din(24), accent, NSRect(x: r.minX + 4, y: r.minY + 10, width: 230, height: 30), align: .left, shadow: sh, kern: 2)
            if row.activate == nil {
                drawArrow(arrow(k, right: false), right: false, lit: lit && hover == 10 * k)
                drawArrow(arrow(k, right: true), right: true, lit: lit && hover == 10 * k + 2)
            }
            text(choice.label, body(20, bold: true), lit && hover == 10 * k + 1 ? .white : textColor, valueRect(k), align: .center, shadow: sh, kern: 0.5)
            text(choice.note, body(12.5), dimColor, NSRect(x: r.maxX - 310, y: r.minY + 40, width: 320, height: 18), align: .center)
            if k + 1 < rows.count { accentDim.withAlphaComponent(0.35).setFill(); fillOver(NSRect(x: r.minX, y: r.maxY + 5, width: r.width, height: 1)) }
        }
    }

    // ------------------------------------------------------------ the moving part
    /// the slides: each drifting from when it starts fading in until it has faded out, crossfading into the next
    private func drawSlides(_ r: NSRect) {
        let n = scenes.count; guard n > 0 else { return }
        let tt = max(0, t), per = 8.0, fadeT = 1.8
        func slide(_ j: Int, _ local: Double, _ a: CGFloat) {
            let p = local / (per + fadeT), dir: Double = j % 2 == 1 ? 1 : -1
            fillZ(scenes[j % n], r, a, CGFloat(1.05 + 0.07 * p), CGFloat(0.5 + dir * 0.08 * (p - 0.5)), 0.42)
        }
        if n == 1 { fillZ(scenes[0], r, 1, CGFloat(1.08 + 0.035 * sin(tt * 0.11)), CGFloat(0.5 + 0.06 * sin(tt * 0.07)), 0.42); return }
        let k = Int(tt / per), local = tt - Double(k) * per
        if local < fadeT && k > 0 { slide(k - 1, local + per, 1); slide(k, local, CGFloat(local / fadeT)) } else { slide(k, local, 1) }
    }
    /// drawn once: the blood-red grade over the slides, darker at the left (the title) and below (the tiles)
    private var grade: NSImage {
        if let c = cache["grade"] { return c }
        let b = bounds
        let c = offscreen(b.size, 1) {
            NSColor(srgbRed: 0.45, green: 0.02, blue: 0.01, alpha: 0.20).setFill(); b.fill(using: .sourceOver)
            NSGradient(colorsAndLocations: (NSColor(srgbRed: 0.03, green: 0.0, blue: 0.0, alpha: 0.80), 0), (NSColor(srgbRed: 0.03, green: 0.0, blue: 0.0, alpha: 0.45), 0.45),
                       (NSColor(srgbRed: 0.03, green: 0.0, blue: 0.0, alpha: 0.10), 0.80))!.draw(in: b, angle: 0)
            NSGradient(colorsAndLocations: (NSColor(white: 0, alpha: 0.15), 0), (NSColor(white: 0, alpha: 0), 0.30),
                       (NSColor(srgbRed: 0.03, green: 0.0, blue: 0.0, alpha: 0.55), 0.62), (NSColor(srgbRed: 0.02, green: 0.0, blue: 0.0, alpha: 0.92), 0.82),
                       (NSColor(srgbRed: 0.02, green: 0.0, blue: 0.0, alpha: 0.96), 1))!.draw(in: b, angle: -90)
            NSGradient(starting: NSColor(white: 0, alpha: 0), ending: NSColor(white: 0, alpha: 0.5))!.draw(in: b, relativeCenterPosition: NSPoint(x: 0.15, y: 0.1))
        }
        cache["grade"] = c; return c
    }
    /// the portrait inside its frame (the frame is in the still part): the menu art's skull-faced Gordon, drifting
    private func drawPortrait(_ inner: NSRect) {
        NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: inner).addClip()
        NSColor(srgbRed: 0.08, green: 0.0, blue: 0.0, alpha: 1).setFill(); inner.fill()
        if let art = backdrop { fillZ(art, inner, 1, CGFloat(1.0 + 0.025 * sin(t * 0.21)), CGFloat(0.93 + 0.01 * sin(t * 0.13)), 0.18, .high) }
        else if let e = emblem { e.draw(in: inner.insetBy(dx: 30, dy: 70), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
        // the warning light's sweep across it
        let ph = fmod(t * 0.9, 2 * Double.pi), sweep = CGFloat(max(0, cos(ph)))
        hevOrange.withAlphaComponent(0.10 * sweep).setFill(); inner.fill(using: .sourceOver)
        NSGradient(colorsAndLocations: (NSColor(white: 0, alpha: 0), 0.6), (NSColor(srgbRed: 0.05, green: 0.0, blue: 0.0, alpha: 0.92), 1))!.draw(in: inner, angle: 90)
        NSGraphicsContext.restoreGraphicsState()
    }
    private var signature: String {
        var s = "\(open)|\(focus)|\(hover)|\(pressed)|\(playEnabled)|\(note)|\(scale)"
        for r in top { s += "|\(r.index)" }
        for sec in sections { s += "|" + (sec.summary?() ?? ""); for r in sec.rows { s += ",\(r.index)\(r.label)" } }
        return s
    }
    override func draw(_ dirtyRect: NSRect) {
        framesDrawn += 1
        let b = bounds, W = b.width, H = b.height, T = t
        if cache["scale"]?.size.width != scale { cache.removeAll(); cache["scale"] = NSImage(size: NSSize(width: scale, height: 1)) }   // (another display)
        NSColor(srgbRed: 0.05, green: 0.01, blue: 0.01, alpha: 1).setFill(); b.fill()
        drawSlides(b)
        grade.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.low])
        // red smoke rolling across, low and slow
        let smoke = sprite("smoke", [NSColor(srgbRed: 0.40, green: 0.04, blue: 0.02, alpha: 1), NSColor(srgbRed: 0.30, green: 0.02, blue: 0.01, alpha: 0.45), NSColor(srgbRed: 0.2, green: 0, blue: 0, alpha: 0)])
        for i in 0..<7 {
            let d = Double(i), sp = 0.5 + hash01(d * 3.1), y = H * (0.40 + 0.55 * hash01(d * 7.7)), r = 150 + 170 * hash01(d * 1.3)
            let x = fmod(hash01(d * 5.9) * (W + 2 * r) + T * 9 * sp, W + 2 * r) - r
            spriteAt(smoke, NSPoint(x: x, y: y + 12 * sin(T * 0.2 + d)), r, r * 0.6, CGFloat(0.16 + 0.06 * sin(T * 0.3 + d)))
        }
        // the warning light turning above the portrait, its glow on the wall
        let pr = portraitRect, glow = sprite("amber", [hevOrange, hevOrange.withAlphaComponent(0.3), NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 0)])
        let beat = CGFloat(max(0, cos(fmod(T * 0.9, 2 * Double.pi))))
        spriteAt(glow, NSPoint(x: pr.midX, y: pr.minY + 4), 260 * (0.6 + 0.4 * beat), 120, 0.10 + 0.32 * beat)
        let blood = sprite("blood", [accent, accent.withAlphaComponent(0.3), NSColor(srgbRed: 0.5, green: 0, blue: 0, alpha: 0)])
        spriteAt(blood, NSPoint(x: 250, y: 110), 330, 120, CGFloat(0.16 + 0.06 * sin(T * 1.1)))
        // sparks: short bursts flying from somewhere off the floor and falling; dust drifting down
        let spark = sprite("spark", [NSColor(srgbRed: 1, green: 0.92, blue: 0.6, alpha: 1), hevOrange.withAlphaComponent(0.35), NSColor(srgbRed: 1, green: 0.4, blue: 0, alpha: 0)])
        for burst in 0..<3 {
            let period = 3.7 + Double(burst) * 1.3, k = floor((T + Double(burst) * 1.1) / period), local = (T + Double(burst) * 1.1) - k * period
            guard local < 1.4 else { continue }
            let ox = 80 + (W - 160) * hash01(k * 7.3 + Double(burst)), oy = H * (0.55 + 0.35 * hash01(k * 3.1 + Double(burst)))
            for j in 0..<14 {
                let a = hash01(k * 11 + Double(j)) * Double.pi - Double.pi, v = 120 + 220 * hash01(k * 5 + Double(j) * 1.7)
                let x = ox + cos(a) * v * local, y = oy + sin(a) * v * local + 260 * local * local, life = CGFloat(1 - local / 1.4)
                spriteAt(spark, NSPoint(x: x, y: y), 4 * life + 1, 4 * life + 1, life)
            }
        }
        let mote = sprite("mote", [NSColor(srgbRed: 1, green: 0.85, blue: 0.75, alpha: 1), NSColor(srgbRed: 0.8, green: 0.5, blue: 0.45, alpha: 0.3), NSColor(white: 0, alpha: 0)])
        for i in 0..<50 {
            let d = Double(i), sp = 0.3 + hash01(d * 0.577 + 3), y = fmod(hash01(d * 2.414 + 7) * (H + 40) + T * 14 * sp, H + 40) - 20
            var x = fmod(hash01(d * 1.618 + 2) * (W + 80) - T * 5 * sp + 16 * sin(T * 0.4 * sp + d * 1.7), W + 80); if x < 0 { x += W + 80 }
            let r = CGFloat(1.0 + 1.8 * sp)
            spriteAt(mote, NSPoint(x: x - 40, y: y), r, r, CGFloat((0.18 + 0.25 * abs(sin(T * 0.7 * sp + d))) * 0.6))
        }
        drawPortrait(pr.insetBy(dx: 14, dy: 14))
        // Play's glow breathing (the button itself is in the still part, over it)
        if playEnabled {
            let p = playRect; spriteAt(blood, NSPoint(x: p.midX, y: p.midY), p.width * 0.8, p.height * 1.2, CGFloat(hover == LaunchView.hitPlay ? 0.75 : 0.32 + 0.16 * sin(T * 2.0)))
        }
        // the still part: drawn again only when what it shows changes
        let sig = signature
        if cache["ui"] == nil || sig != uiSig { cache["ui"] = offscreen(b.size, scale) { self.drawStill() }; uiSig = sig }
        cache["ui"]!.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    /// the still part of the window (into a picture: see draw)
    private func drawStill() {
        let b = bounds, sh = shadow(), top = open < 0
        // the portrait's frame: dark steel, hazard stripes along its head and foot, rivets; its window left clear
        do {
            let pr = portraitRect, inner = pr.insetBy(dx: 14, dy: 14)
            NSGraphicsContext.saveGraphicsState(); shadow(18, dy: -6, alpha: 0.85).set()
            NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1).setFill(); pr.fill(); NSGraphicsContext.restoreGraphicsState()
            NSGradient(colorsAndLocations: (NSColor(white: 0.30, alpha: 1), 0), (NSColor(white: 0.14, alpha: 1), 0.5), (NSColor(white: 0.07, alpha: 1), 1))!.draw(in: pr, angle: -70)
            hazard(NSRect(x: pr.minX + 4, y: pr.minY + 3, width: pr.width - 8, height: 8))
            hazard(NSRect(x: pr.minX + 4, y: pr.maxY - 11, width: pr.width - 8, height: 8))
            NSColor(white: 0.75, alpha: 0.6).setStroke(); let hi = NSBezierPath(rect: pr.insetBy(dx: 0.5, dy: 0.5)); hi.lineWidth = 1; hi.stroke()
            for y in stride(from: pr.minY + 30, through: pr.maxY - 30, by: (pr.height - 60) / 5) { rivet(NSPoint(x: pr.minX + 7, y: y)); rivet(NSPoint(x: pr.maxX - 7, y: y)) }
            inner.fill(using: .clear)
            NSColor(white: 0, alpha: 0.9).setStroke(); let f1 = NSBezierPath(rect: inner.insetBy(dx: -1, dy: -1)); f1.lineWidth = 2; f1.stroke()
            brackets(pr.insetBy(dx: -6, dy: -6), 18, 2.5, accent)
            text("BLACK MESA RESEARCH FACILITY", din(15), textColor, NSRect(x: inner.minX, y: inner.maxY - 30, width: inner.width, height: 20), align: .center, shadow: sh, kern: 2.5)
        }
        // the title: the mod's emblem, BRUTAL HALF-LIFE, the edition under it
        if let e = emblem {
            NSGraphicsContext.saveGraphicsState(); shadow(14, dy: -2, alpha: 0.9).set()
            e.draw(in: NSRect(x: 44, y: 34, width: 132, height: 132), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        }
        let tx: CGFloat = emblem == nil ? 48 : 192
        text("BRUTAL", din(70), .white, NSRect(x: tx, y: 30, width: 420, height: 76), align: .left, shadow: shadow(14, dy: 0), kern: 9)
        text("HALF-LIFE", din(70), accent, NSRect(x: tx, y: 94, width: 420, height: 76), align: .left, shadow: shadow(14, dy: 0), kern: 9)
        text("VERSION 3  ·  NATIVE EDITION FOR macOS  ·  METAL", din(15), hevOrange, NSRect(x: 50, y: 182, width: 540, height: 20), align: .left, shadow: sh, kern: 3)
        text("Gordon Freeman's first day at Black Mesa, with the gore, the guns and the kills turned all the way up.",
             body(14.5), textColor.withAlphaComponent(0.9), NSRect(x: 50, y: 204, width: 540, height: 22), align: .left, shadow: sh)
        // the rows (Start, Difficulty) on a panel
        let rp = NSRect(x: 48, y: topY, width: 564, height: 74 * CGFloat(self.top.count) + 14)
        let savedOpen = open; open = -1
        plate(rp, lit: false, focused: false)
        drawRows(sh, lit: top)
        // a tile per group: its title, what it is set to
        for (i, s) in sections.enumerated() {
            let r = sectionRect(i), hot = top && hover == LaunchView.hitSection + i, foc = top && focus == self.top.count + i
            plate(r, lit: hot || foc, focused: foc)
            text(s.title.uppercased(), din(20), accent, NSRect(x: r.minX + 14, y: r.minY + 10, width: r.width - 24, height: 24), align: .left, shadow: sh, kern: 2.5)
            let summary = s.summary?() ?? s.rows.map { $0.label }.joined(separator: " · ")
            let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byWordWrapping
            (summary as NSString).draw(with: NSRect(x: r.minX + 14, y: r.minY + 38, width: r.width - 24, height: 38), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                       attributes: [.font: body(13), .foregroundColor: hot || foc ? textColor : dimColor, .paragraphStyle: ps, .shadow: sh])
        }
        open = savedOpen
        // the note (or a hint) at the foot, left of the buttons
        let hint = !note.isEmpty ? note : "Arrows move  ·  Return chooses  ·  Esc quits"
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byWordWrapping
        (hint as NSString).draw(with: NSRect(x: 50, y: b.height - 86, width: quitRect.minX - 80, height: 40), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: body(13), .foregroundColor: dimColor, .paragraphStyle: ps, .shadow: sh])
        accentDim.withAlphaComponent(0.6).setFill(); fillOver(NSRect(x: 48, y: b.height - 112, width: b.width - 96, height: 1))
        // an open group: a panel over the window
        if open >= 0 {
            NSColor(srgbRed: 0.02, green: 0, blue: 0, alpha: 0.66).setFill(); fillOver(NSRect(x: 0, y: 0, width: b.width, height: b.height - 114))
            let f = flyRect
            NSGraphicsContext.saveGraphicsState(); shadow(24, dy: 0).set(); NSColor(srgbRed: 0.06, green: 0.03, blue: 0.03, alpha: 0.985).setFill(); f.fill(); NSGraphicsContext.restoreGraphicsState()
            hazard(NSRect(x: f.minX, y: f.minY, width: f.width, height: 6), alpha: 0.9)
            accentDim.setStroke(); let fp = NSBezierPath(rect: f.insetBy(dx: 0.5, dy: 0.5)); fp.lineWidth = 1; fp.stroke()
            brackets(f.insetBy(dx: -5, dy: -5), 22, 3, accent)
            text(sections[open].title.uppercased(), din(32), accent, NSRect(x: f.minX, y: f.minY + 20, width: f.width, height: 38), align: .center, shadow: sh, kern: 6)
            accentDim.withAlphaComponent(0.6).setFill(); fillOver(NSRect(x: f.minX + 30, y: f.minY + 64, width: f.width - 60, height: 1))
            drawRows(sh, lit: true)
            if let cap = sections[open].caption, !rows.isEmpty {
                let last = rowRect(rows.count - 1)
                (cap as NSString).draw(with: NSRect(x: last.minX + 4, y: last.maxY + 22, width: last.width - 8, height: 110), options: [.usesLineFragmentOrigin],
                                       attributes: [.font: body(15), .foregroundColor: textColor])
            }
        }
        button(quitRect, open >= 0 ? "BACK" : "QUIT", code: open >= 0 ? LaunchView.hitBack : LaunchView.hitQuit, primary: false)
        button(playRect, "PLAY", code: LaunchView.hitPlay, primary: true, enabled: playEnabled)
    }
}
