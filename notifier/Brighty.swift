// Brighty notifier: posts one notification under the Brighty name and icon.
//
// Usage: Brighty TITLE SUBTITLE BODY
// Exit codes: 0 posted, 1 failed, 2 notifications not allowed, 64 bad usage.
// The CLI falls back to osascript on any nonzero exit.
import Foundation
import UserNotifications

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 3 else {
    FileHandle.standardError.write("Usage: Brighty TITLE SUBTITLE BODY\n".data(using: .utf8)!)
    exit(64)
}

final class Delegate: NSObject, UNUserNotificationCenterDelegate {
    // Show the banner even though this process is the sending app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

let delegate = Delegate()
let center = UNUserNotificationCenter.current()
center.delegate = delegate

center.requestAuthorization(options: [.alert]) { granted, error in
    guard granted else {
        FileHandle.standardError.write("Notifications are not allowed: \(error?.localizedDescription ?? "denied")\n".data(using: .utf8)!)
        exit(2)
    }
    let content = UNMutableNotificationContent()
    content.title = arguments[0]
    content.subtitle = arguments[1]
    content.body = arguments[2]
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    center.add(request) { error in
        if let error = error {
            FileHandle.standardError.write("Could not post: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
        // Give the notification server a moment to take the banner before exiting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
    }
}

dispatchMain()
