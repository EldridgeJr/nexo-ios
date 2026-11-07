import UIKit
import UserNotifications

extension Notification.Name {
    /// Posted when the user taps a Nexo alert push. userInfo contains "alertId": Int.
    static let nexoAlertTapped = Notification.Name("nexoAlertTapped")
}

/// Bridges UIKit-only callbacks (push notification registration, token delivery,
/// notification taps) into the SwiftUI app via `@UIApplicationDelegateAdaptor`.
final class NexoAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Re-fetch the APNs token each launch if push is already allowed; tokens can rotate.
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            DispatchQueue.main.async { application.registerForRemoteNotifications() }
        }
        return true
    }

    /// Called by iOS when an APNs device token is issued. We remember it and, if someone is
    /// signed in, register it with the backend under that account so their alerts reach this phone.
    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        UserDefaults.standard.set(token, forKey: AuthStore.apnsTokenKey)
        Task { await AuthStore.registerStoredPushToken() }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("APNs registration failed: \(error.localizedDescription)")
    }

    /// Show notifications even when the app is in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    /// Fired when the user taps a notification (foreground OR cold launch via push tap).
    /// We broadcast the alertId via NotificationCenter so the SwiftUI hierarchy can
    /// switch to the Alarme tab and open the relevant alert.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let alertId = userInfo["alertId"] as? Int, alertId > 0 {
            NotificationCenter.default.post(
                name: .nexoAlertTapped,
                object: nil,
                userInfo: ["alertId": alertId]
            )
        }
        completionHandler()
    }
}
