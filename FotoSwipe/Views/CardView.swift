import Photos
import SwiftUI

/// Muestra una foto de la fototeca. Primero aparece una versión rápida y luego la buena.
struct AssetImageView: View {
    let asset: PHAsset
    let manager: PHImageManager
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: asset.localIdentifier) {
            let stream = manager.imageStream(for: asset, targetSize: PhotoStore.cardImageSize,
                                             contentMode: .aspectFill, options: PhotoStore.imageOptions)
            for await newImage in stream {
                image = newImage
            }
        }
    }
}

/// Una tarjeta de la pila.
struct CardView: View {
    let asset: PHAsset
    let manager: PHImageManager
    /// De -1 (todo a la izquierda) a 1 (todo a la derecha).
    var progress: CGFloat = 0
    var rightLabel = "GENERAL"
    var leftLabel = "SALTAR"

    @State private var showWhole = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Color.black
                AssetImageView(asset: asset, manager: manager, contentMode: showWhole ? .fit : .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                details
                    .padding(14)
            }
            .overlay(alignment: .topLeading) {
                Stamp(text: rightLabel, color: Palette.yes)
                    .rotationEffect(.degrees(-12))
                    .padding(22)
                    .opacity(Double(max(0, progress)))
            }
            .overlay(alignment: .topTrailing) {
                Stamp(text: leftLabel, color: Palette.no)
                    .rotationEffect(.degrees(12))
                    .padding(22)
                    .opacity(Double(max(0, -progress)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { showWhole.toggle() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Desliza a la derecha para General o a la izquierda para saltar")
    }

    /// Fecha y tipo de foto en una cápsula de vidrio sobre la imagen.
    private var details: some View {
        HStack(spacing: 8) {
            if asset.mediaType == .video {
                Label(asset.durationText, systemImage: "video.fill")
            }
            if asset.isScreenshot {
                Image(systemName: "camera.viewfinder")
                    .accessibilityLabel("Captura de pantalla")
            }
            if let date = asset.creationDate {
                Text(date.formatted(date: .abbreviated, time: .shortened))
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
    }

    private var accessibilityText: String {
        let kind = asset.mediaType == .video ? "Video" : "Foto"
        guard let date = asset.creationDate else { return kind }
        return "\(kind) del \(date.formatted(date: .long, time: .shortened))"
    }
}

/// Sello "GENERAL" / "SALTAR" que aparece al arrastrar.
private struct Stamp: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.title2.weight(.heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .glassEffect(.regular.tint(color.opacity(0.18)), in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(color, lineWidth: 3))
            .frame(maxWidth: 230, alignment: .leading)
    }
}
