import CoreGraphics
import CoreML
import Foundation
import ImageIO
import os
import Photos
import UIKit
import Vision

/// Qué tipo de foto es, según sus datos (no lo que se ve en ella).
enum PhotoKind: String, Codable, Sendable {
    case screenshot, camera, other
}

/// Lo que la IA del iPhone ve en una foto. Todo se calcula en el teléfono, sin internet.
struct PhotoAnalysis: Sendable {
    var kind: PhotoKind
    /// "un perro", "un gato", "un ave"... si hay un animal.
    var animal: String?
    /// Álbumes cuyas fotos se parecen a esta: qué parte de las fotos más parecidas está en cada uno (0 a 1).
    var lookalikes: [String: Double]
    /// Con cuántas fotos parecidas se comparó (0 si todavía no aprendió de tus álbumes).
    var compared: Int
}

/// Mira las fotos con Vision y aprende de tus álbumes comparando "huellas" de cada imagen.
/// Una huella resume cómo se ve una foto; dos fotos de tu perro tienen huellas cercanas.
actor PhotoBrain {
    private struct Sample {
        let id: String
        let print: VNFeaturePrintObservation
        var albums: Set<String>
    }

    private let manager = PHImageManager.default()
    private let log = Logger(subsystem: "fotoswipe", category: "ia")

    /// Fotos de tus álbumes ya "vistas", con los álbumes donde están.
    private var pool: [Sample] = []
    /// Huellas guardadas en disco para no recalcularlas cada vez.
    private var prints: [String: VNFeaturePrintObservation] = [:]
    private var printsLoaded = false
    private var unsavedPrints = 0

    private static let thumbnailSide: CGFloat = 360
    private static let neighbors = 10

    // MARK: - Aprender de tus álbumes

    /// Toma las fotos más recientes de cada álbum (y de tu fototeca) y calcula sus huellas.
    /// Devuelve cuántas fotos aprendió.
    func learn(albumIDs: [String], excluding pending: Set<String>, perAlbum: Int = 40, recent: Int = 80,
               progress: @escaping @Sendable (Int, Int) -> Void) async -> Int {
        loadPrintsIfNeeded()
        let collections = allObjects(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: albumIDs,
                                                                             options: nil))
        let newestFirst = [NSSortDescriptor(key: "creationDate", ascending: false)]

        // Qué fotos hay en cada álbum, y una muestra de las más recientes.
        var members: [String: Set<String>] = [:]
        var sampleIDs: [String] = []
        for collection in collections {
            var ids = Set<String>()
            PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                ids.insert(asset.localIdentifier)
            }
            members[collection.localIdentifier] = ids
            let options = PHFetchOptions()
            options.sortDescriptors = newestFirst
            options.fetchLimit = perAlbum
            PHAsset.fetchAssets(in: collection, options: options).enumerateObjects { asset, _, _ in
                sampleIDs.append(asset.localIdentifier)
            }
        }
        // Fotos recientes de la fototeca: enseñan qué NO va a cada álbum (por ejemplo, capturas fuera de General).
        let recentOptions = PHFetchOptions()
        recentOptions.sortDescriptors = newestFirst
        recentOptions.fetchLimit = recent + pending.count
        PHAsset.fetchAssets(with: recentOptions).enumerateObjects { asset, _, _ in
            sampleIDs.append(asset.localIdentifier)
        }

        var seen = Set<String>()
        let unique = sampleIDs.filter { !pending.contains($0) && seen.insert($0).inserted }
        let assets = allObjects(PHAsset.fetchAssets(withLocalIdentifiers: unique, options: nil))

        var newPool: [Sample] = []
        for (index, asset) in assets.enumerated() {
            let id = asset.localIdentifier
            var print = prints[id]
            if print == nil, let image = await image(for: asset, network: false) {
                print = runVision(on: image, full: false).print
                if let print {
                    prints[id] = print
                    unsavedPrints += 1
                }
            }
            if let print {
                let albums = Set(members.compactMap { $0.value.contains(id) ? $0.key : nil })
                newPool.append(Sample(id: id, print: print, albums: albums))
            }
            if index % 10 == 9 || index == assets.count - 1 { progress(index + 1, assets.count) }
        }
        pool = newPool
        savePrints()
        log.notice("Aprendió de \(newPool.count, privacy: .public) fotos de \(collections.count, privacy: .public) álbumes")
        return newPool.count
    }

    /// Después de clasificar: la foto pasa a ser un ejemplo más.
    func remember(assetID: String, albums: Set<String>) {
        guard let print = prints[assetID] else { return }
        pool.removeAll { $0.id == assetID }
        pool.append(Sample(id: assetID, print: print, albums: albums))
        if unsavedPrints >= 10 { savePrints() }
    }

    /// Al deshacer: se olvida la decisión.
    func forget(assetID: String) {
        pool.removeAll { $0.id == assetID }
    }

    // MARK: - Mirar una foto

    func analyze(assetID: String) async -> PhotoAnalysis? {
        loadPrintsIfNeeded()
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
            return nil
        }
        let kind = await kind(of: asset)
        guard let image = await image(for: asset, network: true) else {
            return PhotoAnalysis(kind: kind, animal: nil, lookalikes: [:], compared: 0)
        }
        let vision = runVision(on: image, full: true)
        if let print = vision.print, prints[assetID] == nil {
            prints[assetID] = print
            unsavedPrints += 1
        }
        let similar = vision.print.map { similarAlbums(to: $0, excluding: assetID) } ?? ([:], 0)
        log.notice("\(kind.rawValue, privacy: .public) · animal: \(vision.animal ?? "-", privacy: .public) · \(vision.labels.joined(separator: ", "), privacy: .public) · parecidas: \(similar.0.description, privacy: .public)")
        return PhotoAnalysis(kind: kind, animal: vision.animal, lookalikes: similar.0, compared: similar.1)
    }

    /// Busca las fotos de tus álbumes más parecidas y cuenta en qué álbumes están.
    private func similarAlbums(to print: VNFeaturePrintObservation,
                               excluding id: String) -> ([String: Double], Int) {
        guard pool.count >= 20 else { return ([:], 0) }
        var distances: [(Float, Set<String>)] = []
        distances.reserveCapacity(pool.count)
        for sample in pool where sample.id != id {
            var distance: Float = 0
            if (try? print.computeDistance(&distance, to: sample.print)) != nil {
                distances.append((distance, sample.albums))
            }
        }
        let nearest = distances.sorted { $0.0 < $1.0 }.prefix(Self.neighbors)
        guard !nearest.isEmpty else { return ([:], 0) }
        var votes: [String: Int] = [:]
        for (_, albums) in nearest {
            for album in albums { votes[album, default: 0] += 1 }
        }
        return (votes.mapValues { Double($0) / Double(nearest.count) }, nearest.count)
    }

    // MARK: - Tipo de foto

    private func kind(of asset: PHAsset) async -> PhotoKind {
        if asset.mediaSubtypes.contains(.photoScreenshot) { return .screenshot }
        return await isCameraPhoto(asset) ? .camera : .other
    }

    /// Las fotos de cámara traen la marca y el lente en sus datos (EXIF).
    /// Las de WhatsApp, descargas y capturas no.
    private func isCameraPhoto(_ asset: PHAsset) async -> Bool {
        guard asset.mediaType == .image else { return asset.location != nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .original
        options.deliveryMode = .highQualityFormat
        let data: Data? = await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            manager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                once.resume(data)
            }
        }
        guard let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            // El original está solo en iCloud: si tiene ubicación, casi seguro es de cámara.
            return asset.location != nil
        }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let make = (tiff?[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let lens = exif?[kCGImagePropertyExifLensModel] as? String
        return !make.isEmpty || lens != nil
    }

    // MARK: - Vision

    private struct VisionResult {
        var print: VNFeaturePrintObservation?
        var animal: String?
        var labels: [String] = []
    }

    private static let specificAnimals: [String: String] = [
        "dog": "un perro", "puppy": "un perro", "canine": "un perro",
        "cat": "un gato", "kitten": "un gato", "feline": "un gato",
        "bird": "un ave", "parrot": "un ave", "owl": "un ave", "penguin": "un ave", "eagle": "un ave",
        "rabbit": "un conejo", "hamster": "un hámster", "guinea_pig": "un cuyo", "rodent": "un roedor",
        "horse": "un caballo", "fish": "un pez", "turtle": "una tortuga", "reptile": "un reptil",
        "zebra": "una cebra", "cow": "una vaca", "sheep": "una oveja",
    ]
    /// Insectos y arañas no van a Mascotas (un cactus a veces parece "hormiga" al 44 %).
    private static let bugs: Set<String> = ["arthropods", "insect", "ant", "bee", "spider", "butterfly"]

    private func runVision(on image: CGImage, full: Bool) -> VisionResult {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        var result = VisionResult()

        let printRequest = VNGenerateImageFeaturePrintRequest()
        useAvailableHardware(printRequest)
        do {
            try handler.perform([printRequest])
            result.print = printRequest.results?.first
        } catch {
            log.error("Huella: \(error.localizedDescription, privacy: .public)")
        }
        guard full else { return result }

        let animals = VNRecognizeAnimalsRequest()
        useAvailableHardware(animals)
        if (try? handler.perform([animals])) != nil {
            for observation in animals.results ?? [] {
                guard let label = observation.labels.first, label.confidence >= 0.5 else { continue }
                result.animal = label.identifier.lowercased() == "cat" ? "un gato" : "un perro"
                break
            }
        }

        let classify = VNClassifyImageRequest()
        useAvailableHardware(classify)
        do {
            try handler.perform([classify])
            let observations = (classify.results ?? []).filter { $0.confidence >= 0.1 }
            result.labels = observations.prefix(6).map { "\($0.identifier) \(Int($0.confidence * 100))%" }
            // "animal" es la categoría madre: en la Mac un águila o una cebra dan 88–98 %.
            let confidence = { (label: String) in observations.first { $0.identifier == label }?.confidence ?? 0 }
            let animal = max(confidence("animal"), confidence("mammal"))
            let bug = Self.bugs.map(confidence).max() ?? 0
            if result.animal == nil, animal >= 0.5, bug < animal - 0.1 {
                let specific = observations.first { $0.confidence >= 0.3 && Self.specificAnimals[$0.identifier] != nil }
                result.animal = specific.flatMap { Self.specificAnimals[$0.identifier] } ?? "un animal"
            }
        } catch {
            log.error("Clasificar: \(error.localizedDescription, privacy: .public)")
        }
        return result
    }

    /// El simulador de la Mac no tiene motor neuronal: ahí Vision tiene que usar el procesador
    /// (y aun así sus resultados no sirven; las pruebas de la IA se hacen en el iPhone o en la Mac).
    /// En el iPhone no cambia nada.
    private func useAvailableHardware(_ request: VNRequest) {
        #if targetEnvironment(simulator)
        guard let stages = try? request.supportedComputeStageDevices else { return }
        for (stage, devices) in stages {
            let cpu = devices.first { device in
                if case .cpu = device { return true }
                return false
            }
            if let cpu { request.setComputeDevice(cpu, for: stage) }
        }
        #endif
    }

    // MARK: - Imágenes

    private func image(for asset: PHAsset, network: Bool) async -> CGImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = network
        var best: UIImage?
        let side = Self.thumbnailSide
        for await image in manager.imageStream(for: asset, targetSize: CGSize(width: side, height: side),
                                               contentMode: .aspectFit, options: options) {
            best = image
        }
        return best?.cgImage
    }

    // MARK: - Huellas en disco

    private static var printsURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("huellas.plist")
    }

    private func loadPrintsIfNeeded() {
        guard !printsLoaded else { return }
        printsLoaded = true
        guard let data = try? Data(contentsOf: Self.printsURL),
              let archived = try? PropertyListDecoder().decode([String: Data].self, from: data) else { return }
        let revision = VNGenerateImageFeaturePrintRequest.currentRevision
        for (id, blob) in archived {
            if let print = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: blob),
               print.requestRevision == revision {
                prints[id] = print
            }
        }
    }

    private func savePrints() {
        unsavedPrints = 0
        // Solo se guardan las huellas que todavía sirven (las de la muestra actual).
        let keep = Set(pool.map(\.id))
        var archived: [String: Data] = [:]
        for (id, print) in prints where keep.contains(id) {
            archived[id] = try? NSKeyedArchiver.archivedData(withRootObject: print, requiringSecureCoding: true)
        }
        do {
            try FileManager.default.createDirectory(at: Self.printsURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try PropertyListEncoder().encode(archived).write(to: Self.printsURL, options: .atomic)
        } catch {
            log.error("No se pudieron guardar las huellas: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Evita reanudar dos veces una espera si Fotos llama más de una vez.
private final class ResumeOnce<T>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, Never>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<T, Never>) { self.continuation = continuation }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
