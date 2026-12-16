// Which way keeps a status item's button lit while a custom panel is open, on this macOS?
// One scratch status item with a small panel, real clicks, and pictures of the item's own place in the menu bar.
// An arm is one way of lighting the button:
//   control    action on mouse up, highlight(true) inside it
//   defer      the same, highlight(true) one run-loop turn later if the panel is still open
//   property   action on mouse up, isHighlighted = true one turn later
//   down       action on mouse DOWN, highlight(true) inside it
//   downdefer  action on mouse down, highlight(true) one turn later
//   swallow    a local monitor takes the left mouse-down, so the button never tracks; highlight(true) at once
//   state      a push-on push-off button whose state is the panel's
// LIT is judged by the picture: how far the item's place is from its idle picture, as a share of how far it is
// while the mouse button is held. isHighlighted is printed beside it and decides nothing.
// Usage: Probe <arm> <folder for pictures>. Exit 0 measured, 3 not on screen, 4 the clicks did not reach the item.
import AppKit

let arm = CommandLine.arguments[1], folder = CommandLine.arguments[2]
let t0 = Date()
func say(_ s: String) { print(String(format: "%7.3f  %@", Date().timeIntervalSince(t0), s)); fflush(stdout) }

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

final class App: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: 30)
    let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var showing = false, shows = 0, hides = 0
    var button: NSStatusBarButton { item.button! }

    func applicationDidFinishLaunching(_ n: Notification) {
        button.image = NSImage(systemSymbolName: "circle.grid.2x2.fill", accessibilityDescription: "probe")
        button.target = self
        button.action = #selector(clicked)
        if arm == "state" { button.setButtonType(.pushOnPushOff) }
        button.sendAction(on: arm.hasPrefix("down") ? [.leftMouseDown, .rightMouseUp] : [.leftMouseUp, .rightMouseUp])
        panel.level = .popUpMenu
        panel.backgroundColor = .darkGray
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
            let on = self.frame.contains(e.locationInWindow)
            say("global monitor onItem=\(on)")
            if !on { self.hide("global monitor") }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
            let on = e.window === self.button.window
            say("local monitor type=\(e.type.rawValue) onItem=\(on)")
            if arm == "swallow", on, e.type == .leftMouseDown, !e.modifierFlags.contains(.control) { self.toggle(); return nil }
            return e
        }
        Thread.detachNewThread { self.script() }
    }
    var frame: NSRect { var f = button.window!.frame; f.size.height += 1; return f }

    @objc func clicked() { say("ACTION type=\(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "nil")"); toggle() }
    func toggle() { if showing { hide("toggle") } else { show() } }
    func show() {
        showing = true; shows += 1
        panel.setFrameOrigin(NSPoint(x: button.window!.frame.minX - 190, y: button.window!.frame.minY - 130))
        panel.makeKeyAndOrderFront(nil)
        switch arm {
        case "defer", "downdefer": DispatchQueue.main.async { if self.showing { self.button.highlight(true) } }
        case "property": DispatchQueue.main.async { if self.showing { self.button.isHighlighted = true } }
        case "state": button.state = .on; DispatchQueue.main.async { self.button.state = self.showing ? .on : .off }
        default: button.highlight(true)
        }
        say("SHOW")
    }
    func hide(_ why: String) {
        guard showing else { return }
        showing = false; hides += 1
        panel.orderOut(nil)
        if arm == "state" { button.state = .off; DispatchQueue.main.async { self.button.state = self.showing ? .on : .off } } else { button.highlight(false) }
        say("HIDE from \(why)")
    }

    // MARK: pictures
    var place = CGRect.zero
    func picture(_ name: String) -> NSBitmapImageRep? {
        let path = "\(folder)/\(arm)-\(name).png"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let r = place.insetBy(dx: -45, dy: 0)
        p.arguments = ["-x", "-R\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", path]
        try? p.run(); p.waitUntilExit()
        return (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { NSBitmapImageRep(data: $0) }
    }
    /// Mean colour distance (0...255) inside the item's own place.
    func distance(_ a: NSBitmapImageRep?, _ b: NSBitmapImageRep?) -> Double {
        guard let a, let b, a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return -1 }
        let scale = Double(a.pixelsWide) / (place.width + 90)
        var sum = 0.0, n = 0.0
        for x in Int(46 * scale)..<Int((44 + place.width) * scale) {
            for y in 0..<a.pixelsHigh {
                guard let p = a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), let q = b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let red = Double(abs(p.redComponent - q.redComponent))
                let green = Double(abs(p.greenComponent - q.greenComponent))
                let blue = Double(abs(p.blueComponent - q.blueComponent))
                sum += (red + green + blue) * 85
                n += 1
            }
        }
        return n == 0 ? -1 : sum / n
    }

    // MARK: the clicks
    func post(_ type: CGEventType, _ p: CGPoint, number: Int64 = 0) {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!
        if number > 0 { e.setIntegerValueField(.mouseEventNumber, value: number); e.setIntegerValueField(.mouseEventClickState, value: 1) }
        e.post(tap: .cghidEventTap)
    }
    func main<T>(_ f: () -> T) -> T { DispatchQueue.main.sync(execute: f) }

    func script() {
        sleep(3)
        let f = main { self.button.window!.frame }, top = main { NSScreen.screens[0].frame.maxY }
        place = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
        say("item \(f) place \(place) visible=\(main { self.item.isVisible }) occluded=\(main { !self.button.window!.occlusionState.contains(.visible) })")
        guard place.minX > 50, place.minY < 5, place.height > 15 else { say("not on screen"); exit(3) }
        let at = CGPoint(x: place.midX, y: place.midY), away = CGPoint(x: place.midX - 300, y: 400)
        post(.mouseMoved, away); usleep(600_000)
        let idle = picture("0-idle"), idle2 = picture("0-idle-again")
        let noise = distance(idle, idle2)
        var verdicts: [String] = []
        for round in 1...3 {
            let before = main { self.shows }
            post(.mouseMoved, at); usleep(200_000)
            let n = Int64.random(in: 1000...30000)
            post(.leftMouseDown, at, number: n); usleep(700_000)
            let held = picture("\(round)-held")
            post(.leftMouseUp, at, number: n); usleep(700_000)
            let on = picture("\(round)-open"), hl = main { self.button.isHighlighted }
            guard main({ self.shows }) == before + 1, main({ self.showing }) else { say("the click did not open the panel: shows=\(main { self.shows }) showing=\(main { self.showing })"); exit(4) }
            post(.mouseMoved, away); usleep(1_200_000)
            let off = picture("\(round)-open-pointer-away"), hl2 = main { self.button.isHighlighted }
            let h = distance(idle, held), o = distance(idle, on), a = distance(idle, off)
            let closesBy = round < 3 ? "second click" : "click elsewhere"
            let target = round < 3 ? at : away
            post(.mouseMoved, target); usleep(200_000)
            let m = Int64.random(in: 1000...30000)
            post(.leftMouseDown, target, number: m); usleep(90_000); post(.leftMouseUp, target, number: m); usleep(700_000)
            let closed = main { !self.showing && self.shows == before + 1 }
            post(.mouseMoved, away); usleep(400_000)
            let after = distance(idle, picture("\(round)-closed"))
            let decidable = h > noise * 3 + 1
            let lit = decidable && o > h * 0.5 && a > h * 0.5
            let v = !decidable ? "UNDECIDABLE" : lit ? "LIT" : "NOT-LIT"
            verdicts.append("\(v)\(closed ? "" : "+NOT-CLOSED")\(after > h * 0.5 && decidable ? "+STAYS-LIT" : "")")
            say(String(format: "ROUND %d noise %.2f held %.2f open %.2f away %.2f closed %.2f isHighlighted %@ %@ | %@ closes it: %@", round, noise, h, o, a, after, "\(hl)", "\(hl2)", closesBy, "\(closed)"))
        }
        say("VERDICT \(arm): \(verdicts.joined(separator: ", "))")
        exit(0)
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let d = App()
app.delegate = d
app.run()
