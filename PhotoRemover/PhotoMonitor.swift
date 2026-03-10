import Foundation
import Photos
import UIKit
import BackgroundTasks

@MainActor
final class PhotoMonitor: NSObject, ObservableObject {
    static let shared = PhotoMonitor()

    // MARK: - BGTask Identifiers

    static let refreshTaskIdentifier = "com.eeshan.PhotoRemover.refresh"
    static let processingTaskIdentifier = "com.eeshan.PhotoRemover.processing"

    // MARK: - Published State

    @Published var isMonitoring: Bool = false {
        didSet {
            UserDefaults.standard.set(isMonitoring, forKey: "isMonitoring")
        }
    }
    @Published var lastScanDate: Date?
    @Published var photosScanned: Int = 0
    @Published var documentsDetected: Int = 0
    @Published var serviceStatus: ServiceStatus = .idle

    enum ServiceStatus: String {
        case idle = "Idle"
        case active = "Active"
        case scanning = "Scanning"
        case backgroundRefresh = "Background Refresh"
    }

    private var latestFetchResult: PHFetchResult<PHAsset>?
    private let mlService = MLService.shared
    private let deletionManager = DeletionManager.shared

    private override init() {
        super.init()
        // Restore persisted monitoring state
        if UserDefaults.standard.bool(forKey: "isMonitoring") {
            startMonitoring()
        }
    }

    // MARK: - BGTaskScheduler Registration (call once at launch)

    static func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: refreshTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            Task { @MainActor in
                PhotoMonitor.shared.handleAppRefresh(task: refreshTask)
            }
        }

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: processingTaskIdentifier,
            using: nil
        ) { task in
            guard let processingTask = task as? BGProcessingTask else { return }
            Task { @MainActor in
                PhotoMonitor.shared.handleProcessingTask(task: processingTask)
            }
        }
    }

    // MARK: - Background Task Scheduling

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60) // 15 min minimum

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            print("[PhotoMonitor] Failed to schedule refresh: \(error.localizedDescription)")
        }
    }

    func scheduleBackgroundProcessing() {
        let request = BGProcessingTaskRequest(identifier: Self.processingTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60) // 1 hour
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            print("[PhotoMonitor] Failed to schedule processing: \(error.localizedDescription)")
        }
    }

    // MARK: - Background Task Handlers

    private func handleAppRefresh(task: BGAppRefreshTask) {
        guard isMonitoring else {
            task.setTaskCompleted(success: true)
            return
        }

        serviceStatus = .backgroundRefresh

        // Schedule the next refresh before we start work
        scheduleBackgroundRefresh()

        let scanTask = Task {
            await scanRecentPhotos(count: 10)
            return true
        }

        task.expirationHandler = {
            scanTask.cancel()
        }

        Task {
            let success = await scanTask.value
            task.setTaskCompleted(success: success)
            serviceStatus = .active
        }
    }

    private func handleProcessingTask(task: BGProcessingTask) {
        guard isMonitoring else {
            task.setTaskCompleted(success: true)
            return
        }

        serviceStatus = .backgroundRefresh

        // Schedule the next processing task
        scheduleBackgroundProcessing()

        let scanTask = Task {
            await scanRecentPhotos(count: 50)
            _ = await deletionManager.deleteExpired()
            return true
        }

        task.expirationHandler = {
            scanTask.cancel()
        }

        Task {
            let success = await scanTask.value
            task.setTaskCompleted(success: success)
            serviceStatus = .active
        }
    }

    // MARK: - Public Methods

    func startMonitoring() {
        guard !isMonitoring else { return }

        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized, .limited:
            beginObserving()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] newStatus in
                Task { @MainActor in
                    if newStatus == .authorized || newStatus == .limited {
                        self?.beginObserving()
                    }
                }
            }
        default:
            print("[PhotoMonitor] Photo library access denied")
        }
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        isMonitoring = false
        serviceStatus = .idle
        deletionManager.isMonitoring = false

        // Cancel pending background tasks
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskIdentifier)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.processingTaskIdentifier)
    }

    /// Perform a scan of recent photos
    func scanRecentPhotos(count: Int = 20) async {
        serviceStatus = .scanning

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = count

        let results = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        latestFetchResult = results

        var scanned = 0
        var detected = 0

        // Collect assets first, then process
        var assets: [PHAsset] = []
        results.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        for asset in assets {
            scanned += 1
            let isDoc = await mlService.isDocument(asset: asset)
            if isDoc {
                detected += 1
                let thumbnail = await loadThumbnail(for: asset)
                deletionManager.addPendingDeletion(asset: asset, thumbnail: thumbnail)
            }
            photosScanned = scanned
            documentsDetected = detected
        }

        lastScanDate = Date()
        serviceStatus = isMonitoring ? .active : .idle
    }

    // MARK: - App Lifecycle

    /// Call when app enters background to schedule BG tasks
    func onEnterBackground() {
        guard isMonitoring else { return }
        scheduleBackgroundRefresh()
        scheduleBackgroundProcessing()
    }

    // MARK: - Private Methods

    private func beginObserving() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        latestFetchResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        PHPhotoLibrary.shared().register(self)
        isMonitoring = true
        serviceStatus = .active
        deletionManager.isMonitoring = true
    }

    private func processNewAssets(_ assets: [PHAsset]) {
        Task { @MainActor in
            for asset in assets {
                photosScanned += 1
                let isDoc = await mlService.isDocument(asset: asset)
                if isDoc {
                    documentsDetected += 1
                    let thumbnail = await loadThumbnail(for: asset)
                    deletionManager.addPendingDeletion(asset: asset, thumbnail: thumbnail)
                }
            }
            lastScanDate = Date()
        }
    }

    private func loadThumbnail(for asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .fastFormat
            options.isSynchronous = false

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 100, height: 100),
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}

// MARK: - PHPhotoLibraryChangeObserver

extension PhotoMonitor: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            guard let fetchResult = latestFetchResult,
                  let changes = changeInstance.changeDetails(for: fetchResult) else { return }

            latestFetchResult = changes.fetchResultAfterChanges

            if !changes.insertedObjects.isEmpty {
                let inserted = changes.insertedObjects
                processNewAssets(inserted)
            }
        }
    }
}
