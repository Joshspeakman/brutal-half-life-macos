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
        // a report macOS writes (.ips): Apple's layout, every section; the image UUIDs kept, the home folder not
        let home = NSHomeDirectory()
        var frames = [[String: Any]](); for k in 0..<30 { frames.append(["imageOffset": 4096 + k, "symbol": k == 2 ? String(repeating: "long_cpp_name", count: 30) : "fn\(k)", "symbolLocation": k, "imageIndex": k % 2]) }
        let body: [String: Any] = ["procName": "Game", "pid": 4242, "procPath": home + "/Games/Game", "cpuType": "ARM-64", "parentProc": "launchd", "parentPid": 1,
            "captureTime": "2026-01-01 00:00:00", "modelCode": "Mac14,6", "osVersion": ["train": "macOS 27.3", "build": "26C5047e"], "crashReporterKey": "SECRET-MACHINE-KEY",
            "exception": ["type": "EXC_BAD_ACCESS", "signal": "SIGSEGV", "codes": "0x1, 0x0"], "termination": ["namespace": "SIGNAL", "code": 11, "indicator": "Segmentation fault: 11"],
            "faultingThread": 1, "threads": [["queue": "com.apple.main-thread", "frames": [frames[0]]],
                ["triggered": true, "frames": frames, "threadState": ["x": [["value": 1], ["value": 2]], "pc": ["value": 19], "esr": ["value": 0x92000006, "description": "(Data Abort)"]]]],
            "usedImages": [["base": 4294967296, "size": 65536, "uuid": "1b4e28ba-2fa1-11d2-883f-0016d3cca427", "name": "Game", "path": home + "/Games/Game"],
                           ["base": 6442450944, "size": 4096, "uuid": "0e6b2b51-0000-0000-0000-000000000000", "name": "libsystem_kernel.dylib", "path": "/usr/lib/system/libsystem_kernel.dylib"]]]
        let ipsDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: ipsDir, withIntermediateDirectories: true)
        let ips = ipsDir.appendingPathComponent("Game-2026.ips")
        try? ("{\"app_name\":\"Game\"}\n" + String(decoding: try! JSONSerialization.data(withJSONObject: body), as: UTF8.self)).write(to: ips, atomically: true, encoding: .utf8)
        if let apple = CrashLog.appleText(ips, version: "abc1234") {
            let r = CrashLog.report(build: "abc1234", options: "window", ended: "crashed", details: [], apple: apple, log: "last log line")
            for sec in ["Process:", "Path:", "Identifier:", "Version:", "Code Type:", "Date/Time:", "OS Version:", "Hardware Model:", "Exception Type:", "Exception Codes:",
                        "Termination Reason:", "Triggered by Thread:", "Thread 1 Crashed::", "Thread 0::  Dispatch queue: com.apple.main-thread",
                        "Thread 1 crashed with ARM Thread State (64-bit):", "Binary Images:", "<1b4e28ba-2fa1-11d2-883f-0016d3cca427>", "last log line"] {
                check(r.full.contains(sec), "no \"\(sec)\" in the report")
            }
            check(!r.full.contains("SECRET-MACHINE-KEY") && !r.full.contains(home) && !r.full.contains("Crashed:::") && !r.full.contains(String(repeating: "long_cpp_name", count: 10)), "left out")
            check(r.start.contains("Thread 1 Crashed::") && !r.start.contains("Binary Images:"), "start")
            let lu = CrashLog.issueURL(title: "Crash: x", text: r.start)?.absoluteString ?? ""
            check(lu.count <= CrashLog.urlMax && lu.contains("clipboard"), "link")
        } else { check(false, "the .ips was not read") }
        try? FileManager.default.removeItem(at: ipsDir)
        if fails > 0 { print("\(fails) failed"); exit(1) }
        print("crash_log_test: all passed")
    }
}
