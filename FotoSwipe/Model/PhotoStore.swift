import Observation
import Photos
import SwiftUI

/// Toda la lógica de la app: permisos, álbumes, la pila de fotos pendientes y guardar en álbumes.
@MainActor
@Observable
final class PhotoStore {
    enum Phase: Equatable {
        case needsPermission, denied, limited, needsSetup, ready
    }

    private struct UndoEntry {
        let asset: PHAsset
        let addedAlbumIDs: [String]
        /// Álbumes de los que se sacó (por ejemplo WhatsApp), para devolverla al deshacer.
        let removedAlbumIDs: [String]
        /// Álbumes extra que elegiste (para descontar su uso al deshacer).
        let usedAlbumIDs: [String]
        let wasExtra: Bool
        let counted: Bool
        /// Para descontar lo aprendido sobre General al deshacer.
        let kind: PhotoKind?
        let toGeneral: Bool
    }

    /// A dónde sugiere la IA mandar una foto.
    struct Suggestion: Equatable {
        var toGeneral: Bool
        /// Álbumes extra, sin contar General.
        var albumIDs: [String]
        var reasons: [String]
    }

    private(set) var phase: Phase = .needsPermission
    private(set) var albums: [Album] = []
    /// Fotos pendientes; la primera es la tarjeta de arriba.
    private(set) var queue: [PHAsset] = []
    private(set) var state: SavedState
    private(set) var sessionClassified = 0
    /// Sube cada vez que la app termina de cambiar algo en Fotos, para refrescar lo que dependa de eso.
    private(set) var libraryVersion = 0
    private var undoStack: [UndoEntry] = []
    var errorMessage: String?

    @ObservationIgnored let imageManager = PHCachingImageManager()
    @ObservationIgnored private var collections: [String: PHAssetCollection] = [:]

    // IA en el iPhone
    @ObservationIgnored private let brain = PhotoBrain()
    /// Lo que la IA vio en cada foto de la pila.
    private(set) var analyses: [String: PhotoAnalysis] = [:]
    @ObservationIgnored private var analyzing: Set<String> = []
    /// Fotos analizadas con lo último que aprendió (las demás se vuelven a mirar).
    @ObservationIgnored private var freshIDs: Set<String> = []
    /// De 0 a 1 mientras aprende de tus álbumes; nil si no está aprendiendo.
    private(set) var learningProgress: Double?
    private(set) var learnedCount = 0
    @ObservationIgnored private var learnTask: Task<Void, Never>?
    @ObservationIgnored private var learnedOnce = false
    /// Sube cada vez que termina de aprender; los análisis de antes quedan viejos.
    @ObservationIgnored private var brainGeneration = 0

