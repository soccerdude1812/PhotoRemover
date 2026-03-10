import Foundation
import Photos
import UIKit
import UserNotifications
import Combine

struct PendingDeletion: Identifiable {
    let id: String // PHAsset localIdentifier
    let asset: PHAsset
    let detectedAt: Date
    let expiresAt: Date
    var thumbnail: UIImage?

    var timeRemaining: TimeInterval {
        max(0, expiresAt.timeIntervalSinceNow)
    }

    var isExpired: Bool {
        timeRemaining <= 0
    }

    var timeRemainingFormatted: String {
        let remaining = Int(timeRemaining)
        let minutes = remaining / 60
        let seconds = remaining % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

@MainActor
final class DeletionManager: ObservableObject {
    static let shared = DeletionManager()

    @Published var pendingDeletions: [PendingDeletion] = []
    @Published var isMonitoring: Bool = false
    @Published var rescuedCount: Int = 0
    @Published var deletedCount: Int = 0

    /// Duration before a detected document photo expires (default: 10 minutes)
    let deletionDelay: TimeInterval = 10 * 60

    private var timer: Timer?

    private init() {
        requestNotificationPermission()
    }

    // MARK: - Public Methods

    /// Add a photo to the pending deletion queue
    func addPendingDeletion(asset: PHAsset, thumbnail: UIImage? = nil) {
        // Don't add duplicates
        guard !pendingDeletions.contains(where: { $0.id == asset.localIdentifier }) else { return }

        let now = Date()
        let pending = PendingDeletion(
            id: asset.localIdentifier,
            asset: asset,
            detectedAt: now,
            expiresAt: now.addingTimeInterval(deletionDelay),
            thumbnail: thumbnail
        )
        pendingDeletions.append(pending)
        scheduleNotification(for: pending)
        startTimerIfNeeded()
    }

    /// Remove a photo from the pending deletion queue (rescue it)
    func rescue(id: String) {
        pendingDeletions.removeAll { $0.id == id }
        rescuedCount += 1
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])

        if pendingDeletions.isEmpty {
            stopTimer()
        }
    }

    /// Delete all expired photos
    func deleteExpired() async -> Bool {
        let expired = pendingDeletions.filter { $0.isExpired }
        guard !expired.isEmpty else { return true }

        let assets = expired.map { $0.asset }
        let identifiers = expired.map { $0.id }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSFastEnumeration)
            }
            deletedCount += identifiers.count
            pendingDeletions.removeAll { identifiers.contains($0.id) }
            if pendingDeletions.isEmpty { stopTimer() }
            return true
        } catch {
            print("Failed to delete photos: \(error.localizedDescription)")
            return false
        }
    }

    /// Delete a specific pending photo
    func deleteNow(id: String) async -> Bool {
        guard let pending = pendingDeletions.first(where: { $0.id == id }) else { return false }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([pending.asset] as NSFastEnumeration)
            }
            deletedCount += 1
            pendingDeletions.removeAll { $0.id == id }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
            if pendingDeletions.isEmpty { stopTimer() }
            return true
        } catch {
            print("Failed to delete photo: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Timer

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.objectWillChange.send()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Notifications

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                print("Notification permission error: \(error.localizedDescription)")
            }
        }
    }

    private func scheduleNotification(for pending: PendingDeletion) {
        let content = UNMutableNotificationContent()
        content.title = "Photo Ready for Deletion"
        content.body = "A schoolwork photo detected \(Int(deletionDelay / 60)) minutes ago is ready to be deleted."
        content.sound = .default
        content.categoryIdentifier = "PHOTO_DELETION"

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: deletionDelay,
            repeats: false
        )

        let request = UNNotificationRequest(
            identifier: pending.id,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request)
    }
}
