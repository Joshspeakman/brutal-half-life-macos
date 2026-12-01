// The crash log's text: nothing personal survives, the issue link fits and escapes '+', the folder keeps 20.
//   swiftc -parse-as-library launcher/CrashLog.swift tests/crash_log_test.swift -o <dir>/crash_log_test && <dir>/crash_log_test <dir>
import Foundation

@main struct CrashLogTest {
    static func main() {
        var fails = 0
        func check(_ c: Bool, _ what: String) { if !c { print("FAIL: \(what)"); fails += 1 } }
        // invented values stand in for the player's: home, account, full name, computer name
        let t = CrashLog.scrub("open /Users/mpatel/Games/a.dat by mpatel (Mira Patel) on Miras-MacBook-Pro.local; join 192.168.1.20 and 127.0.0.1; "
                               + "/Volumes/Mira's Disk/x; mira@example.com; a4:83:e7:12:34:56; 1B4E28BA-2FA1-11D2-883F-0016D3CCA427; metal mpatelx",
                               home: "/Users/mpatel", user: "mpatel", fullName: "Mira Patel", host: "Miras-MacBook-Pro.local")
        for bad in ["/Users/mpatel", "by mpatel", "Mira Patel", "Miras-MacBook", "192.168.1.20", "Mira's Disk", "mira@example.com", "a4:83:e7", "1B4E28BA"] {
            check(!t.contains(bad), "\"\(bad)\" survived: \(t)")
        }
        check(t.contains("~/Games/a.dat") && t.contains("127.0.0.1") && t.contains("mpatelx"), "kept what is not personal: \(t)")
        // the real home and account never reach a report
        let text = CrashLog.compose(build: "abc", options: "Window", ended: "exit status 1", details: ["Crash: x"], system: nil,
                                    log: "loading \(NSHomeDirectory())/Library/x\nlast line")
        check(!text.contains(NSHomeDirectory()) && text.contains("last line") && text.contains("Mac: "), "compose")
        var big = ""; for _ in 0..<400 { big += "  frame + 0x10 & more text here\n" }
        let u = CrashLog.issueURL(title: "Crash: a + b", text: big)?.absoluteString ?? ""
        check(u.count <= CrashLog.urlMax && u.contains("title=Crash%3A%20a%20%2B%20b") && u.contains("%2B%200x10%20%26") && u.contains("cut%3A"), "issue URL: \(u.prefix(200))")
        let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        let logs = dir.appendingPathComponent("crash-logs"); try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        for k in 0..<25 { try? "old".write(to: logs.appendingPathComponent(String(format: "crash-2020-01-01_00-00-%02d.txt", k)), atomically: true, encoding: .utf8) }
        let saved = CrashLog.save(text, data: dir)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: logs.path)) ?? []
        check(saved != nil && left.count == CrashLog.kept && !left.contains("crash-2020-01-01_00-00-05.txt"), "kept \(left.count)")
        try? FileManager.default.removeItem(at: dir)
        if fails > 0 { print("\(fails) failed"); exit(1) }
        print("crash_log_test: all passed")
    }
}