    static let cardImageSize = CGSize(width: 1200, height: 1600)
    static var imageOptions: PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return options
    }

    init() {
        state = StateStorage.load()
        updatePhase()
    }

    // MARK: - Datos para las vistas

    var canUndo: Bool { !undoStack.isEmpty }

    func album(withID id: String?) -> Album? {
        guard let id else { return nil }
        return albums.first { $0.id == id }
    }

    var generalAlbum: Album? { album(withID: state.generalAlbumID) }

    func usage(of albumID: String) -> Int { state.albumUsage[albumID] ?? 0 }

    static func sameName(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Álbumes que se vacían al clasificar (por ejemplo WhatsApp). No salen como botones.
    var emptiedAlbumIDs: Set<String> {
        Set(albums.filter { album in
            album.id != state.generalAlbumID
                && state.emptyAlbumTitles.contains { Self.sameName($0, album.title) }
        }.map(\.id))
    }

    /// Botones rápidos: los álbumes que más usas van primero; si empatan, en el orden en que los elegiste.
    var quickAlbums: [Album] {
        let emptied = emptiedAlbumIDs
        let ids = state.quickAlbumIDs.filter { $0 != state.generalAlbumID && !emptied.contains($0) }
        let chosenOrder = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { album(withID: $0) }.sorted { a, b in
            let (ua, ub) = (usage(of: a.id), usage(of: b.id))
            if ua != ub { return ua > ub }
            return chosenOrder[a.id, default: .max] < chosenOrder[b.id, default: .max]
        }
    }

    /// Todos tus álbumes menos el general, los más usados primero y luego por nombre.
    var albumsByUsage: [Album] {
        let emptied = emptiedAlbumIDs
        return albums.filter { $0.id != state.generalAlbumID && !emptied.contains($0.id) }.sorted { a, b in
            let (ua, ub) = (usage(of: a.id), usage(of: b.id))
            if ua != ub { return ua > ub }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Álbumes en los que ya está una foto.
    func albumIDsContaining(_ asset: PHAsset) -> Set<String> {
        let result = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        return Set(allObjects(result).map(\.localIdentifier))
    }

    // MARK: - Permisos y carga

    func updatePhase() {
        let newPhase: Phase
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: newPhase = .needsPermission
        case .restricted, .denied: newPhase = .denied
        case .limited: newPhase = .limited
        case .authorized: newPhase = state.isConfigured ? .ready : .needsSetup
        @unknown default: newPhase = .denied
        }
        if newPhase != phase { phase = newPhase }
    }

    func requestPermission() async {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        refresh()
    }

    /// Vuelve a leer álbumes y busca fotos nuevas. Se llama al abrir la app y al volver a ella.
    func refresh() {
        updatePhase()
        guard phase == .ready || phase == .needsSetup else { return }
        loadAlbums()

        // Si borraste el álbum general desde Fotos, hay que elegir otro.
        if phase == .ready, let generalID = state.generalAlbumID, collections[generalID] == nil {
            state.generalAlbumID = nil
            persist()
            updatePhase()
        }
        guard phase == .ready else { return }
        setUpRulesIfNeeded()
        collectNewInsertions()
        buildQueue()
        learn()
    }

    private func loadAlbums() {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var map: [String: PHAssetCollection] = [:]
        var list: [Album] = []
        for collection in allObjects(result) where collection.canPerform(.addContent) {
            map[collection.localIdentifier] = collection
            let count = collection.estimatedAssetCount
            list.append(Album(id: collection.localIdentifier,
                              title: collection.localizedTitle ?? "Sin nombre",
                              count: count == NSNotFound ? nil : count))
        }
        list.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        collections = map
        albums = list
    }

    /// Pregunta a Fotos qué se añadió desde la última vez, aunque la foto tenga fecha vieja.
    private func collectNewInsertions() {
        let library = PHPhotoLibrary.shared()
        guard let data = state.changeToken,
              let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
        else {
            saveCurrentToken()
            return
        }
        do {
            let changes = try library.fetchPersistentChanges(since: token)
            for change in changes {
                guard let details = try? change.changeDetails(for: .asset) else { continue }
                state.extraIDs.formUnion(details.insertedLocalIdentifiers)
                state.extraIDs.subtract(details.deletedLocalIdentifiers)
            }
        } catch {
            // La marca expiró (pasa si no abres la app en mucho tiempo). Seguimos con la fecha de inicio.
        }
        saveCurrentToken()
        persist()
    }

    private func saveCurrentToken() {
        let token = PHPhotoLibrary.shared().currentChangeToken
        state.changeToken = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    private func buildQueue() {
        guard let startDate = state.startDate else {
            queue = []
            return
        }

        // Lo que ya está en el álbum general cuenta como clasificado.
        var excluded = state.reviewedIDs
        if let generalID = state.generalAlbumID, let general = collections[generalID] {
            for asset in allObjects(PHAsset.fetchAssets(in: general, options: nil)) {
                excluded.insert(asset.localIdentifier)
            }
        }

        let byDate = PHFetchOptions()
        byDate.predicate = NSPredicate(format: "creationDate >= %@", startDate as NSDate)
        var candidates = allObjects(PHAsset.fetchAssets(with: byDate))
        if !state.extraIDs.isEmpty {
            candidates += allObjects(PHAsset.fetchAssets(withLocalIdentifiers: Array(state.extraIDs), options: nil))
        }

        var seen = Set<String>()
        var result: [PHAsset] = []
        for asset in candidates {
            let id = asset.localIdentifier
            guard !excluded.contains(id), passesFilters(asset), seen.insert(id).inserted else { continue }
            result.append(asset)
        }
        // Las más nuevas primero.
        result.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        queue = result
        preheat()
    }

    private func passesFilters(_ asset: PHAsset) -> Bool {
        switch asset.mediaType {
        case .image: return !(state.hideScreenshots && asset.isScreenshot)
        case .video: return state.includeVideos
        default: return false
        }
    }

    private func preheat() {
        imageManager.stopCachingImagesForAllAssets()
        imageManager.startCachingImages(for: Array(queue.prefix(4)), targetSize: Self.cardImageSize,
                                        contentMode: .aspectFill, options: Self.imageOptions)
        analyzeUpcoming()
    }

    private func persist() {
        StateStorage.save(state)
    }

    // MARK: - Acciones

    /// Saca la foto de la pila y la guarda en los álbumes elegidos.
    /// - toGeneral: true al deslizar a la derecha.
    /// - extraAlbumIDs: álbumes rápidos marcados con los botones.
    func classify(_ asset: PHAsset, toGeneral: Bool, extraAlbumIDs: Set<String>) {
        var targetIDs = extraAlbumIDs
        if toGeneral, let generalID = state.generalAlbumID { targetIDs.insert(generalID) }
        let counted = !targetIDs.isEmpty
        let current = albumIDsContaining(asset)
        let toAdd = targetIDs.subtracting(current).compactMap { collections[$0] }
        // Si la mandas a algún álbum, sale de los que se vacían (por ejemplo WhatsApp). Saltar no toca nada.
        let toRemove = counted
            ? current.intersection(emptiedAlbumIDs).subtracting(targetIDs)
                .compactMap { collections[$0] }.filter { $0.canPerform(.removeContent) }
            : []

        let id = asset.localIdentifier
        let wasExtra = state.extraIDs.remove(id) != nil
        let used = Array(extraAlbumIDs.filter { $0 != state.generalAlbumID })
        queue.removeAll { $0.localIdentifier == id }
        state.reviewedIDs.insert(id)
        for albumID in used { state.albumUsage[albumID, default: 0] += 1 }
        if counted {
            state.totalClassified += 1
            sessionClassified += 1
        }
        // Aprende tu costumbre con General para este tipo de foto, y la foto pasa a ser un ejemplo.
        let kind = analyses[id]?.kind
        if let kind { state.generalStats[kind.rawValue, default: GeneralStat()].record(toGeneral) }
        let finalAlbums = current.union(targetIDs).subtracting(toRemove.map(\.localIdentifier))
        Task { await brain.remember(assetID: id, albums: finalAlbums) }

        let entry = UndoEntry(asset: asset, addedAlbumIDs: toAdd.map(\.localIdentifier),
                              removedAlbumIDs: toRemove.map(\.localIdentifier),
                              usedAlbumIDs: used, wasExtra: wasExtra, counted: counted,
                              kind: kind, toGeneral: toGeneral)
        undoStack.append(entry)
        if undoStack.count > 100 { undoStack.removeFirst() }
        persist()
        preheat()

        guard !toAdd.isEmpty || !toRemove.isEmpty else { return }
        Task {
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    for collection in toAdd {
                        PHAssetCollectionChangeRequest(for: collection)?.addAssets([asset] as NSArray)
                    }
                    for collection in toRemove {
                        PHAssetCollectionChangeRequest(for: collection)?.removeAssets([asset] as NSArray)
                    }
                }
                libraryChanged()
            } catch {
                errorMessage = "No se pudo guardar la foto en el álbum. Volvió a la pila.\n\n\(error.localizedDescription)"
                restore(entry)
            }
        }
    }

    /// Devuelve la última foto a la pila, la quita de los álbumes donde la puso la app
    /// y la devuelve a los álbumes de los que la sacó (por ejemplo WhatsApp).
    func undo() {
        guard let entry = undoStack.popLast() else { return }
        restore(entry)
        let toClean = entry.addedAlbumIDs.compactMap { collections[$0] }
        let toRefill = entry.removedAlbumIDs.compactMap { collections[$0] }
        guard !toClean.isEmpty || !toRefill.isEmpty else { return }
        let asset = entry.asset
        Task {
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    for collection in toClean {
                        PHAssetCollectionChangeRequest(for: collection)?.removeAssets([asset] as NSArray)
                    }
                    for collection in toRefill {
                        PHAssetCollectionChangeRequest(for: collection)?.addAssets([asset] as NSArray)
                    }
                }
                libraryChanged()
            } catch {
                errorMessage = "No se pudo quitar la foto del álbum. \(error.localizedDescription)"
            }
        }
    }

    /// Después de cambiar algo en Fotos: actualiza los conteos de los álbumes y lo que muestra "ya está".
    private func libraryChanged() {
        loadAlbums()
        libraryVersion += 1
    }

    private func restore(_ entry: UndoEntry) {
        let id = entry.asset.localIdentifier
        undoStack.removeAll { $0.asset.localIdentifier == id }
        state.reviewedIDs.remove(id)
        if entry.wasExtra { state.extraIDs.insert(id) }
        for albumID in entry.usedAlbumIDs {
            let newUsage = max(0, usage(of: albumID) - 1)
            state.albumUsage[albumID] = newUsage
        }
        if entry.counted {
            let newTotal = max(0, state.totalClassified - 1)
            state.totalClassified = newTotal
            sessionClassified = max(0, sessionClassified - 1)
        }
        if let kind = entry.kind {
            state.generalStats[kind.rawValue]?.record(entry.toGeneral, undo: true)
        }
        Task { await brain.forget(assetID: id) }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            queue.removeAll { $0.localIdentifier == id }
            queue.insert(entry.asset, at: 0)
        }
        persist()
        preheat()
    }

    /// Borra la foto (va a "Eliminado recientemente"). iOS pide confirmación.
    /// Queda anotada para que la borres también en Google Fotos.
    func delete(_ asset: PHAsset) async {
        // La miniatura se pide antes: una vez borrada, Fotos ya no la entrega.
        let noteForGoogle = state.noteGoogleDeletes
        let thumbnail = noteForGoogle ? await thumbnailJPEG(for: asset) : nil
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([asset] as NSArray)
            }
            let id = asset.localIdentifier
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                queue.removeAll { $0.localIdentifier == id }
            }
            state.extraIDs.remove(id)
            if noteForGoogle {
                let pending = GooglePendingPhoto(creationDate: asset.creationDate,
                                                 isVideo: asset.mediaType == .video,
                                                 duration: asset.duration)
                if let thumbnail { PendingThumbnails.save(thumbnail, for: pending.id) }
                state.googlePending.append(pending)
            }
            persist()
            preheat()
            libraryChanged()
        } catch let error as PHPhotosError where error.code == .userCancelled {
            // Tocaste "No permitir" en la confirmación de iOS.
        } catch {
            errorMessage = "No se pudo borrar la foto. \(error.localizedDescription)"
        }
    }

    /// Miniatura con lo que ya está en el iPhone (sin descargar de iCloud, para no hacer esperar el borrado).
    private func thumbnailJPEG(for asset: PHAsset) async -> Data? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var best: UIImage?
        for await image in imageManager.imageStream(for: asset, targetSize: CGSize(width: 300, height: 300),
                                                    contentMode: .aspectFill, options: options) {
            best = image
        }
        return best?.jpegData(compressionQuality: 0.75)
    }

    /// Ya las borraste en Google Fotos: salen de la lista.
    func markDoneInGooglePhotos(_ ids: Set<String>) {
        withAnimation {
            state.googlePending.removeAll { ids.contains($0.id) }
        }
        for id in ids { PendingThumbnails.remove(id) }
        persist()
    }

    /// Crea un álbum nuevo en Fotos y devuelve su identificador.
    func createAlbum(named rawName: String) async -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let box = ResultBox<String>()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                box.value = request.placeholderForCreatedAssetCollection.localIdentifier
            }
        } catch {
            errorMessage = "No se pudo crear el álbum. \(error.localizedDescription)"
            return nil
        }
        loadAlbums()
        if let id = box.value { assignRule(toNewAlbum: id, named: name) }
        return box.value
    }

    // MARK: - Configuración

    func completeSetup(generalID: String, quickIDs: [String], startDate: Date) {
        state.generalAlbumID = generalID
        state.quickAlbumIDs = quickIDs.filter { $0 != generalID }
        state.startDate = startDate
        if state.changeToken == nil { saveCurrentToken() }
        persist()
        refresh()
    }

    func update(_ change: (inout SavedState) -> Void) {
        change(&state)
        // Leer `state` dentro del closure mientras se modifica cierra la app (acceso simultáneo).
        let generalID = state.generalAlbumID
        state.quickAlbumIDs.removeAll { $0 == generalID }
        persist()
        buildQueue()
        learn()
    }

    /// Vuelve a mostrar las fotos que saltaste (las que ya están en General no vuelven).
    func resetReviewed() {
        undoStack.removeAll()
        update { $0.reviewedIDs.removeAll() }
    }

    // MARK: - Sugerencias con IA (todo en el iPhone)

    /// A dónde mandaría la IA esta foto. nil mientras la mira o si las sugerencias están apagadas.
    func suggestion(for asset: PHAsset) -> Suggestion? {
        guard state.suggestionsEnabled, let analysis = analyses[asset.localIdentifier] else { return nil }
        let generalID = state.generalAlbumID
        let emptied = emptiedAlbumIDs
        var albumIDs: [String] = []
        var reasons: [String] = []
        func usable(_ id: String?) -> String? {
            guard let id, id != generalID, !emptied.contains(id), collections[id] != nil else { return nil }
            return id
        }
        func add(_ id: String?, because reason: String) {
            guard let id = usable(id) else { return }
            if !albumIDs.contains(id) { albumIDs.append(id) }
            if !reasons.contains(reason) { reasons.append(reason) }
        }

        // Reglas
        var toGeneral = true
        switch analysis.kind {
        case .screenshot:
            toGeneral = state.screenshotsToGeneral
            reasons.append("Captura de pantalla")
            add(state.screenshotAlbumID, because: "Captura de pantalla")
        case .camera:
            add(state.cameraAlbumID, because: "Foto de cámara")
        case .other:
            break
        }
        // Un perro en una captura (un meme, por ejemplo) no es tu mascota.
        if let animal = analysis.animal, analysis.kind != .screenshot {
            add(state.animalAlbumID, because: "Parece \(animal)")
        }

        // Lo aprendido: la mitad o más de las fotos más parecidas están en ese álbum.
        for (id, share) in analysis.lookalikes.sorted(by: { $0.value > $1.value }) where share >= 0.5 {
            guard let id = usable(id), !albumIDs.contains(id), let title = album(withID: id)?.title else { continue }
            add(id, because: "Se parece a tus fotos de \(title)")
        }

        // General: las fotos de cámara y los animales siempre van. Para lo demás (WhatsApp, descargas…)
        // aprende tu costumbre: si casi nunca las mandas ahí, o si las parecidas no están ahí.
        if analysis.kind == .other && analysis.animal == nil {
            let stat = state.generalStats[analysis.kind.rawValue] ?? GeneralStat()
            if stat.total >= 5, stat.skipped * 4 >= stat.total * 3 {
                toGeneral = false
                reasons.append("Sueles no mandar estas a General")
            } else if let generalID, analysis.compared >= 8, (analysis.lookalikes[generalID] ?? 0) <= 0.2 {
                toGeneral = false
                reasons.append("Las parecidas no están en General")
            }
        }
        return Suggestion(toGeneral: toGeneral, albumIDs: albumIDs, reasons: reasons)
    }

    /// Aprende de las fotos que ya tienes en tus álbumes. La primera vez tarda un poco; después usa lo guardado.
    func learn(again: Bool = false) {
        guard state.suggestionsEnabled, phase == .ready, learnTask == nil, again || !learnedOnce else { return }
        learnedOnce = true
        let emptied = emptiedAlbumIDs
        let albumIDs = albums.map(\.id).filter { !emptied.contains($0) }
        let pending = Set(queue.map(\.localIdentifier))
        learningProgress = 0
        learnTask = Task {
            let count = await brain.learn(albumIDs: albumIDs, excluding: pending) { done, total in
                Task { @MainActor in
                    guard self.learningProgress != nil else { return }
                    self.learningProgress = Double(done) / Double(max(total, 1))
                }
            }
            learnedCount = count
            learningProgress = nil
            learnTask = nil
            // Con lo aprendido cambian las sugerencias: vuelve a mirar las próximas fotos.
            brainGeneration += 1
            freshIDs.removeAll()
            analyzeUpcoming()
        }
    }

    /// Mira por adelantado las próximas fotos para que la sugerencia ya esté al llegar.
    private func analyzeUpcoming() {
        guard state.suggestionsEnabled else { return }
        for asset in queue.prefix(3) {
            let id = asset.localIdentifier
            guard !freshIDs.contains(id), !analyzing.contains(id) else { continue }
            analyzing.insert(id)
            let generation = brainGeneration
            Task {
                let result = await brain.analyze(assetID: id)
                analyzing.remove(id)
                guard let result else { return }
                analyses[id] = result
                if generation == brainGeneration {
                    freshIDs.insert(id)
                } else {
                    analyzeUpcoming()  // terminó de aprender mientras la miraba: otra vez
                }
            }
        }
    }

    // MARK: Reglas según el nombre del álbum

    private static func words(in title: String) -> [String] {
        title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
    }

    private static func titleMatches(_ title: String, prefixes: [String], exact: [String] = []) -> Bool {
        words(in: title).contains { word in exact.contains(word) || prefixes.contains { word.hasPrefix($0) } }
    }

    /// La primera vez busca álbumes como "Mascotas", "Cámara" o "Capturas" para las reglas.
    private func setUpRulesIfNeeded() {
        guard !state.rulesInitialized else { return }
        state.rulesInitialized = true
        for album in albums { assignRule(toNewAlbum: album.id, named: album.title, save: false) }
        persist()
    }

    /// Si el nombre del álbum lo dice y esa regla está vacía, la usa.
    private func assignRule(toNewAlbum id: String, named title: String, save: Bool = true) {
        guard id != state.generalAlbumID, !emptiedAlbumIDs.contains(id) else { return }
        if state.screenshotAlbumID == nil,
           Self.titleMatches(title, prefixes: ["captura", "screenshot", "pantallazo"]) {
            state.screenshotAlbumID = id
        } else if state.animalAlbumID == nil,
                  Self.titleMatches(title, prefixes: ["mascot", "perr", "gato", "gatit", "michi", "animal"],
                                    exact: ["pet", "pets", "dog", "dogs", "cat", "cats"]) {
            state.animalAlbumID = id
        } else if state.cameraAlbumID == nil, Self.titleMatches(title, prefixes: ["camara", "camera"]) {
            state.cameraAlbumID = id
        } else {
            return
        }
        if save { persist() }
    }
}
