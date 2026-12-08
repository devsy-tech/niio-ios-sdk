import FirebaseCore
import FirebaseMessaging
import NiioChat
import UIKit
import UserNotifications

/// Push notifications, wired the way the SDK's README says. A build without
/// Demo/NiioDemo/GoogleService-Info.plist has no Firebase project, and push
/// is simply off.
final class DemoPush: NSObject, UIApplicationDelegate, MessagingDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Taps are handled here even without Firebase (the SDK opens the chat).
        UNUserNotificationCenter.current().delegate = self
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else {
            log("Push notifications off: this build has no Firebase project")
            return true
        }
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            self.log(granted ? "Notifications allowed" : "Notifications not allowed\(error.map { ": \($0.localizedDescription)" } ?? "")")
        }
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        log("Apple push registration failed: \(error.localizedDescription)")
    }

    // 1. The phone's Firebase token, at start-up and when it changes.
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        DispatchQueue.main.async {
            NiioChat.setPushToken(fcmToken)
            self.log(fcmToken == nil ? "No Firebase token" : "Firebase token received")
        }
    }

    // 2. While the app is open: shown unless that chat is on screen.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        DispatchQueue.main.async {
            if NiioChat.isNiioNotification(info) {
                let options = NiioChat.presentationOptions(for: info)
                self.log(options.isEmpty ? "Notification for the open chat: not shown" : "Notification shown")
                completionHandler(options)
            } else {
                completionHandler([.banner, .sound])
            }
        }
    }

    // 3. A tap opens its chat.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        DispatchQueue.main.async {
            if NiioChat.handleNotificationTap(info) { self.log("Notification tapped: opening its chat") }
            completionHandler()
        }
    }

    private func log(_ message: String) {
        DispatchQueue.main.async { EventLog.shared.add(message) }
    }
}
