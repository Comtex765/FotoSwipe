import Photos
import SwiftUI

/// Pantalla principal: la pila de fotos para deslizar.
struct SwipeView: View {
    @Environment(PhotoStore.self) private var store

    @State private var offset: CGSize = .zero
    @State private var selectedExtras: Set<String> = []
    /// Álbumes en los que ya está la foto de arriba.
    @State private var membership: Set<String> = []
    @State private var isFlying = false
    @State private var showSettings = false
    @State private var showMoreAlbums = false
    @State private var showGoogle = false
    @State private var swipeFeedback = 0
    /// Álbumes que marcó la IA (llevan ✨).
    @State private var aiPicked: Set<String> = []
    /// Tocaste los álbumes de esta foto: la IA ya no los cambia.
    @State private var touchedChips = false

    private let threshold: CGFloat = 110

    var body: some View {
        NavigationStack {
            Group {
                if let top = store.queue.first {
                    VStack(spacing: 14) {
                        if !store.state.googlePending.isEmpty {
                            googleBanner
                        } else if store.state.totalClassified < 10 {
                            Text("→ General   ·   ← Saltar   ·   toca la foto para verla completa")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        cardStack
                        if store.state.suggestionsEnabled {
                            suggestionBar(for: top)
                        }
                        albumChips(for: top)
                        actionButtons(for: top)
                    }
                    .padding(.bottom, 8)
                } else {
                    emptyState
                }
            }
            .navigationTitle(store.queue.isEmpty ? "FotoSwipe" : "\(store.queue.count) por clasificar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.refresh()
                    } label: {
                        Label("Buscar fotos nuevas", systemImage: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showGoogle) { GooglePhotosView() }
            .sheet(isPresented: $showMoreAlbums) {
                MoreAlbumsSheet(selection: $selectedExtras, membership: membership)
            }
            .task(id: "\(store.queue.first?.localIdentifier ?? "")#\(store.libraryVersion)") {
                if let top = store.queue.first {
                    membership = store.albumIDsContaining(top)
                } else {
                    membership = []
                }
            }
            .onChange(of: suggestionKey, initial: true) { applySuggestion() }
            .onChange(of: showMoreAlbums) { _, isOpen in
                if isOpen { touchedChips = true }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: swipeFeedback)
        }
    }

    // MARK: - Tarjetas

    private var progress: CGFloat {
        max(-1, min(1, offset.width / threshold))
    }

    private var cardStack: some View {
        let visible = Array(store.queue.prefix(3).enumerated())
        return ZStack {
            ForEach(visible.reversed(), id: \.element.localIdentifier) { index, asset in
                let isTop = index == 0
                CardView(asset: asset, manager: store.imageManager,
                         progress: isTop ? progress : 0,
                         rightLabel: rightLabel, leftLabel: leftLabel)
                    .scaleEffect(isTop ? 1 : 1 - CGFloat(index) * 0.05)
                    .offset(y: isTop ? 0 : CGFloat(index) * 14)
                    .offset(isTop ? offset : .zero)
                    .rotationEffect(.degrees(isTop ? Double(offset.width / 18) : 0))
                    .allowsHitTesting(isTop)
                    .gesture(drag, including: isTop ? .all : .none)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isFlying else { return }
                offset = value.translation
            }
            .onEnded { value in
                guard !isFlying else { return }
                let dx = value.translation.width
                let flung = value.predictedEndTranslation.width
                if dx > threshold || flung > threshold * 2.5 {
                    swipe(toGeneral: true)
                } else if dx < -threshold || flung < -threshold * 2.5 {
                    swipe(toGeneral: false)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { offset = .zero }
                }
            }
    }

    private func swipe(toGeneral: Bool, extras chosen: Set<String>? = nil) {
        guard let asset = store.queue.first, !isFlying else { return }
        isFlying = true
        swipeFeedback += 1
        let extras = (chosen ?? selectedExtras).subtracting(membership)
        withAnimation(.easeOut(duration: 0.22)) {
            offset = CGSize(width: toGeneral ? 700 : -700, height: offset.height + 60)
        } completion: {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                store.classify(asset, toGeneral: toGeneral, extraAlbumIDs: extras)
                offset = .zero
                resetChips()
            }
            isFlying = false
        }
    }

    private var rightLabel: String {
        selectedExtras.isEmpty ? "GENERAL" : "GENERAL +\(selectedExtras.count)"
    }

    private var leftLabel: String {
        if selectedExtras.isEmpty { return "SALTAR" }
        if selectedExtras.count == 1, let name = store.album(withID: selectedExtras.first)?.title {
            return "SOLO \(name.uppercased())"
        }
        return "SOLO \(selectedExtras.count) ÁLBUMES"
    }

    // MARK: - Sugerencia con IA

    private var currentSuggestion: PhotoStore.Suggestion? {
        store.queue.first.flatMap { store.suggestion(for: $0) }
    }

    /// Cambia cuando llega otra foto o la IA cambia de idea.
    private var suggestionKey: String {
        let top = store.queue.first?.localIdentifier ?? ""
        guard let suggestion = currentSuggestion else { return top }
        return "\(top)|\(suggestion.toGeneral)|\(suggestion.albumIDs.joined(separator: ","))"
    }

    /// Marca los álbumes sugeridos, salvo que ya hayas tocado los botones de esta foto.
    private func applySuggestion() {
        guard !touchedChips else { return }
        guard store.state.autoSelectSuggestions, let suggestion = currentSuggestion else {
            selectedExtras.subtract(aiPicked)
            aiPicked = []
            return
        }
        // Sin restar los álbumes donde ya está: al deshacer, Fotos tarda un momento en sacarla
        // y la sugerencia se perdería. Los que ya la tienen se muestran como "ya está".
        let picks = Set(suggestion.albumIDs)
        selectedExtras = picks
        aiPicked = picks
    }

    private func resetChips() {
        selectedExtras = []
        aiPicked = []
        touchedChips = false
    }

    private func accept(_ suggestion: PhotoStore.Suggestion) {
        let extras = Set(suggestion.albumIDs)
        selectedExtras = extras
        swipe(toGeneral: suggestion.toGeneral, extras: extras)
    }

    private func suggestionTitle(_ suggestion: PhotoStore.Suggestion) -> String {
        let names = suggestion.albumIDs.compactMap { store.album(withID: $0)?.title }
        switch (suggestion.toGeneral, names.isEmpty) {
        case (true, true): return "General"
        case (true, false): return (["General"] + names).joined(separator: " + ")
        case (false, false): return "Solo " + names.joined(separator: " + ")
        case (false, true): return "Saltar (no va a General)"
        }
    }

    private func suggestionBar(for top: PHAsset) -> some View {
        Group {
            if let suggestion = store.suggestion(for: top) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(suggestionTitle(suggestion))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(suggestion.reasons.isEmpty ? "Como la mayoría de tus fotos"
                                                        : suggestion.reasons.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button("Aceptar") { accept(suggestion) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.glassProminent)
                        .disabled(isFlying)
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, minHeight: 50)
                .glassEffect(.regular, in: .capsule)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Sugerencia: \(suggestionTitle(suggestion))")
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    if let progress = store.learningProgress {
                        Text("Aprendiendo de tus álbumes… \(Int(progress * 100))%")
                    } else {
                        Text("Mirando la foto…")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 50)
            }
        }
        .frame(height: 50)
        .padding(.horizontal, 16)
        .animation(.snappy, value: suggestionKey)
    }

    // MARK: - Álbumes rápidos (los más usados primero; los sugeridos que no son botones, al principio)

    @ViewBuilder
    private func albumChips(for top: PHAsset) -> some View {
        let suggested = store.suggestion(for: top)?.albumIDs ?? []
        let quick = store.quickAlbums
        let extra = suggested.filter { id in !quick.contains { $0.id == id } }.compactMap { store.album(withID: $0) }
        let albums = extra + quick
        if albums.isEmpty {
            Button("Agrega botones para tus otros álbumes") { showSettings = true }
                .buttonStyle(.glass)
                .font(.footnote)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(albums) { album in
                            chip(for: album, suggested: suggested.contains(album.id))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: selectedExtras)
        }
    }

    private func chip(for album: Album, suggested: Bool) -> some View {
        let already = membership.contains(album.id)
        let isOn = already || selectedExtras.contains(album.id)
        let icon = if already {
            "checkmark.circle.fill"
        } else if suggested && (isOn == aiPicked.contains(album.id)) {
            "sparkles"
        } else {
            isOn ? "checkmark.circle.fill" : "plus.circle"
        }
        return Button {
            touchedChips = true
            if selectedExtras.contains(album.id) {
                selectedExtras.remove(album.id)
            } else {
                selectedExtras.insert(album.id)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(album.title).lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                         in: .capsule)
            .opacity(already ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .disabled(already)
        .accessibilityValue(already ? "Ya está en este álbum"
                            : [isOn ? "Marcado" : "", suggested ? "Sugerido" : ""].filter { !$0.isEmpty }
                                .joined(separator: ", "))
    }

    // MARK: - Botones

    private func actionButtons(for top: PHAsset) -> some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 16) {
                GlassCircleButton(systemImage: "trash", size: 50, tint: .secondary, label: "Borrar") {
                    Task { await store.delete(top) }
                }
                GlassCircleButton(systemImage: "xmark", size: 68, tint: Palette.no, label: "Saltar") {
                    swipe(toGeneral: false)
                }
                GlassCircleButton(systemImage: "arrow.uturn.backward", size: 50, tint: Palette.undo,
                                  label: "Deshacer") {
                    undo()
                }
                .disabled(!store.canUndo)
                GlassCircleButton(systemImage: "checkmark", size: 68, tint: Palette.yes, label: "Mandar a General") {
                    swipe(toGeneral: true)
                }
                GlassCircleButton(systemImage: "rectangle.stack.badge.plus", size: 50, tint: .accentColor,
                                  label: "Más álbumes") {
                    showMoreAlbums = true
                }
            }
        }
        .disabled(isFlying)
    }

