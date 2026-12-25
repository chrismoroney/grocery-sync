//
//  PushNotifications.swift
//  GrocerySync
//

import Combine
import Supabase
import UIKit
import UserNotifications

/// Lets this phone be told when someone is at the store, even with the app closed.
///
/// Apple only allows this for apps signed by a paid developer account with the Push
/// Notifications capability. Without it no device token arrives, and the app never
/// offers notifications.
@MainActor
final class PushNotifications: NSObject, ObservableObject {
    static let shared = PushNotifications()

    /// Notifications would work, and the person hasn't been asked yet.
    @Published private(set) var canOffer = false
    /// The group from a notification that was just tapped.
    @Published var groupToOpen: UUID?

    private var deviceToken: String?

    /// Call once someone is signed in. Apple's answer arrives in `received(_:)`.
    func start() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    func received(_ token: Data) {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
        Task { await refresh() }
    }

    func turnOn() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    /// Call before signing out, while the server still knows who is asking.
    func forgetThisPhone() async {
        canOffer = false
        guard let deviceToken else { return }
        _ = try? await Backend.client.rpc("unregister_device", params: ["device_token": deviceToken]).execute()
    }

    private func refresh() async {
        guard let deviceToken else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        canOffer = status == .notDetermined
        guard status == .authorized else { return }

        #if DEBUG
        let isSandbox = true
        #else
        let isSandbox = false
        #endif
        let device: [String: AnyJSON] = [
            "device_token": .string(deviceToken),
            "app_bundle_id": .string(Bundle.main.bundleIdentifier ?? ""),
            "sandbox": .bool(isSandbox)
        ]
        _ = try? await Backend.client.rpc("register_device", params: device).execute()
    }
}

extension PushNotifications: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let groupId = response.notification.request.content.userInfo["group_id"] as? String
        groupToOpen = groupId.flatMap(UUID.init(uuidString:))
        completionHandler()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = PushNotifications.shared
        return true
    }

    func application(
        _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotifications.shared.received(deviceToken)
    }
}
