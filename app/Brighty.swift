// Brighty app: menu bar item and notification sender.
//
// Brighty                        Menu bar item. Left click toggles brightness
//                                (brightness.py toggle); right click turns the
//                                external display off or on (brighty.py toggle);
//                                Option-click shows a menu with Quit.
// Brighty TITLE SUBTITLE BODY    Post one notification under the Brighty name
//                                and icon, then exit. Exit codes: 0 posted,
//                                1 failed, 2 not allowed, 64 bad usage.
// Brighty --render-icon PATH LEVELS
//                                Write the menu bar icon as a PNG (for review);
//                                LEVELS is "54" or "50,100" ("-" for unknown).
//
// The app only reads display state itself; every change goes through the
// Python CLI, which keeps its locks, verification, notifications, and log.
import AppKit
import UserNotifications

let arguments = Array(CommandLine.arguments.dropFirst())
let python = "/opt/homebrew/bin/python3"
let searchPath = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
// The app is built into <checkout>/app/build/Brighty.app.
let checkout = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

// MARK: - Notifications

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

func postNotification(title: String, subtitle: String, body: String) -> Never {
    let delegate = NotificationDelegate()
    let center = UNUserNotificationCenter.current()
    center.delegate = delegate
    center.requestAuthorization(options: [.alert]) { granted, error in
        guard granted else { fail("Notifications are not allowed: \(error?.localizedDescription ?? "denied")", 2) }
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
            if let error = error { fail("Could not post: \(error.localizedDescription)", 1) }
            // Give the notification server a moment to take the banner before exiting.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
        }
    }
    withExtendedLifetime(delegate) { dispatchMain() }
}

// MARK: - Icon

/// Square template icon: one large monitor with the brightness (0–100)
/// knocked out of its screen. With two active displays the screen is split
/// by a thin gap into left and right halves, ordered like the displays, each
/// with its own brightness written vertically.
func menuBarIcon(levels: [Int?]) -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        NSColor.black.setFill()
        let screen = NSRect(x: 0.5, y: 0.5, width: 17.0, height: 14.0)
        // A short foot joined directly to the screen, without a neck.
        NSBezierPath(roundedRect: NSRect(x: 4.5, y: 12.0, width: 9.0, height: 5.5), xRadius: 1.0, yRadius: 1.0).fill()
        NSBezierPath(roundedRect: screen, xRadius: 2.6, yRadius: 2.6).fill()

        let label = { (level: Int?) in level.map { String($0) } ?? "–" }
        if levels.count < 2 {
            knockOut(label(levels.first ?? nil), in: screen.insetBy(dx: 1.2, dy: 1.6), vertical: false, context: context)
        } else {
            let gap: CGFloat = 1.0
            context.setBlendMode(.clear)
            context.fill(CGRect(x: screen.midX - gap / 2, y: screen.minY, width: gap, height: screen.height))
            context.setBlendMode(.normal)
            let half = (screen.width - gap) / 2
            for (index, level) in levels.prefix(2).enumerated() {
                let x = screen.minX + CGFloat(index) * (half + gap)
                let area = NSRect(x: x, y: screen.minY, width: half, height: screen.height)
                knockOut(label(level), in: area.insetBy(dx: 1.4, dy: 1.3), vertical: true, context: context)
            }
        }
        return true
    }
    image.isTemplate = true
    return image
}

/// Cut text out of the filled shape, centered in `area` and shrunk until its
/// glyphs fit. Vertical text reads from bottom to top.
func knockOut(_ text: String, in area: NSRect, vertical: Bool, context: CGContext) {
    let length = vertical ? area.height : area.width
    let thickness = vertical ? area.width : area.height
    context.textMatrix = .identity
    context.textPosition = .zero
    var fontSize: CGFloat = 13
    var line: CTLine
    var bounds: CGRect
    repeat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy, width: .condensed)
        line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        bounds = CTLineGetImageBounds(line, context)
        fontSize -= 0.25
    } while (bounds.width > length || bounds.height > thickness) && fontSize > 4
    context.saveGState()
    context.setBlendMode(.destinationOut)
    context.translateBy(x: area.midX, y: area.midY)
    context.scaleBy(x: 1, y: -1)  // the image is flipped; Core Text draws upright
    if vertical { context.rotate(by: .pi / 2) }
    context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
    CTLineDraw(line, context)
    context.restoreGState()
}

func renderIcon(path: String, levels: [Int?]) -> Never {
    let icon = menuBarIcon(levels: levels)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 72, pixelsHigh: 72, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = icon.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    icon.draw(in: NSRect(origin: .zero, size: icon.size))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]),
          (try? data.write(to: URL(fileURLWithPath: path))) != nil else { fail("Could not write \(path)", 1) }
    exit(0)
}

// MARK: - Display state (read-only)

typealias BrightnessGetter = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32

let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
let getBrightness: BrightnessGetter? = displayServices
    .flatMap { dlsym($0, "DisplayServicesGetBrightness") }
    .map { unsafeBitCast($0, to: BrightnessGetter.self) }

struct Screen: Equatable {
    var name: String
    var level: Int?
}

/// Active displays from left to right, as arranged in System Settings.
func activeDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
    return displays.prefix(Int(count)).sorted { CGDisplayBounds($0).minX < CGDisplayBounds($1).minX }
}

