// Does the status item's button go dark for a moment between the mouse button's release and the deferred highlight?
// Samples the item's place on screen as fast as CGWindowListCreateImage answers, across real clicks, and records the
// same clicks with screencapture -v. Arms: defer, swallow (Probe.swift says what they are), control (goes dark), and
// blink: defer, then a planted dark moment of one 60 Hz frame 250 ms after the panel opened, which the samples must show.
// Then, with defer: a menu opened inside the panel, the panel opened by code, and from the secondary click's menu.
// both: swallow and defer together. Usage: Flicker <arm> <folder>, or Flicker axpress <pid>
import AppKit
import AVFoundation

let arm = CommandLine.arguments[1], folder = CommandLine.arguments[2]
let t0 = ProcessInfo.processInfo.systemUptime
func now() -> Double { ProcessInfo.processInfo.systemUptime - t0 }
func say(_ s: String) { print(String(format: "%7.3f  %@", now(), s)); fflush(stdout) }
typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let grab = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Grab.self)
final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

final class App: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: 30)
    let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let gear = NSPopUpButton()
    var showing = false, shows = 0
    var button: NSStatusBarButton { item.button! }

    func applicationDidFinishLaunching(_ n: Notification) {
        button.image = NSImage(systemSymbolName: "circle.grid.2x2.fill", accessibilityDescription: "probe")
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        panel.level = .popUpMenu
        gear.addItems(withTitles: ["one", "two"])
        gear.frame = NSRect(x: 60, y: 45, width: 100, height: 30)
        panel.contentView!.addSubview(gear)
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { e in
            if arm == "swallow" || arm == "both", e.window === self.button.window, e.modifierFlags.isDisjoint(with: [.control, .command]) { self.toggle(); return nil }
            return e
        }
        Thread.detachNewThread { self.script() }
    }
    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            say("SECONDARY MENU")
            let open = NSMenuItem(title: "Open", action: #selector(toggle), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
        } else { toggle() }
    }
    @objc func toggle() { if showing { hide() } else { show() } }
    func show() {
        showing = true; shows += 1
        panel.setFrameOrigin(NSPoint(x: button.window!.frame.minX - 190, y: button.window!.frame.minY - 130))
        panel.makeKeyAndOrderFront(nil)
        button.highlight(true)
        if arm == "defer" || arm == "blink" || arm == "both" { DispatchQueue.main.async { if self.showing { self.button.highlight(true) } } }
        if arm == "blink" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.button.highlight(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.267) { self.button.highlight(true) }
        }
        say("SHOW")
    }
    func hide() { showing = false; panel.orderOut(nil); button.highlight(false); say("HIDE") }

    // MARK: samples
    var place = CGRect.zero
    func pixels(_ image: CGImage) -> [UInt8] {
        let w = Int(place.width), h = Int(place.height)
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return data
    }
    func sample() -> [UInt8]? { grab(place, 1, 0, 0).map { pixels($0.takeRetainedValue()) } }
    func distance(_ a: [UInt8]?, _ b: [UInt8]?) -> Double {
        guard let a, let b, a.count == b.count else { return -1 }
        var sum = 0
        for i in a.indices where i % 4 != 3 { sum += abs(Int(a[i]) - Int(b[i])) }
        return Double(sum) / Double(a.count) * 4 / 3
    }
    /// "LIT 0-412, DARK 412-429, LIT 429-800": the spans between samples, in ms after `from`.
    func spans(_ s: [(Double, Double)], from: Double, half: Double) -> String {
        var out: [String] = [], start = s.first?.0 ?? 0, lit = (s.first?.1 ?? 0) > half
        for (t, d) in s where (d > half) != lit {
            out.append(String(format: "%@ %.0f..%.0f", lit ? "LIT" : "DARK", (start - from) * 1000, (t - from) * 1000))
            start = t; lit = d > half
        }
        out.append(String(format: "%@ %.0f..%.0f", lit ? "LIT" : "DARK", (start - from) * 1000, ((s.last?.0 ?? 0) - from) * 1000))
        return out.joined(separator: ", ")
    }

    // MARK: input
    func post(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, number: Int64 = 0) {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)!
        e.flags = []  // without it a click inherits the modifier of the last posted one, even another process's
        if number > 0 { e.setIntegerValueField(.mouseEventNumber, value: number); e.setIntegerValueField(.mouseEventClickState, value: 1) }
        e.post(tap: .cghidEventTap)
    }
    func click(_ p: CGPoint, right: Bool = false) {
        let n = Int64.random(in: 1000...30000)
        post(right ? .rightMouseDown : .leftMouseDown, p, right ? .right : .left, number: n); usleep(90_000)
        post(right ? .rightMouseUp : .leftMouseUp, p, right ? .right : .left, number: n)
    }
    func key(_ code: CGKeyCode) { for d in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: d)!.post(tap: .cghidEventTap); usleep(60_000) } }
    func releaseModifiers() { for code in [CGKeyCode(59), 55] { let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)!; e.type = .flagsChanged; e.flags = []; e.post(tap: .cghidEventTap); usleep(60_000) } }
    func main<T>(_ f: () -> T) -> T { DispatchQueue.main.sync(execute: f) }

    func script() {
        sleep(3)
        let f = main { self.button.window!.frame }, top = main { NSScreen.screens[0].frame.maxY }
        place = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
        let at = CGPoint(x: place.midX, y: place.midY), away = CGPoint(x: place.midX - 300, y: 400)
        post(.mouseMoved, away); usleep(600_000)
        let idle = sample()
        say("place \(place) sample \(idle != nil) noise \(distance(idle, sample()))")
        post(.mouseMoved, at); usleep(200_000)
        post(.leftMouseDown, at, number: 77); usleep(400_000)
        let held = distance(idle, sample())
        post(.leftMouseUp, at, number: 77); usleep(500_000)
        if main({ self.showing }) { main { self.hide() } }
        usleep(400_000)
        guard held > 3 else { say("VERDICT \(arm): UNDECIDABLE, held \(held)"); exit(0) }
        say("held \(held), dark again \(distance(idle, sample()))")

        let movie = URL(fileURLWithPath: "\(folder)/flicker-\(arm).mov")
        let rec = Process()
        rec.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        rec.arguments = ["-v", "-x", "-V", "9", "-R\(Int(place.minX)),\(Int(place.minY)),\(Int(place.width)),\(Int(place.height))", movie.path]
        try? rec.run(); sleep(2)

        var dark = 0
        for round in 1...5 {
            let n = Int64(1000 + round * 11)
            post(.leftMouseDown, at, number: n); usleep(250_000)
            var s: [(Double, Double)] = []
            let began = now(), up = began + 0.1
            var released = false
            while now() < began + 0.75 {
                if !released, now() >= up { post(.leftMouseUp, at, number: n); released = true }
                let t = now(); let d = distance(idle, sample()); s.append((t, d))
            }
            let gaps = zip(s.dropFirst(), s).map { $0.0 - $1.0 }
            let text = spans(s, from: up, half: held / 2)
            if text.contains("DARK") { dark += 1 }
            say(String(format: "ROUND %d samples %d longest gap %.1f ms | after release: %@", round, s.count, (gaps.max() ?? 0) * 1000, text))
            if main({ self.showing }) { click(at); usleep(400_000) }
            if main({ self.showing }) { say("the second click did not close it"); main { self.hide() } }
            usleep(200_000)
        }
        say("VERDICT \(arm) samples: dark moment in \(dark) of 5")
        rec.waitUntilExit()
        frames(movie, half: held / 2, idle: idle)

        if arm == "defer" || arm == "swallow" || arm == "both" {
            func lit(_ name: String) { say(String(format: "CASE %@: %@ (%.1f of %.1f) showing=%@", name, distance(idle, sample()) > held / 2 ? "LIT" : "DARK", distance(idle, sample()), held, "\(main { self.showing })")) }
            click(at); usleep(600_000); lit("panel open")
            let g = main { () -> CGPoint in let r = self.panel.convertToScreen(self.gear.frame); return CGPoint(x: r.midX, y: top - r.midY) }
            click(g); usleep(700_000); lit("menu open inside the panel")
            main { self.gear.menu!.cancelTrackingWithoutAnimation() }; usleep(600_000); lit("that menu closed")
            click(at); usleep(600_000); lit("closed by a second click")
            main { self.show() }; usleep(600_000); lit("opened by code")
            main { self.hide() }; usleep(400_000)
            let press = Process()
            press.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            press.arguments = ["axpress", "\(getpid())"]
            try? press.run(); press.waitUntilExit(); usleep(600_000); lit("opened by an accessibility press, result \(press.terminationStatus)")
            if main({ self.showing }) { main { self.hide() }; usleep(400_000) }
            click(at, right: true); usleep(700_000); lit("secondary menu up")
            key(125); key(36); usleep(800_000); lit("opened from the secondary menu")
            if main({ self.showing }) { click(at); usleep(500_000) }
            lit("closed again")
            var shown = main { self.shows }
            post(.leftMouseDown, at, number: 901); usleep(90_000); post(.leftMouseDragged, away); usleep(90_000); post(.leftMouseUp, away, number: 901); usleep(500_000)
            lit("pressed, released elsewhere (shows +\(main { self.shows } - shown))")
            if main({ self.showing }) { click(at); usleep(500_000) }
            shown = main { self.shows }
            for flags in [CGEventFlags.maskCommand, .maskControl] {
                for (type, number) in [(CGEventType.leftMouseDown, Int64(950)), (.leftMouseUp, 950)] {
                    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!
                    e.flags = flags; e.setIntegerValueField(.mouseEventNumber, value: number); e.post(tap: .cghidEventTap); usleep(90_000)
                }
                usleep(700_000)
                lit(flags == .maskCommand ? "command-click (shows +\(main { self.shows } - shown))" : "control-click, its menu up")
                if main({ self.showing }) { main { self.hide() }; usleep(300_000) }
            }
            key(53); releaseModifiers(); usleep(500_000)
            // The button has tracked a left press now: does the mouse-up of a swallowed one reach its action?
            for turn in 1...3 {
                if main({ self.showing }) { main { self.hide() }; usleep(300_000) }
                shown = main { self.shows }
                click(at); usleep(600_000); lit("plain click \(turn) after the control-click (shows +\(main { self.shows } - shown))")
                click(at); usleep(600_000); lit("and the next click (shows +\(main { self.shows } - shown))")
            }
        }
        exit(0)
    }

    /// The recording's frames, each judged like a sample.
    func frames(_ url: URL, half: Double, idle: [UInt8]?) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { say("MOVIE none"); return }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(out); reader.startReading()
        var first: [UInt8]?, s: [(Double, Double)] = []
        let context = CIContext()
        while let b = out.copyNextSampleBuffer(), let image = CMSampleBufferGetImageBuffer(b) {
            let ci = CIImage(cvPixelBuffer: image)
            guard let cg = context.createCGImage(ci, from: ci.extent) else { continue }
            let p = pixels(cg)
            if first == nil { first = p }
            s.append((CMSampleBufferGetPresentationTimeStamp(b).seconds, distance(first, p)))
        }
        say("MOVIE frames \(s.count) | \(spans(s, from: 0, half: half))")
    }
}
if arm == "axpress" {
    func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    guard let bar = attr(AXUIElementCreateApplication(pid_t(folder)!), "AXExtrasMenuBar"),
          let item = (attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first else { exit(9) }
    exit(AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? 0 : 8)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let d = App()
app.delegate = d
app.run()
