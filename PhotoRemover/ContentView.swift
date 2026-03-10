import SwiftUI
import Photos
import UserNotifications

struct ContentView: View {
    @StateObject private var monitor = PhotoMonitor.shared
    @StateObject private var deletionManager = DeletionManager.shared
    @State private var showingDeleteConfirmation = false
    @State private var photoAuthStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var notificationAuthStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        NavigationStack {
            List {
                serviceStatusSection
                permissionsSection
                if monitor.isMonitoring {
                    activitySection
                    pendingDeletionsSection
                }
            }
            .navigationTitle("PhotoRemover")
            .listStyle(.insetGrouped)
            .task {
                await checkNotificationStatus()
            }
            .confirmationDialog(
                "Delete Expired Photos",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    Task { _ = await deletionManager.deleteExpired() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                let count = deletionManager.pendingDeletions.filter(\.isExpired).count
                Text("This will move \(count) photo(s) to Recently Deleted. iOS will ask for confirmation.")
            }
        }
    }

    // MARK: - Service Status

    private var serviceStatusSection: some View {
        Section {
            HStack(spacing: 14) {
                // Status indicator
                ZStack {
                    Circle()
                        .fill(monitor.isMonitoring ? Color.green.opacity(0.2) : Color.secondary.opacity(0.1))
                        .frame(width: 44, height: 44)
                    Image(systemName: monitor.isMonitoring ? "eye.fill" : "eye.slash")
                        .font(.title3)
                        .foregroundStyle(monitor.isMonitoring ? .green : .secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(monitor.serviceStatus.rawValue)
                        .font(.headline)
                    Text(monitor.isMonitoring ? "Monitoring photo library" : "Service stopped")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { monitor.isMonitoring },
                    set: { newValue in
                        if newValue { monitor.startMonitoring() }
                        else { monitor.stopMonitoring() }
                    }
                ))
                .labelsHidden()
            }
            .padding(.vertical, 4)

            if monitor.isMonitoring {
                Button {
                    Task { await monitor.scanRecentPhotos() }
                } label: {
                    Label("Scan Now", systemImage: "arrow.clockwise")
                }
                .disabled(monitor.serviceStatus == .scanning)
            }
        } header: {
            Text("Service")
        } footer: {
            if let lastScan = monitor.lastScanDate {
                Text("Last scan: \(lastScan.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }

    // MARK: - Permissions

    private var permissionsSection: some View {
        Section("Permissions") {
            PermissionRow(
                title: "Photo Library",
                icon: "photo.on.rectangle",
                status: photoPermissionText,
                granted: photoAuthStatus == .authorized || photoAuthStatus == .limited
            )

            PermissionRow(
                title: "Notifications",
                icon: "bell.fill",
                status: notificationPermissionText,
                granted: notificationAuthStatus == .authorized
            )
        }
    }

    // MARK: - Activity

    private var activitySection: some View {
        Section("Activity") {
            LabeledContent("Scanned") {
                Text("\(monitor.photosScanned)")
                    .monospacedDigit()
            }
            LabeledContent("Documents Found") {
                Text("\(monitor.documentsDetected)")
                    .monospacedDigit()
            }
            LabeledContent("Deleted") {
                Text("\(deletionManager.deletedCount)")
                    .monospacedDigit()
            }
            LabeledContent("Rescued") {
                Text("\(deletionManager.rescuedCount)")
                    .monospacedDigit()
            }
        }
    }

    // MARK: - Pending Deletions

    @ViewBuilder
    private var pendingDeletionsSection: some View {
        if !deletionManager.pendingDeletions.isEmpty {
            Section {
                ForEach(deletionManager.pendingDeletions) { pending in
                    PendingDeletionRow(pending: pending)
                }
            } header: {
                HStack {
                    Text("Pending (\(deletionManager.pendingDeletions.count))")
                    Spacer()
                    let expiredCount = deletionManager.pendingDeletions.filter(\.isExpired).count
                    if expiredCount > 0 {
                        Button("Delete \(expiredCount) Expired") {
                            showingDeleteConfirmation = true
                        }
                        .font(.caption)
                        .textCase(nil)
                    }
                }
            }
        } else {
            Section {
                ContentUnavailableView(
                    "No Documents Detected",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("Schoolwork photos will appear here automatically.")
                )
            }
        }
    }

    // MARK: - Helpers

    private var photoPermissionText: String {
        switch photoAuthStatus {
        case .authorized: return "Full Access"
        case .limited: return "Limited Access"
        case .denied, .restricted: return "Denied"
        case .notDetermined: return "Not Requested"
        @unknown default: return "Unknown"
        }
    }

    private var notificationPermissionText: String {
        switch notificationAuthStatus {
        case .authorized: return "Enabled"
        case .provisional: return "Provisional"
        case .ephemeral: return "Ephemeral"
        case .denied: return "Denied"
        case .notDetermined: return "Not Requested"
        @unknown default: return "Unknown"
        }
    }

    private func checkNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationAuthStatus = settings.authorizationStatus
    }
}

// MARK: - Permission Row

struct PermissionRow: View {
    let title: String
    let icon: String
    let status: String
    let granted: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(granted ? .green : .orange)
                .frame(width: 24)

            Text(title)

            Spacer()

            Text(status)
                .font(.caption)
                .foregroundStyle(granted ? Color.secondary : Color.orange)
        }
    }
}

// MARK: - Pending Deletion Row

struct PendingDeletionRow: View {
    let pending: PendingDeletion
    @StateObject private var deletionManager = DeletionManager.shared

    var body: some View {
        HStack(spacing: 12) {
            if let thumbnail = pending.thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.secondary.opacity(0.15))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                    }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(pending.isExpired ? "Ready to delete" : pending.timeRemainingFormatted)
                    .font(.subheadline.monospacedDigit())
                    .fontWeight(.medium)
                    .foregroundStyle(pending.isExpired ? .red : .primary)

                Text(pending.detectedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 12) {
                Button {
                    deletionManager.rescue(id: pending.id)
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                }
                .buttonStyle(.borderless)

                Button {
                    Task { _ = await deletionManager.deleteNow(id: pending.id) }
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    ContentView()
}
