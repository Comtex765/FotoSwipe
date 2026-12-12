import Foundation
import UIKit

/// Foto que borraste en FotoSwipe pero que sigue en Google Fotos (ninguna app puede borrar ahí).
/// Se guarda su fecha y una miniatura para que la encuentres en Google Fotos.
struct GooglePendingPhoto: Codable, Sendable, Identifiable, Hashable {
    /// También es el nombre del archivo de la miniatura.
    var id: String = UUID().uuidString
    var creationDate: Date?
    var deletedAt: Date = .now
    var isVideo: Bool = false
    var duration: Double = 0
}

/// Miniaturas de las fotos borradas. Después de borrar, Fotos ya no las entrega.
enum PendingThumbnails {
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("google-pendientes", isDirectory: true)
    }

    private static func url(for id: String) -> URL {
        folder.appendingPathComponent("\(id).jpg")
    }

    static func save(_ data: Data, for id: String) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url(for: id), options: .atomic)
        } catch {
            print("No se pudo guardar la miniatura: \(error)")
        }
    }

    static func image(for id: String) -> UIImage? {
        UIImage(contentsOfFile: url(for: id).path)
    }

    static func remove(_ id: String) {
        try? FileManager.default.removeItem(at: url(for: id))
    }
}
