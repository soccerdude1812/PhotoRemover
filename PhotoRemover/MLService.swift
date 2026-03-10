import Foundation
import Vision
import Photos
import UIKit

final class MLService: Sendable {
    static let shared = MLService()
    private init() {}

    /// Minimum confidence to classify as a document
    let confidenceThreshold: Float = 0.7

    /// Labels indicating homework/schoolwork photos (safe to auto-delete)
    static let homeworkLabels = [
        "handwriting", "paper", "notebook", "equation", "text",
        "document", "receipt", "letter", "page"
    ]

    /// Labels indicating sensitive documents (NEVER auto-delete)
    static let sensitiveLabels = [
        "passport", "id_card", "identification", "license",
        "credit_card", "drivers_license", "social_security"
    ]

    /// Analyzes a PHAsset to determine if it contains homework/schoolwork
    func isDocument(asset: PHAsset) async -> Bool {
        guard let image = await loadImage(from: asset) else { return false }
        return await isDocument(image: image)
    }

    /// Analyzes a UIImage to determine if it contains homework/schoolwork
    func isDocument(image: UIImage) async -> Bool {
        guard let cgImage = image.cgImage else { return false }

        // Try document segmentation first (most reliable)
        let hasDocumentSegment = await detectDocumentSegment(in: cgImage)
        if hasDocumentSegment { return true }

        // Fallback: classify image for homework-related labels
        return await classifyAsHomework(cgImage: cgImage)
    }

    /// Evaluates classification observations against homework/sensitive label filters.
    /// Returns true only if homework labels match AND no sensitive labels are detected.
    /// Extracted as static for testability.
    static func evaluateClassifications(
        _ observations: [(identifier: String, confidence: Float)],
        threshold: Float
    ) -> Bool {
        // SAFETY FIRST: reject if any sensitive label has high confidence
        let hasSensitive = observations.contains { obs in
            sensitiveLabels.contains(where: { obs.identifier.lowercased().contains($0) })
                && obs.confidence >= threshold
        }
        if hasSensitive { return false }

        // Then check for homework-related labels
        return observations.contains { obs in
            homeworkLabels.contains(where: { obs.identifier.lowercased().contains($0) })
                && obs.confidence >= threshold
        }
    }

    // MARK: - Private Methods

    private func detectDocumentSegment(in cgImage: CGImage) async -> Bool {
        await withCheckedContinuation { continuation in
            let request = VNDetectDocumentSegmentationRequest { request, error in
                guard error == nil,
                      let results = request.results as? [VNRectangleObservation],
                      let topResult = results.first else {
                    continuation.resume(returning: false)
                    return
                }
                continuation.resume(returning: topResult.confidence >= self.confidenceThreshold)
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: false)
            }
        }
    }

    private func classifyAsHomework(cgImage: CGImage) async -> Bool {
        await withCheckedContinuation { continuation in
            let request = VNClassifyImageRequest { request, error in
                guard error == nil,
                      let results = request.results as? [VNClassificationObservation] else {
                    continuation.resume(returning: false)
                    return
                }

                let observations = results.map {
                    (identifier: $0.identifier, confidence: $0.confidence)
                }
                let isHomework = Self.evaluateClassifications(
                    observations, threshold: self.confidenceThreshold
                )
                continuation.resume(returning: isHomework)
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: false)
            }
        }
    }

    private func loadImage(from asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false
            options.isNetworkAccessAllowed = true

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 1024, height: 1024),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
