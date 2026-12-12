import Photos
import UIKit

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int?
}

/// Convierte un resultado de PhotoKit en un arreglo normal.
func allObjects<T: AnyObject>(_ result: PHFetchResult<T>) -> [T] {
    guard result.count > 0 else { return [] }
    return result.objects(at: IndexSet(integersIn: 0..<result.count))
}

/// Caja para sacar un valor de un bloque `performChanges`.
final class ResultBox<Value>: @unchecked Sendable {
    var value: Value?
}

extension PHImageManager {
    /// Entrega primero una versión rápida (borrosa) y luego la imagen buena.
    /// Si la foto está solo en iCloud, la descarga.
    func imageStream(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode,
                     options: PHImageRequestOptions) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let requestID = requestImage(for: asset, targetSize: targetSize, contentMode: contentMode,
                                         options: options) { image, info in
                if let image { continuation.yield(image) }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let failed = info?[PHImageErrorKey] != nil
                if !degraded || cancelled || failed { continuation.finish() }
            }
            continuation.onTermination = { [weak self] _ in
                self?.cancelImageRequest(requestID)
            }
        }
    }
}

extension PHAsset {
    var isScreenshot: Bool { mediaSubtypes.contains(.photoScreenshot) }

    var durationText: String {
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
