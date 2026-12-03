import AppKit
import Darwin

/// The crash log (the launch window's Crash Log group: "Keep a crash log", on unless the player turns it off).
///
/// When the game stops unexpectedly the launcher writes a short text report, saves it in the data folder's crash-logs
/// folder (the newest 20 kept), shows it, and offers to send it. What goes in is what helps find the fault and nothing
/// about the player: the game and its build, how it ended, the game's own error line, the system's crash summary (the
/// faulting thread's first frames) when it died on a signal, the macOS version and Mac model, the display options, and
/// the end of the session log. The home folder, the account and full name, the computer's name, drive names, network
/// and hardware addresses are replaced wherever they appear. Nothing leaves the Mac by itself: Send report opens a
/// GitHub issue page with the text filled in, which the player reads and submits (or closes) in the browser.
enum CrashLog {
    static let repository = "Joshspeakman/brutal-half-life-macos"   // where Send report files the report (GitHub issues)
    static let game = "Brutal Half-Life"
    static let kept = 20, frames = 14, logLines = 30, urlMax = 7600
    static let toggle = "Keep a crash log"
    static let note = "Nothing personal; sent only if you press Send report"
    static let caption = "If the game stops unexpectedly, a short log is saved and shown to you, with a button to send it as a report. "
        + "It holds the game and its version, the error and where it stopped, your macOS version and Mac model. Nothing personal is "
        + "collected: no name, no files, no game media. Nothing is sent unless you press Send report."
    static let signals: [Int32: String] = [4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS", 11: "SIGSEGV", 15: "SIGTERM"]

    static func hostName() -> String {
        var b = [CChar](repeating: 0, count: 256); gethostname(&b, 255); return String(cString: b)
    }
    static func sysctl(_ name: String) -> String {
        var size = 0; sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return "?" }
        var value = [CChar](repeating: 0, count: size); sysctlbyname(name, &value, &size, nil, 0)
        return String(cString: value)
    }
    private static func sub(_ s: inout String, _ pattern: String, _ with: String, caseless: Bool = false) {
        guard let re = try? NSRegularExpression(pattern: pattern, options: caseless ? [.caseInsensitive] : []) else { return }
        s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }
    private static func word(_ w: String) -> String { "(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: w) + "(?![A-Za-z0-9])" }

    /// Everything that could say who or where the player is, replaced (the parameters: the real values by default).
    static func scrub(_ text: String, home: String = NSHomeDirectory(), user: String = NSUserName(), fullName: String = NSFullUserName(),
                      host: String = hostName()) -> String {
        var s = text
        if home.count > 1 { s = s.replacingOccurrences(of: home, with: "~") }
        if user.count > 1 {
            s = s.replacingOccurrences(of: "/Users/" + user, with: "~", options: .caseInsensitive)
            sub(&s, word(user), "user", caseless: true)
        }
        if fullName.count > 2 { sub(&s, word(fullName), "user", caseless: true) }
        if host.count > 1 {
            sub(&s, word(host), "this-mac", caseless: true)
            let bare = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
            if bare.count > 2 { sub(&s, word(bare), "this-mac", caseless: true) }
        }
        sub(&s, #"/Users/[^/\s]+"#, "/Users/someone")
        sub(&s, #"/Volumes/[^/\n]+"#, "/Volumes/drive")
        sub(&s, #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "(e-mail)")
        sub(&s, #"(?<![0-9.])(?!(?:127\.0\.0\.1|0\.0\.0\.0)(?![0-9.]))(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])"#, "(address)")
        sub(&s, #"(?<![0-9A-Fa-f\:])(?:[0-9A-Fa-f]{2}[\-\:]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f\:])"#, "(hardware address)")
        sub(&s, #"(?<![<0-9A-Fa-f])[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"#, "(id)")   // (a binary image's <uuid> names a build: kept)
        return s
    }

    /// The system's own summary of a crash on a signal: the exception and the faulting thread's first frames, from the
    /// diagnostic report macOS wrote for the program `name` after `since`. Nothing else of that file is used.
    static func systemSummary(process name: String, since: Date) -> String? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        let recent = files.filter { $0.pathExtension == "ips" && $0.lastPathComponent.hasPrefix(name + "-") &&
            ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= since.addingTimeInterval(-2) }
        guard let file = recent.max(by: { $0.lastPathComponent < $1.lastPathComponent }),
              let text = try? String(contentsOf: file, encoding: .utf8), let split = text.firstIndex(of: "\n"),
              let body = try? JSONSerialization.jsonObject(with: Data(text[split...].utf8)) as? [String: Any] else { return nil }
        var lines = [String]()
        if let exception = body["exception"] as? [String: Any] {
            lines.append("Exception: " + ["type", "signal", "subtype"].compactMap { exception[$0] as? String }.joined(separator: " "))
        }
        if let termination = body["termination"] as? [String: Any], let indicator = termination["indicator"] as? String { lines.append("Termination: " + indicator) }
        let images = (body["usedImages"] as? [[String: Any]] ?? []).map { $0["name"] as? String ?? "?" }
        let threads = body["threads"] as? [[String: Any]] ?? []
        let faulting = body["faultingThread"] as? Int ?? threads.firstIndex { $0["triggered"] as? Bool == true } ?? 0
        if faulting < threads.count, let fr = threads[faulting]["frames"] as? [[String: Any]] {
            lines.append("Faulting thread \(faulting):")
            for (index, frame) in fr.prefix(frames).enumerated() {
                let image = (frame["imageIndex"] as? Int).flatMap { $0 < images.count ? images[$0] : nil } ?? "?"
                var symbol = frame["symbol"] as? String ?? String(format: "0x%llx", (frame["imageOffset"] as? NSNumber)?.uint64Value ?? 0)
                if symbol.count > 96 { symbol = String(symbol.prefix(96)) + "…" }   // (C++ names can run to thousands)
                lines.append("  \(index)  \(image)  \(symbol) + \((frame["symbolLocation"] as? NSNumber)?.intValue ?? 0)")
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
    /// The same, waiting for it: macOS writes it a few seconds after the program ended (call off the main thread).
    static func waitForSystemSummary(process name: String, since: Date, seconds: Double = 12) -> String? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if let s = systemSummary(process: name, since: since) { return s }; usleep(500_000) }
        return nil
    }


    /// The newest report macOS wrote (.ips) for the program `name` (and process `pid`, when not 0) since `since`.
    static func ipsPath(process name: String, pid: Int32 = 0, since: Date) -> URL? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { f in
            guard f.pathExtension == "ips", f.lastPathComponent.hasPrefix(name + "-"),
                  ((try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= since.addingTimeInterval(-5) else { return false }
            return pid == 0 || (ipsBody(f)?["pid"] as? NSNumber)?.int32Value == pid
        }.max { a, b in ((try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
                        < ((try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    }
    static func ipsBody(_ file: URL) -> [String: Any]? {
        guard let text = try? String(contentsOf: file, encoding: .utf8), let split = text.firstIndex(of: "\n") else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(text[split...].utf8)) as? [String: Any]
    }
    /// The same, waiting for it: macOS writes it a few seconds after the program ended (call off the main thread).
    static func waitForIps(process name: String, pid: Int32 = 0, since: Date, seconds: Double = 20) -> URL? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if let f = ipsPath(process: name, pid: pid, since: since) { return f }; usleep(500_000) }
        return nil
    }
    /// The .ips as Apple shows it: the process, the exception, every thread's backtrace, the crashed thread's registers
    /// and the binary images. Returns (the whole text, its start up to the crashed thread's backtrace). Identifiers of
    /// the machine in the file (the crash reporter key, boot and sleep ids) are left out.
    static func appleText(_ file: URL, version: String) -> (full: String, start: String)? {
        guard let b = ipsBody(file) else { return nil }
        func str(_ v: Any?) -> String { (v as? String) ?? (v as? NSNumber)?.stringValue ?? "" }
        func hex(_ v: Any?) -> String { String(format: "0x%016llx", (v as? NSNumber)?.uint64Value ?? 0) }
        var L = [String]()
        func kv(_ k: String, _ v: String) { if !v.isEmpty { L.append((k + ":").padding(toLength: 23, withPad: " ", startingAt: 0) + v) } }
        let bi = b["bundleInfo"] as? [String: Any] ?? [:], os = b["osVersion"] as? [String: Any] ?? [:]
        kv("Process", "\(str(b["procName"])) [\(str(b["pid"]))]"); kv("Path", str(b["procPath"]))
        kv("Identifier", str(bi["CFBundleIdentifier"]).isEmpty ? str(b["procName"]) : str(bi["CFBundleIdentifier"]))
        kv("Version", version.isEmpty ? str(bi["CFBundleShortVersionString"]) : version)
        kv("Code Type", "\(str(b["cpuType"])) (\((b["translated"] as? Bool) == true ? "Translated" : "Native"))")
        kv("Parent Process", "\(str(b["parentProc"])) [\(str(b["parentPid"]))]"); kv("Date/Time", str(b["captureTime"])); kv("Launch Time", str(b["procLaunch"]))
        kv("OS Version", "\(str(os["train"])) (\(str(os["build"])))"); kv("Hardware Model", str(b["modelCode"])); L.append("")
        let ex = b["exception"] as? [String: Any] ?? [:]
        kv("Exception Type", "\(str(ex["type"])) (\(str(ex["signal"])))"); kv("Exception Codes", str(ex["codes"])); kv("Exception Subtype", str(ex["subtype"]))
        if let te = b["termination"] as? [String: Any] { kv("Termination Reason", "Namespace \(str(te["namespace"])), Code \(str(te["code"])) \(str(te["indicator"]))") }
        if let asi = b["asi"] as? [String: Any] { for (_, v) in asi { for m in (v as? [Any] ?? []) { L.append("Application Specific Information: \(str(m))") } } }
        let images = b["usedImages"] as? [[String: Any]] ?? [], threads = b["threads"] as? [[String: Any]] ?? []
        let fault = (b["faultingThread"] as? Int) ?? threads.firstIndex { $0["triggered"] as? Bool == true } ?? -1
        L.append(""); kv("Triggered by Thread", String(fault)); L.append("")
        var startEnd = L.count
        for (t, th) in threads.enumerated() {
            let extra = !str(th["queue"]).isEmpty ? "  Dispatch queue: " + str(th["queue"]) : !str(th["name"]).isEmpty ? " " + str(th["name"]) : ""
            L.append("Thread \(t)\(t == fault ? " Crashed" : "")::\(extra)")
            for (i, fr) in (th["frames"] as? [[String: Any]] ?? []).enumerated() {
                let ii = fr["imageIndex"] as? Int ?? -1, im = ii >= 0 && ii < images.count ? images[ii] : [:]
                let base = (im["base"] as? NSNumber)?.uint64Value ?? 0, off = (fr["imageOffset"] as? NSNumber)?.uint64Value ?? 0
                var sym = str(fr["symbol"]); if sym.count > 96 { sym = String(sym.prefix(96)) + "…" }   // (C++ names can run to thousands)
                let where_ = sym.isEmpty ? String(format: "0x%llx + %llu", base, off) : "\(sym) + \((fr["symbolLocation"] as? NSNumber)?.int64Value ?? 0)"
                let name = str(im["name"]).isEmpty ? "???" : str(im["name"])
                L.append(String(i).padding(toLength: 4, withPad: " ", startingAt: 0) + name.padding(toLength: max(30, name.count), withPad: " ", startingAt: 0)
                         + "\t" + String(format: "0x%016llx ", base &+ off) + where_)
            }
            L.append(""); if t == fault { startEnd = L.count }
        }
        if fault >= 0, fault < threads.count, let ts = threads[fault]["threadState"] as? [String: Any] {
            L.append("Thread \(fault) crashed with ARM Thread State (64-bit):")
            let x = ts["x"] as? [[String: Any]] ?? []; var row = ""
            for (i, r) in x.enumerated() {
                row += ("x\(i)").leftPad(6) + ": " + hex(r["value"])
                if i % 4 == 3 || i + 1 == x.count { L.append("  " + row); row = "" }
            }
            var r2 = ""; for k in ["fp", "lr", "sp", "pc", "cpsr"] { if let v = ts[k] as? [String: Any] { r2 += k.leftPad(6) + ": " + hex(v["value"]) } }
            if !r2.isEmpty { L.append("  " + r2) }
            var r3 = ""
            if let v = ts["far"] as? [String: Any] { r3 += "   far: " + hex(v["value"]) }
            if let v = ts["esr"] as? [String: Any] { r3 += "  esr: " + hex(v["value"]) + " " + str(v["description"]) }
            if !r3.isEmpty { L.append("  " + r3) }
            L.append("")
        }
        L.append("Binary Images:")
        for im in images {
            let base = (im["base"] as? NSNumber)?.uint64Value ?? 0, size = (im["size"] as? NSNumber)?.uint64Value ?? 0
            let ver = str(im["CFBundleShortVersionString"]).isEmpty ? "*" : str(im["CFBundleShortVersionString"])
            L.append(String(format: "0x%llx", base).leftPad(18) + " - " + String(format: "0x%llx", base &+ (size > 0 ? size - 1 : 0)).leftPad(18)
                     + " \(str(im["name"]).isEmpty ? "???" : str(im["name"])) (\(ver)) <\(str(im["uuid"]))> \(str(im["path"]))")
        }
        return (L.joined(separator: "\n"), L.prefix(startEnd).joined(separator: "\n"))
    }
    /// The report: our head (the program, build, options, how it ended, its own error line), the macOS report in
    /// Apple's layout, the end of the session log. Returns (the whole report, its start for the issue link).
    static func report(build: String, options: String, ended: String, details: [String], apple: (full: String, start: String)?, log: String) -> (full: String, start: String) {
        var head = ["\(game): crash report", "", "Game: \(game)", "Build: \(build)",
                    "macOS: \(sysctl("kern.osproductversion")) (\(sysctl("kern.osversion")))", "Mac: \(sysctl("hw.model")) (\(sysctl("machdep.cpu.brand_string")))",
                    "Options: \(options)", "", "Ended: \(ended)"]
        head += details.filter { !$0.isEmpty }.map { "  " + $0 }
        var full = head, start = head
        if let apple {
            full += ["", "---- The report macOS wrote for this crash ----", "", apple.full]
            start += ["", "---- The report macOS wrote for this crash (its start) ----", "", apple.start]
        }
        let tail = log.split(separator: "\n", omittingEmptySubsequences: true).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(logLines)
        if !tail.isEmpty { full += ["", "Session log (last lines):"] + tail.map(String.init) }
        full += ["", "Nothing personal is in this report: no name, no files, no game media."]
        return (scrub(full.joined(separator: "\n")), scrub(start.joined(separator: "\n")))
    }
    /// The report's text.
    static func compose(build: String, options: String, ended: String, details: [String], system: String?, log: String) -> String {
        var lines = ["\(game): crash report", "", "Game: \(game)", "Build: \(build)",
                     "macOS: \(sysctl("kern.osproductversion")) (\(sysctl("kern.osversion")))", "Mac: \(sysctl("hw.model")) (\(sysctl("machdep.cpu.brand_string")))",
                     "Options: \(options)", "", "Ended: \(ended)"]
        lines += details.filter { !$0.isEmpty }.map { "  " + $0 }
        if let system { lines += ["", system] }
        let tail = log.split(separator: "\n", omittingEmptySubsequences: true).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(logLines)
        if !tail.isEmpty { lines += ["", "Session log (last lines):"] + tail.map(String.init) }
        lines += ["", "Nothing personal is in this report: no name, no files, no game media."]
        return scrub(lines.joined(separator: "\n"))
    }

    /// Saved in <data>/crash-logs, the newest `kept` kept.
    static func save(_ text: String, data: URL, kind: String = "crash") -> URL? {
        let folder = data.appendingPathComponent("crash-logs")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = DateFormatter(); stamp.dateFormat = "yyyy-MM-dd_HH-mm-ss"; stamp.locale = Locale(identifier: "en_US_POSIX")
            let file = folder.appendingPathComponent("\(kind)-\(stamp.string(from: Date())).txt")
            try text.write(to: file, atomically: true, encoding: .utf8)
            let all = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "txt" }.sorted { $0.lastPathComponent.suffix(23) > $1.lastPathComponent.suffix(23) }
            for extra in all.dropFirst(kept) { try? FileManager.default.removeItem(at: extra) }
            return file
        } catch { return nil }
    }

    /// The GitHub page that files the report: a new issue with the title and text filled in, for the player to submit.
    /// Every character but letters, digits and -._~ is escaped ('+' would read as a space), and the whole URL is kept
    /// under the length GitHub accepts by cutting the log.
    static func escape(_ s: String) -> String {
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
    }
    static func issueURL(title: String, text: String) -> URL? {
        let base = "https://github.com/\(repository)/issues/new?labels=crash&title=\(escape(title))&body="
        let tail = "\n```\n\nThe full report is on your clipboard (Send report copied it): paste it here.\n\nWhat were you doing when it stopped? (optional)\n"
        var body = "```\n" + text + tail, keep = text.count
        while base.count + escape(body).count > urlMax && keep > 200 {
            keep = keep * 4 / 5
            body = "```\n" + String(text.prefix(keep)) + "\n… (cut: the whole log is in the game's crash-logs folder)" + tail
        }
        return URL(string: base + escape(body))
    }
    static func title(_ why: String) -> String {
        var w = why; if w.count > 90 { w = String(w.prefix(90)) + "…" }
        return scrub("Crash: \(game): \(w)")
    }

    /// The window a crash brings up: the log as saved, and what to do with it (modal until Close).
    final class Panel: NSObject {
        let text: String, title: String, file: URL?
        var start: String?
        let window: NSWindow
        init(heading: String, text: String, title: String, file: URL?) {
            self.text = text; self.title = title; self.file = file
            let W: CGFloat = 720, H: CGFloat = 620
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            super.init()
            window.isReleasedWhenClosed = false; window.title = "\(game) crash log"; window.appearance = NSAppearance(named: .darkAqua)
            let v = window.contentView!
            func label(_ s: String, _ f: NSFont, _ c: NSColor, _ r: NSRect) { let t = NSTextField(wrappingLabelWithString: s); t.font = f; t.textColor = c; t.frame = r; t.isSelectable = false; v.addSubview(t) }
            label(heading, .boldSystemFont(ofSize: 17), .labelColor, NSRect(x: 24, y: H - 46, width: W - 48, height: 24))
            label("This is the crash log that was saved: the game, the error, and the report macOS wrote for this crash, with every thread. Nothing personal is in it: no name, no files, no game media.",
                  .systemFont(ofSize: 12.5), .secondaryLabelColor, NSRect(x: 24, y: H - 86, width: W - 48, height: 36))
            let sv = NSScrollView(frame: NSRect(x: 24, y: 116, width: W - 48, height: H - 214)); sv.hasVerticalScroller = true; sv.borderType = .bezelBorder
            let tv = NSTextView(frame: NSRect(origin: .zero, size: sv.contentSize)); tv.isEditable = false; tv.isSelectable = true
            tv.font = .monospacedSystemFont(ofSize: 11, weight: .regular); tv.textContainerInset = NSSize(width: 6, height: 6); tv.string = text
            tv.autoresizingMask = [.width]; sv.documentView = tv; v.addSubview(sv)
            label("Send report copies the whole report to your clipboard and opens a GitHub page with its start filled in: paste the rest there, read it, and choose whether to submit it. Nothing is sent before that.",
                  .systemFont(ofSize: 11), .secondaryLabelColor, NSRect(x: 24, y: 64, width: W - 48, height: 32))
            func button(_ t: String, _ a: Selector, _ r: NSRect, key: String = "") { let b = NSButton(title: t, target: self, action: a); b.frame = r; b.bezelStyle = .rounded; b.keyEquivalent = key; v.addSubview(b) }
            button("Copy", #selector(copyText), NSRect(x: 20, y: 16, width: 90, height: 32))
            if file != nil { button("Show the file", #selector(showFile), NSRect(x: 112, y: 16, width: 130, height: 32)) }
            button("Close", #selector(close), NSRect(x: W - 268, y: 16, width: 100, height: 32), key: "\u{1b}")
            button("Send report…", #selector(send), NSRect(x: W - 166, y: 16, width: 146, height: 32), key: "\r")
        }
        @objc func copyText() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
        @objc func showFile() { if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
        @objc func close() { NSApp.stopModal() }
        @objc func send() {
            copyText()                                             // the whole report, to paste on the issue page
            guard let u = CrashLog.issueURL(title: title, text: start ?? text) else { return }
            if let test = ProcessInfo.processInfo.environment["CRASHLOG_TEST_SEND"] { try? u.absoluteString.write(toFile: test, atomically: true, encoding: .utf8) }   // (tests)
            else { NSWorkspace.shared.open(u) }
        }
        func run() {
            let obs = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in NSApp.stopModal() }
            window.center(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
            if let at = ProcessInfo.processInfo.environment["CRASHLOG_TEST_PRESS"].flatMap(Double.init) {   // (tests: Send, then the window closed)
                // (timers in the common modes: they fire in the modal loop, even one started from a main-queue block)
                RunLoop.main.add(Timer(timeInterval: at, repeats: false) { _ in self.send() }, forMode: .common)
                RunLoop.main.add(Timer(timeInterval: at + 1, repeats: false) { _ in NSApp.stopModal() }, forMode: .common)
            }
            NSApp.runModal(for: window)
            NotificationCenter.default.removeObserver(obs); window.orderOut(nil)
        }
    }
    static func present(heading: String, text: String, why: String, file: URL?, start: String? = nil) {
        let p = Panel(heading: heading, text: text, title: title(why), file: file); p.start = start
        withExtendedLifetime(p) { p.run() }
    }
}

extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self }
}
