import Foundation

/// Todo lo que la app recuerda entre sesiones. Se guarda como JSON en Application Support.
struct SavedState: Codable, Sendable {
    /// Álbum que muestran los widgets de la Mac (deslizar a la derecha).
    var generalAlbumID: String?
    /// Álbumes que aparecen como botones debajo de cada foto.
    var quickAlbumIDs: [String] = []
    /// Las fotos creadas desde esta fecha entran en la pila.
    var startDate: Date?
    /// Fotos que ya pasaron por la pila (clasificadas o saltadas).
    var reviewedIDs: Set<String> = []
    /// Fotos que llegaron a la fototeca después de configurar la app, aunque su fecha sea vieja
    /// (por ejemplo, una foto antigua que te mandaron por AirDrop).
    var extraIDs: Set<String> = []
    /// Marca de la fototeca para saber qué fotos se añadieron desde la última vez.
    var changeToken: Data?
    var hideScreenshots: Bool = false
    var includeVideos: Bool = true
    var totalClassified: Int = 0
    /// Cuántas fotos has mandado a cada álbum desde la app; los más usados se muestran primero.
    var albumUsage: [String: Int] = [:]
    /// Álbumes de los que se saca la foto al clasificarla (por ejemplo el que crea WhatsApp).
    /// Se guardan por nombre porque WhatsApp vuelve a crear su álbum si lo borras.
    var emptyAlbumTitles: [String] = SavedState.defaultEmptyAlbumTitles

    static let defaultEmptyAlbumTitles = ["WhatsApp"]

    /// Fotos borradas en FotoSwipe que todavía tienes que borrar en Google Fotos (la más vieja primero).
    var googlePending: [GooglePendingPhoto] = []
    /// Si está apagado, lo que borras no se anota (útil si la copia de Google Fotos es semanal).
    var noteGoogleDeletes: Bool = true

    // Sugerencias con IA (todo en el iPhone)
    var suggestionsEnabled: Bool = true
    /// Marca solos los botones de los álbumes sugeridos.
    var autoSelectSuggestions: Bool = true
    /// Reglas: a qué álbum van las capturas, los animales y las fotos de cámara.
    var screenshotAlbumID: String?
    var screenshotsToGeneral: Bool = false
    var animalAlbumID: String?
    var cameraAlbumID: String?
    /// Ya se buscaron álbumes con nombres como "Mascotas" o "Cámara" para las reglas.
    var rulesInitialized: Bool = false
    /// Qué haces con General según el tipo de foto ("camera", "other"...), para aprender tu costumbre.
    var generalStats: [String: GeneralStat] = [:]

    var isConfigured: Bool { generalAlbumID != nil && startDate != nil }

    init() {}

    // Decodificación tolerante: si en una versión futura se agregan campos, los datos viejos siguen cargando.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generalAlbumID = try c.decodeIfPresent(String.self, forKey: .generalAlbumID)
        quickAlbumIDs = try c.decodeIfPresent([String].self, forKey: .quickAlbumIDs) ?? []
        startDate = try c.decodeIfPresent(Date.self, forKey: .startDate)
        reviewedIDs = try c.decodeIfPresent(Set<String>.self, forKey: .reviewedIDs) ?? []
        extraIDs = try c.decodeIfPresent(Set<String>.self, forKey: .extraIDs) ?? []
        changeToken = try c.decodeIfPresent(Data.self, forKey: .changeToken)
        hideScreenshots = try c.decodeIfPresent(Bool.self, forKey: .hideScreenshots) ?? false
        includeVideos = try c.decodeIfPresent(Bool.self, forKey: .includeVideos) ?? true
        totalClassified = try c.decodeIfPresent(Int.self, forKey: .totalClassified) ?? 0
        albumUsage = try c.decodeIfPresent([String: Int].self, forKey: .albumUsage) ?? [:]
        emptyAlbumTitles = try c.decodeIfPresent([String].self, forKey: .emptyAlbumTitles)
            ?? SavedState.defaultEmptyAlbumTitles
        googlePending = try c.decodeIfPresent([GooglePendingPhoto].self, forKey: .googlePending) ?? []
        noteGoogleDeletes = try c.decodeIfPresent(Bool.self, forKey: .noteGoogleDeletes) ?? true
        suggestionsEnabled = try c.decodeIfPresent(Bool.self, forKey: .suggestionsEnabled) ?? true
        autoSelectSuggestions = try c.decodeIfPresent(Bool.self, forKey: .autoSelectSuggestions) ?? true
        screenshotAlbumID = try c.decodeIfPresent(String.self, forKey: .screenshotAlbumID)
        screenshotsToGeneral = try c.decodeIfPresent(Bool.self, forKey: .screenshotsToGeneral) ?? false
        animalAlbumID = try c.decodeIfPresent(String.self, forKey: .animalAlbumID)
        cameraAlbumID = try c.decodeIfPresent(String.self, forKey: .cameraAlbumID)
        rulesInitialized = try c.decodeIfPresent(Bool.self, forKey: .rulesInitialized) ?? false
        generalStats = try c.decodeIfPresent([String: GeneralStat].self, forKey: .generalStats) ?? [:]
    }
}

/// Cuántas fotos de un tipo mandaste a General y cuántas no.
struct GeneralStat: Codable, Sendable {
    var toGeneral = 0
    var skipped = 0

    var total: Int { toGeneral + skipped }

    mutating func record(_ wentToGeneral: Bool, undo: Bool = false) {
        let step = undo ? -1 : 1
        if wentToGeneral { toGeneral = max(0, toGeneral + step) } else { skipped = max(0, skipped + step) }
    }
}

enum StateStorage {
    private static let queue = DispatchQueue(label: "fotoswipe.estado")

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("estado.json")
    }

    static func load() -> SavedState {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(SavedState.self, from: data) else {
            return SavedState()
        }
        return state
    }

    /// Guarda en segundo plano, en orden, para no trabar los deslizamientos.
    static func save(_ state: SavedState) {
        queue.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(state)
                try data.write(to: url, options: .atomic)
            } catch {
                print("No se pudo guardar el estado: \(error)")
            }
        }
    }
}