func builtinLevel(_ display: CGDirectDisplayID) -> Int? {
    var value: Float = 0
    return (getBrightness?(display, &value) == 0 && value.isFinite) ? Int((value * 100).rounded()) : nil
}

/// External brightness through `brightness.py status`, which validates the
/// saved display and reads DDC under the shared nonblocking lock.
func externalLevel() -> Int? {
    let result = run(["brightness.py", "status"])
    guard result.status == 0,
          let json = (try? JSONSerialization.jsonObject(with: Data(result.output.utf8))) as? [String: Any],
          let levels = json["brightness"] as? [String: Double], let level = levels["LG"] else { return nil }
    return Int((level * 100).rounded())
}

/// Reads every active display. The MacBook is a cheap local read on every
/// refresh. DDC is slow and shares a lock with the hotkeys, so the external
/// display is read only when something may have changed it: a display change,
/// a new MacBook level, a new CLI log entry (hotkeys, Shortcuts, clicks), an
/// explicit request, or once a minute for its own buttons.
final class StateReader {
    var external: (display: CGDirectDisplayID, level: Int?, read: Date)?
    var lastBuiltin: Int?
    var lastLogChange: Date?
    let logURL: URL

    init(checkout: URL) { logURL = checkout.appendingPathComponent(".brighty.log") }

    func read(force: Bool = false) -> [Screen] {
        let logChange = (try? logURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let displays = activeDisplays()
        let builtin = displays.first { CGDisplayIsBuiltin($0) != 0 }.flatMap(builtinLevel)
        var stale = force || logChange != lastLogChange || builtin != lastBuiltin
        lastLogChange = logChange
        lastBuiltin = builtin
        return displays.map { display in
            guard CGDisplayIsBuiltin(display) == 0 else { return Screen(name: "MacBook", level: builtin) }
            if let cached = external, cached.display == display {
                let age = Date().timeIntervalSince(cached.read)
                // Retry a failed read sooner, but not on every 2-second tick.
                stale = stale || age > 60 || (cached.level == nil && age > 10)
                if !stale { return Screen(name: "LG", level: cached.level) }
            }
            let level = externalLevel() ?? (external?.display == display ? external?.level : nil)
            external = (display, level, Date())
            stale = false
            return Screen(name: "LG", level: level)
        }
    }
}

@discardableResult
func run(_ scriptArguments: [String]) -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: python)
    process.arguments = [checkout.appendingPathComponent(scriptArguments[0]).path] + scriptArguments.dropFirst()
    process.currentDirectoryURL = checkout
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = searchPath
    process.environment = environment
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

// MARK: - Menu bar item

final class MenuBarController: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let queue = DispatchQueue(label: "brighty.state")
    let reader = StateReader(checkout: checkout)
    var screens: [Screen]?
    var busy = false
    var timer: Timer?

    override init() {
        super.init()
        guard let button = item.button else { return }
        button.image = menuBarIcon(levels: [nil])
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refresh(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.refresh() }
        CGDisplayRegisterReconfigurationCallback({ _, _, context in
            let controller = Unmanaged<MenuBarController>.fromOpaque(context!).takeUnretainedValue()
            DispatchQueue.main.async { controller.refresh(force: true) }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func refresh(force: Bool = false) {
        queue.async {
            let screens = self.reader.read(force: force)
            DispatchQueue.main.async { self.show(screens) }
        }
    }

    func show(_ newScreens: [Screen]) {
        guard newScreens != screens, let button = item.button else { return }
        screens = newScreens
        button.image = menuBarIcon(levels: newScreens.map(\.level))
        let levels = newScreens.map { "\($0.name) \($0.level.map { "\($0)%" } ?? "unknown")" }
        let external = newScreens.count > 1
        button.toolTip = "Brightness: \(levels.joined(separator: ", ")). "
            + "Left click: toggle 50% / 100%. Right click: turn the external display \(external ? "off" : "on")."
    }

    @objc func clicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.modifierFlags.contains(.option) { return showMenu() }
        guard !busy else { return }
        let script = event.type == .rightMouseUp ? "brighty.py" : "brightness.py"
        busy = true
        queue.async {
            run([script, "toggle"])  // the CLI notifies and logs the outcome itself
            let screens = self.reader.read(force: true)
            DispatchQueue.main.async {
                self.busy = false
                self.show(screens)
            }
        }
    }

    func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Brighty", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil  // keep plain clicks as actions
    }
}

// MARK: - Entry point

if arguments.first == "--render-icon", arguments.count == 3 {
    renderIcon(path: arguments[1], levels: arguments[2].split(separator: ",").map { Int($0) })
}
if arguments.count == 3 {
    postNotification(title: arguments[0], subtitle: arguments[1], body: arguments[2])
}
guard arguments.isEmpty else { fail("Usage: Brighty | Brighty TITLE SUBTITLE BODY", 64) }

// One menu bar item per user: a second launch exits quietly.
let lockPath = NSTemporaryDirectory() + "brighty-menubar.lock"
let lock = open(lockPath, O_CREAT | O_RDWR, 0o600)
guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = MenuBarController()
app.run()
