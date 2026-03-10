import SwiftUI
import UserNotifications

@main
struct PhotoRemoverApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                Task { @MainActor in
                    PhotoMonitor.shared.onEnterBackground()
                }
            }
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self

        // Register background tasks (must happen before app finishes launching)
        PhotoMonitor.registerBackgroundTasks()

        // Register notification category with actions
        let deleteAction = UNNotificationAction(
            identifier: "DELETE_ACTION",
            title: "Review & Delete",
            options: [.foreground]
        )
        let dismissAction = UNNotificationAction(
            identifier: "DISMISS_ACTION",
            title: "Keep Photo",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: "PHOTO_DELETION",
            actions: [deleteAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])

        return true
    }

    // Handle notification when app is in foreground
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        return [.banner, .sound]
    }

    // Handle notification tap
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        switch response.actionIdentifier {
        case "DELETE_ACTION", UNNotificationDefaultActionIdentifier:
            break
        case "DISMISS_ACTION":
            let photoId = response.notification.request.identifier
            await DeletionManager.shared.rescue(id: photoId)
        default:
            break
        }
    }
}
