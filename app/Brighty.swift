// Brighty app: menu bar item and notification sender.
//
// Brighty                        Menu bar item. Left click toggles brightness
//                                (brightness.py toggle); right click turns the
//                                external display off or on (brighty.py toggle);
//                                Option-click shows a menu with Quit.
// Brighty TITLE SUBTITLE BODY    Post one notification under the Brighty name
//                                and icon, then exit. Exit codes: 0 posted,
//                                1 failed, 2 not allowed, 64 bad usage.
// Brighty --render-icon PATH LEVEL EXTERNAL
//                                Write the menu bar icon as a PNG (for review).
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

/// Square template icon: one monitor, or a stack of two while the external
/// display is on, with the brightness percentage cut out of the front screen.
func menuBarIcon(level: Int?, externalOn: Bool) -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        NSColor.black.setFill()
        let front: NSRect
        let stand: (neck: NSRect, foot: NSRect)
        if externalOn {
            front = NSRect(x: 4.0, y: 4.0, width: 14.0, height: 9.8)
            let back = NSBezierPath(roundedRect: NSRect(x: 0.0, y: 0.5, width: 13.0, height: 9.3), xRadius: 2.2, yRadius: 2.2)
            NSColor.black.withAlphaComponent(0.5).setFill()
            back.fill()
            // Clear a thin gap around the front monitor so the two read as separate screens.
            context.setBlendMode(.clear)
            NSBezierPath(roundedRect: front.insetBy(dx: -1.0, dy: -1.0), xRadius: 3.0, yRadius: 3.0).fill()
            context.setBlendMode(.normal)
            NSColor.black.setFill()
            stand = (NSRect(x: front.midX - 0.8, y: front.maxY, width: 1.6, height: 2.0),
                     NSRect(x: front.midX - 3.6, y: front.maxY + 1.9, width: 7.2, height: 1.5))
        } else {
            front = NSRect(x: 0.5, y: 1.5, width: 17.0, height: 11.8)
            stand = (NSRect(x: front.midX - 0.8, y: front.maxY, width: 1.6, height: 2.0),
                     NSRect(x: front.midX - 4.2, y: front.maxY + 1.9, width: 8.4, height: 1.5))
        }
        NSBezierPath(roundedRect: front, xRadius: 2.4, yRadius: 2.4).fill()
        NSBezierPath(rect: stand.neck).fill()
        NSBezierPath(roundedRect: stand.foot, xRadius: 0.75, yRadius: 0.75).fill()

        // Percentage knocked out of the screen, shrunk until it fits.
        let text = level.map { String($0) } ?? "–"
        let available = front.width - 2.0
        var fontSize: CGFloat = externalOn ? 8.5 : 10.0
        var attributes: [NSAttributedString.Key: Any] = [:]
        var textSize = NSSize.zero
        repeat {
            let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy, width: .condensed)
            attributes = [.font: font, .foregroundColor: NSColor.black]
            textSize = (text as NSString).size(withAttributes: attributes)
            fontSize -= 0.25
        } while textSize.width > available && fontSize > 5
        context.setBlendMode(.destinationOut)
        let origin = NSPoint(x: front.midX - textSize.width / 2, y: front.midY - textSize.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
        context.setBlendMode(.normal)
        return true
    }
    image.isTemplate = true
    return image
}

func renderIcon(path: String, level: Int?, externalOn: Bool) -> Never {
    let icon = menuBarIcon(level: level, externalOn: externalOn)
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

struct DisplayState: Equatable {
    var externalOn: Bool
    var level: Int?
    var mainName: String
}

func activeDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
    return Array(displays.prefix(Int(count)))
}

/// Brightness of the main display, which is what the toggle decides from.
/// A MacBook main display is read directly; an external one through
/// `brightness.py level` (DDC under the shared lock), off the main thread.
func readState() -> DisplayState {
    let externalOn = activeDisplays().contains { CGDisplayIsBuiltin($0) == 0 }
    let main = CGMainDisplayID()
    if CGDisplayIsBuiltin(main) != 0 {
        var value: Float = 0
        let level = (getBrightness?(main, &value) == 0 && value.isFinite) ? Int((value * 100).rounded()) : nil
        return DisplayState(externalOn: externalOn, level: level, mainName: "MacBook")
    }
    let output = run(["brightness.py", "level"]).output
    let json = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [String: Any]
    let level = (json?["level"] as? Double).map { Int(($0 * 100).rounded()) }
    return DisplayState(externalOn: externalOn, level: level, mainName: json?["main"] as? String ?? "external display")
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
    var state: DisplayState?
    var busy = false
    var timer: Timer?

    override init() {
        super.init()
        guard let button = item.button else { return }
        button.image = menuBarIcon(level: nil, externalOn: false)
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.refresh() }
        CGDisplayRegisterReconfigurationCallback({ _, _, context in
            let controller = Unmanaged<MenuBarController>.fromOpaque(context!).takeUnretainedValue()
            DispatchQueue.main.async { controller.refresh() }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func refresh() {
        queue.async {
            let state = readState()
            DispatchQueue.main.async { self.show(state) }
        }
    }

    func show(_ newState: DisplayState) {
        guard newState != state, let button = item.button else { return }
        state = newState
        button.image = menuBarIcon(level: newState.level, externalOn: newState.externalOn)
        let level = newState.level.map { "\($0)%" } ?? "unknown"
        button.toolTip = "\(newState.mainName) brightness \(level). "
            + "Left click: toggle 50% / 100%. Right click: turn the external display \(newState.externalOn ? "off" : "on")."
    }

    @objc func clicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.modifierFlags.contains(.option) { return showMenu() }
        guard !busy else { return }
        let script = event.type == .rightMouseUp ? "brighty.py" : "brightness.py"
        busy = true
        queue.async {
            run([script, "toggle"])  // the CLI notifies and logs the outcome itself
            let state = readState()
            DispatchQueue.main.async {
                self.busy = false
                self.show(state)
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

if arguments.first == "--render-icon", arguments.count == 4 {
    renderIcon(path: arguments[1], level: Int(arguments[2]), externalOn: arguments[3] == "1")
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
