// settings-blue probe: does SwiftUI's .tint(color) change the ON track of a .switch Toggle on this
// macOS version, and does the deprecated SwitchToggleStyle(tint:)?
//
// One dark window, content 700 x 120 points, seven cells of 100 x 120 points, left to right:
//   a  switch ON, default                    b  switch ON, .tint(brand)
//   c  switch ON, SwitchToggleStyle(tint:)   d  flat patch, sRGB #0071EB (brand)
//   e  flat patch, Color.accentColor         f  flat patch, Color(nsColor: .controlAccentColor)
//   g  switch OFF, default (reference)
// Each cell: a label in the top 30 points, the element centred in the 90 points below.
//
// Phases, handshaken with run.sh through files in PROBE_OUT:
//   1 window key and app active. Prints WINDOW <number>, STATE, writes in-process captures
//     <tag>-active-cgwindow.png (CGWindowListCreateImage, looked up at run time because the
//     macOS 15 SDK marks it obsolete) and <tag>-active-cache.png (cacheDisplay of the content
//     view: the view's own drawing, which may differ from what the window server shows),
//     prints READY active, then waits for <tag>.go-nonkey (or 15 s).
//   2 a second small window takes key, so the probe window is not key. Same captures with
//     "nonkey", READY nonkey, waits for <tag>.go-quit (or 15 s), quits.
// Env: PROBE_OUT (directory, default "."), PROBE_TAG (default "probe").
import AppKit
import SwiftUI

let brand = Color(.sRGB, red: 0, green: Double(0x71) / 255, blue: Double(0xEB) / 255, opacity: 1)
let env = ProcessInfo.processInfo.environment
let outDir = env["PROBE_OUT"] ?? "."
let tag = env["PROBE_TAG"] ?? "probe"

func say(_ line: String) {
    print(line)
    fflush(stdout)
}

struct Cell<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Text(label).font(.system(size: 11)).foregroundStyle(.white)
                .frame(width: 100, height: 30)
            content().frame(width: 100, height: 90)
        }
        .frame(width: 100, height: 120)
    }
}

struct LegacySwitch: View {
    @Binding var isOn: Bool
    // SwitchToggleStyle(tint:) is deprecated (macOS 12); kept on purpose, the warning is expected.
    @available(macOS, deprecated: 12.0)
    var styled: some View {
        Toggle("c", isOn: $isOn).toggleStyle(SwitchToggleStyle(tint: brand)).labelsHidden()
    }
    var body: some View { styled }
}

struct Root: View {
    @State private var a = true
    @State private var b = true
    @State private var c = true
    @State private var g = false

    var body: some View {
        HStack(spacing: 0) {
            Cell(label: "a default") { Toggle("a", isOn: $a).toggleStyle(.switch).labelsHidden() }
            Cell(label: "b .tint") { Toggle("b", isOn: $b).toggleStyle(.switch).labelsHidden().tint(brand) }
            Cell(label: "c SwitchStyle") { LegacySwitch(isOn: $c) }
            Cell(label: "d #0071EB") { brand.frame(width: 60, height: 40) }
            Cell(label: "e accentColor") { Color.accentColor.frame(width: 60, height: 40) }
            Cell(label: "f controlAccent") { Color(nsColor: .controlAccentColor).frame(width: 60, height: 40) }
            Cell(label: "g off") { Toggle("g", isOn: $g).toggleStyle(.switch).labelsHidden() }
        }
        .frame(width: 700, height: 120)
        .background(Color(.sRGB, white: Double(0x1C) / 255, opacity: 1))
    }
}

typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

func windowServerImage(_ windowID: Int) -> CGImage? {
    guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
          let sym = dlsym(handle, "CGWindowListCreateImage") else { return nil }
    let fn = unsafeBitCast(sym, to: CreateImage.self)
    // kCGWindowListOptionIncludingWindow = 8; kCGWindowImageBoundsIgnoreFraming | BestResolution = 1 | 8
    return fn(CGRect.null, 8, UInt32(windowID), 1 | 8)?.takeRetainedValue()
}

func writePNG(_ rep: NSBitmapImageRep, _ name: String) -> String {
    let path = (outDir as NSString).appendingPathComponent(name)
    guard let data = rep.representation(using: .png, properties: [:]) else { return "no-data" }
    do { try data.write(to: URL(fileURLWithPath: path)); return "ok \(rep.pixelsWide)x\(rep.pixelsHigh)" }
    catch { return "write-failed \(error)" }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    var other: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        let w = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 700, height: 120),
                         styleMask: [.titled], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        w.title = "settings-blue"
        w.contentView = NSHostingView(rootView: Root())
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        say("WINDOW \(w.windowNumber)")
        say("ACCENT controlAccentColor=\(hex(NSColor.controlAccentColor)) AppleAccentColor=\(UserDefaults.standard.object(forKey: "AppleAccentColor").map { "\($0)" } ?? "unset")")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { self.phase("active", next: "go-nonkey") { self.makeOtherKey() } }
    }

    func hex(_ c: NSColor) -> String {
        guard let s = c.usingColorSpace(.sRGB) else { return "n/a" }
        return String(format: "#%02X%02X%02X", Int((s.redComponent * 255).rounded()),
                      Int((s.greenComponent * 255).rounded()), Int((s.blueComponent * 255).rounded()))
    }

    func makeOtherKey() {
        let o = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 160, height: 60),
                         styleMask: [.titled], backing: .buffered, defer: false)
        o.title = "other"
        o.makeKeyAndOrderFront(nil)
        other = o
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.phase("nonkey", next: "go-quit") { NSApp.terminate(nil) } }
    }

    func phase(_ name: String, next: String, then: @escaping () -> Void) {
        guard let w = window, let view = w.contentView else { return }
        let responder = w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        say("STATE \(name) active=\(NSApp.isActive) key=\(w.isKeyWindow) firstResponder=\(responder) scale=\(w.backingScaleFactor)")
        if let image = windowServerImage(w.windowNumber) {
            say("CAPTURE \(tag)-\(name)-cgwindow.png method=CGWindowListCreateImage \(writePNG(NSBitmapImageRep(cgImage: image), "\(tag)-\(name)-cgwindow.png"))")
        } else {
            say("CAPTURE \(tag)-\(name)-cgwindow.png method=CGWindowListCreateImage unavailable-or-nil")
        }
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            say("CAPTURE \(tag)-\(name)-cache.png method=cacheDisplay \(writePNG(rep, "\(tag)-\(name)-cache.png"))")
        }
        say("READY \(name)")
        let go = (outDir as NSString).appendingPathComponent("\(tag).\(next)")
        let start = Date()
        func poll() {
            if FileManager.default.fileExists(atPath: go) || Date().timeIntervalSince(start) > 15 {
                if !FileManager.default.fileExists(atPath: go) { say("TIMEOUT waiting for \(tag).\(next)") }
                then()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: poll)
            }
        }
        poll()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = Delegate()
app.delegate = delegate
app.run()
