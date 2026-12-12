import SwiftUI

/// Lista de tus álbumes para elegir uno (álbum general) o varios (álbumes rápidos).
struct AlbumPickerList: View {
    let title: String
    @Binding var selection: [String]
    var allowsMultiple: Bool
    var excluded: String? = nil
    var footer: String? = nil

    @Environment(PhotoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showingNewAlbum = false

    var body: some View {
        List {
            Section {
                ForEach(store.albums.filter { $0.id != excluded }) { album in
                    Button {
                        select(album.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.title)
                                    .foregroundStyle(Color.primary)
                                if let count = album.count {
                                    Text(fotosText(count))
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }
                            }
                            Spacer()
                            if selection.contains(album.id) {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
            } footer: {
                if let footer { Text(footer) }
            }
        }
        .overlay {
            if store.albums.isEmpty {
                ContentUnavailableView("No tienes álbumes", systemImage: "rectangle.stack",
                                       description: Text("Crea uno con el botón +."))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingNewAlbum = true
                } label: {
                    Label("Nuevo álbum", systemImage: "plus")
                }
            }
        }
        .newAlbumAlert(isPresented: $showingNewAlbum) { select($0) }
    }

    private func select(_ id: String) {
        if allowsMultiple {
            if let index = selection.firstIndex(of: id) {
                selection.remove(at: index)
            } else {
                selection.append(id)
            }
        } else {
            selection = [id]
            dismiss()
        }
    }
}

/// Hoja para marcar álbumes que no están entre los botones rápidos.
struct MoreAlbumsSheet: View {
    @Binding var selection: Set<String>
    let membership: Set<String>

    @Environment(PhotoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showingNewAlbum = false
    @State private var query = ""

    private var shownAlbums: [Album] {
        let all = store.albumsByUsage
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? all : all.filter { $0.title.localizedStandardContains(text) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shownAlbums) { album in
                        let already = membership.contains(album.id)
                        Button {
                            toggle(album.id)
                        } label: {
                            HStack {
                                Text(album.title).foregroundStyle(Color.primary)
                                Spacer()
                                if already {
                                    Text("Ya está").foregroundStyle(Color.secondary)
                                } else if selection.contains(album.id) {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .disabled(already)
                    }
                } footer: {
                    Text("La foto se guarda en los álbumes marcados cuando la deslizas. A la derecha también va a tu álbum general.")
                }
            }
            .overlay {
                if shownAlbums.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Buscar álbum")
            .navigationTitle("Más álbumes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingNewAlbum = true
                    } label: {
                        Label("Nuevo álbum", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .newAlbumAlert(isPresented: $showingNewAlbum) { selection.insert($0) }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
}

private struct NewAlbumAlert: ViewModifier {
    @Binding var isPresented: Bool
    let onCreated: (String) -> Void

    @Environment(PhotoStore.self) private var store
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("Nuevo álbum", isPresented: $isPresented) {
            TextField("Nombre del álbum", text: $name)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
            Button("Crear") {
                let newName = name
                name = ""
                Task {
                    if let id = await store.createAlbum(named: newName) { onCreated(id) }
                }
            }
            Button("Cancelar", role: .cancel) { name = "" }
        } message: {
            Text("Se crea en tu app Fotos y se sincroniza con tu Mac.")
        }
    }
}

extension View {
    func newAlbumAlert(isPresented: Binding<Bool>, onCreated: @escaping (String) -> Void) -> some View {
        modifier(NewAlbumAlert(isPresented: isPresented, onCreated: onCreated))
    }
}
