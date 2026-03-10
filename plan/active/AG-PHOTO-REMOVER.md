# AG-PHOTO-REMOVER - Open Source Utility Plan

This project implements a specialized iOS utility meant to be open-sourced. It runs in the background to automatically detect "schoolwork" (documents, paper) photos and schedules them for deletion after 10 minutes.

## Core Goal: "Set and Forget" Utility
The project should feel less like a "consumer app" and more like a background service. The UI's primary purpose is to manage permissions and show a log of pending/rescued deletions.

## Research Findings & Constraints
- **Background Photo Monitoring**: We use `PHPhotoLibraryChangeObserver`. To keep this alive in the background, the app uses background fetch and processing tasks.
- **Deletion Restrictions (CRITICAL)**: iOS **strictly prevents** third-party apps from deleting photos without a user-facing system prompt.
- **Open Source Strategy**: 
  - Keep the codebase "developer-friendly" (clean Swift code, clear separation of concerns).
  - Use a minimal, utility-focused SwiftUI interface.
  - Document strictly on-device processing (Privacy-first).

## Implementation Refinement
- **Current State**: Claude has implemented the foundation (`MLService`, `PhotoMonitor`, `DeletionManager`).
- **Refinement**: Ensure the background service is robust against app suspension. Add clear open-source documentation (README.md).

## Proposed Changes
- [MODIFY] `ContentView.swift`: Refactor to a "Service Dashboard" style.
- [MODIFY] `PhotoMonitor.swift`: Add robust background task registration.
- [MODIFY] `MLService.swift`: Refine classification to favor "homework" labels (handwriting, paper, text) while avoiding "sensitive" labels (ID, Passport).
- [NEW] GitHub Setup: Initialize git, add .gitignore, and prepare for repository creation.
- [PROCEED] Manual/Phone testing phase.
- [NEW] `README.md`: Professional project documentation for GitHub.

## Verification Plan

### Manual Verification
1. **Photo Detection**: Take a photo of a document. Verify the app detects it and adds it to the queue.
2. **Timer**: Verify the 10-minute countdown (can be shortened for testing in `DeletionManager.swift`).
3. **Notification**: Verify a push notification is received when the timer expires.
4. **Deletion**: Verify that tapping 'Delete' in the app triggers the system prompt and moves the photo to 'Recently Deleted'.

## Implementation Status
- [x] Core architecture implemented (MLService, PhotoMonitor, DeletionManager).
- [x] Services (ML, Monitoring, Deletion) are functional.
- [x] **BGTaskScheduler integration** — `PhotoMonitor` registers two background tasks:
  - `BGAppRefreshTask` (15-min interval): scans 10 recent photos while backgrounded.
  - `BGProcessingTask` (1-hour interval): scans 50 photos + auto-deletes expired items.
  - Tasks auto-schedule on `scenePhase == .background` and re-schedule themselves.
  - Monitoring state persisted via `UserDefaults` so service resumes after app relaunch.
- [x] **Service Dashboard UI** — `ContentView` refactored from basic list to utility dashboard:
  - Service status section with visual indicator (active/idle/scanning/background refresh).
  - Permissions section showing Photo Library + Notifications authorization state.
  - Activity section with counters (scanned, detected, deleted, rescued).
  - Pending deletions with inline rescue/delete actions and "Delete N Expired" bulk action.
- [x] **DeletionManager** tracks `deletedCount` and `rescuedCount` for dashboard metrics.
- [x] **Info.plist** updated with `BGTaskSchedulerPermittedIdentifiers`, `UIBackgroundModes`, and `NSPhotoLibraryUsageDescription`.
- [x] Build compiles with zero errors (Swift 6 strict concurrency).
- [x] **MLService classification refined** — `VNClassifyImageRequest` logic updated:
  - Homework labels: handwriting, paper, notebook, equation, text, document, receipt, letter, page.
  - Sensitive labels explicitly blocked: passport, id_card, identification, license, credit_card, drivers_license, social_security.
  - Safety-first logic: sensitive labels checked BEFORE homework labels — any high-confidence sensitive match rejects the photo.
  - `evaluateClassifications(_:threshold:)` extracted as static method for unit testability.
- [x] **Classification filter tests** — 12 new test cases covering:
  - Homework label detection (handwriting, paper, notebook/equation).
  - Sensitive label blocking (passport, ID card, credit card, license).
  - Threshold boundary behavior (below threshold ignored, low-confidence sensitive doesn't block).
  - Edge cases (empty observations, no relevant labels, case-insensitive matching).
- [ ] README.md — professional open-source documentation (next step).
- [ ] Manual/phone testing phase.
