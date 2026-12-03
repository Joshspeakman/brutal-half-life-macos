import AppKit

// The launch window's palette and type, as in the other native ports' launchers (Dungeon Siege, Delta Force), with
// Brutal Half-Life's blood red as the accent.
let accent = NSColor(srgbRed: 0.93, green: 0.25, blue: 0.18, alpha: 1)
let accentDim = NSColor(srgbRed: 0.56, green: 0.14, blue: 0.10, alpha: 1)
let textColor = NSColor(srgbRed: 0.93, green: 0.93, blue: 0.88, alpha: 1)
let dimColor = NSColor(srgbRed: 0.66, green: 0.66, blue: 0.6, alpha: 1)
func din(_ size: CGFloat) -> NSFont { NSFont(name: "DINCondensed-Bold", size: size) ?? .systemFont(ofSize: size, weight: .bold) }
func body(_ size: CGFloat, bold: Bool = false) -> NSFont {
    NSFont(name: bold ? "AvenirNextCondensed-DemiBold" : "AvenirNextCondensed-Medium", size: size)
        ?? .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
}

/// The user's home folder: $HOME (tests point it elsewhere; BHL_LAUNCHER_HOME too), else the account's.
func userHome() -> URL {
    let env = ProcessInfo.processInfo.environment
    if let h = env["BHL_LAUNCHER_HOME"] ?? env["HOME"], !h.isEmpty { return URL(fileURLWithPath: h) }
    return FileManager.default.homeDirectoryForCurrentUser
}

/// The launch window's art: the mod's own menu background, emblem and chapter pictures (tools/bhl_art.py, in the app),
/// and frames of the game itself (tools/bhl_frames.py, play-<n>.jpg, in the data folder's art/: kept across updates).
func launcherArt(_ name: String) -> NSImage? {
    // the app's own, else the data folder's (the drag-and-drop app's setup makes its art there)
    let env = ProcessInfo.processInfo.environment
    let data = env["BHL_DATA_DIR"] ?? Bundle.main.object(forInfoDictionaryKey: "BHLDataDirectory") as? String
    let dirs = [Bundle.main.resourceURL?.appendingPathComponent("art"),
                data.map { URL(fileURLWithPath: $0).appendingPathComponent("art") }].compactMap { $0 }
    for dir in dirs {
        for ext in ["png", "jpg"] {
            if let image = NSImage(contentsOf: dir.appendingPathComponent("\(name).\(ext)")), image.size.width > 16 { return image }
        }
    }
    return nil
}

/// The title's emblem: the stone λ disc from the mod's menu background (its ring centred 24.06% across and 28.8% down,
/// its radius 20.46% of the height), cut round at the art's own resolution (about 440 pixels across, sharp at twice the
/// size it's drawn); without that art, game.ico's largest image (logo.png, a small icon blown up).
func launcherEmblem(_ backdrop: NSImage?) -> NSImage? {
    guard let art = backdrop, let cg = art.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.height >= 540 else { return launcherArt("logo") }
    let w = CGFloat(cg.width), h = CGFloat(cg.height)
    let r = (h * 0.2046).rounded(.down), side = Int(r * 2)
    let crop = CGRect(x: (w * 0.2406 - r).rounded(), y: (h * 0.2880 - r).rounded(), width: r * 2, height: r * 2)   // (y down)
    guard let disc = cg.cropping(to: crop),
          let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: bitmap) else { return launcherArt("logo") }
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    ctx.cgContext.addEllipse(in: rect.insetBy(dx: 1.5, dy: 1.5)); ctx.cgContext.clip()   // (just inside the ring's edge: no wall)
    ctx.cgContext.draw(disc, in: rect)
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: NSSize(width: side, height: side)); image.addRepresentation(bitmap)
    return image
}