    private func undo() {
        resetChips()
        offset = .zero
        store.undo()
    }

    // MARK: - Sin fotos

    private var emptyState: some View {
        ContentUnavailableView {
            Label("¡Todo clasificado!", systemImage: "checkmark.seal.fill")
        } description: {
            if store.sessionClassified > 0 {
                Text("Clasificaste \(fotosText(store.sessionClassified)). Cuando lleguen fotos nuevas aparecerán aquí.")
            } else {
                Text("No hay fotos nuevas por ahora. Cuando lleguen aparecerán aquí.")
            }
        } actions: {
            Button("Buscar fotos nuevas") { store.refresh() }
                .buttonStyle(.glassProminent)
            if store.canUndo {
                Button("Deshacer la última") { undo() }
                    .buttonStyle(.glass)
            }
            if !store.state.googlePending.isEmpty {
                googleBanner
            }
        }
    }

    // MARK: - Pendientes en Google Fotos

    /// Aparece cuando borraste fotos aquí que siguen en Google Fotos.
    private var googleBanner: some View {
        let count = store.state.googlePending.count
        return Button {
            showGoogle = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash").foregroundStyle(Palette.no)
                Text(count == 1 ? "1 foto por borrar en Google Fotos" : "\(count) fotos por borrar en Google Fotos")
                    .foregroundStyle(Color.primary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.secondary)
            }
            .font(.footnote.weight(.semibold))
        }
        .buttonStyle(.glass)
    }
}

/// Botón redondo de vidrio líquido.
private struct GlassCircleButton: View {
    let systemImage: String
    var size: CGFloat = 56
    var tint: Color
    let label: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(tint)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
