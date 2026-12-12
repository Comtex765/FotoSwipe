import SwiftUI

/// Fotos que borraste en FotoSwipe y que todavía están en Google Fotos.
struct GooglePhotosView: View {
    @Environment(PhotoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmClear = false

    /// La más reciente arriba.
    private var items: [GooglePendingPhoto] { store.state.googlePending.reversed() }

    var body: some View {
        NavigationStack {
            List {
                if !items.isEmpty {
                    Section {
                        ForEach(items) { item in
                            row(for: item)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Ya la borré") { store.markDoneInGooglePhotos([item.id]) }
                                        .tint(Palette.yes)
                                }
                        }
                    } footer: {
                        Text("Las borraste del iPhone y de iCloud, pero siguen en Google Fotos. Abre Google Fotos, busca cada una por su fecha y bórrala. Después toca ✓ aquí. Si no la encuentras, no alcanzó a subirse: márcala igual.")
                    }
                }
            }
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("Nada pendiente", systemImage: "checkmark.circle",
                                           description: Text("Cuando borres una foto en FotoSwipe aparecerá aquí para que la borres también en Google Fotos."))
                }
            }
            .navigationTitle("Borrar en Google Fotos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if items.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Todas listas") { confirmClear = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .confirmationDialog("¿Ya las borraste todas en Google Fotos?", isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("Sí, vaciar la lista") { store.markDoneInGooglePhotos(Set(items.map(\.id))) }
            }
            .safeAreaInset(edge: .bottom) {
                if !items.isEmpty {
                    Button(action: openGooglePhotos) {
                        Label("Abrir Google Fotos", systemImage: "arrow.up.forward.app")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func row(for item: GooglePendingPhoto) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "Sin fecha")
                    .font(.body.weight(.semibold))
                Text(subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 8)
            Button {
                store.markDoneInGooglePhotos([item.id])
            } label: {
                Image(systemName: "checkmark")
                    .fontWeight(.bold)
                    .foregroundStyle(Palette.yes)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Ya la borré en Google Fotos")
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func thumbnail(for item: GooglePendingPhoto) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if let image = PendingThumbnails.image(for: item.id) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: item.isVideo ? "video" : "photo")
                    .font(.title2)
                    .foregroundStyle(Color.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill))
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(shape)
        .overlay(alignment: .bottomTrailing) {
            if item.isVideo {
                Image(systemName: "video.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(4)
                    .shadow(radius: 2)
            }
        }
    }

    private func subtitle(for item: GooglePendingPhoto) -> String {
        let deleted = "Borrada \(item.deletedAt.formatted(.relative(presentation: .named)))"
        guard item.isVideo else { return deleted }
        let total = Int(item.duration.rounded())
        return "Video \(total / 60):\(String(format: "%02d", total % 60)) · \(deleted)"
    }

    /// Abre la app de Google Fotos; si no está instalada, la web.
    private func openGooglePhotos() {
        guard let app = URL(string: "googlephotos://"),
              let web = URL(string: "https://photos.google.com") else { return }
        openURL(app) { accepted in
            if !accepted { openURL(web) }
        }
    }
}
