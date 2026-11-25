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
