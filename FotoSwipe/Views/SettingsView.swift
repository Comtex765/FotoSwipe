import SwiftUI

struct SettingsView: View {
    @Environment(PhotoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AlbumPickerList(title: "Álbum general", selection: generalBinding, allowsMultiple: false,
                                        footer: "El álbum que muestran tus widgets en la Mac.")
                    } label: {
                        LabeledContent("General  →", value: store.generalAlbum?.title ?? "—")
                    }
                    NavigationLink {
                        AlbumPickerList(title: "Álbumes rápidos", selection: binding(\.quickAlbumIDs),
                                        allowsMultiple: true, excluded: store.state.generalAlbumID,
                                        footer: "Aparecen como botones en el orden en que los marques.")
                    } label: {
                        LabeledContent("Botones rápidos", value: "\(store.quickAlbums.count)")
                    }
                    NavigationLink {
                        AlbumPickerList(title: "Vaciar al clasificar", selection: emptiedBinding,
                                        allowsMultiple: true, excluded: store.state.generalAlbumID,
                                        footer: "Cuando clasificas una foto que está en uno de estos álbumes, se saca de ahí. La foto no se borra.")
                    } label: {
                        LabeledContent("Vaciar al clasificar", value: emptiedSummary)
                    }
                } header: {
                    Text("Álbumes")
                } footer: {
                    Text("Vaciar al clasificar: por ejemplo WhatsApp. Al mandar a General (o a otro álbum) una foto que guardó WhatsApp, sale de su álbum. Si saltas la foto, no se toca.")
                }

                Section {
                    Toggle(isOn: binding(\.suggestionsEnabled)) {
                        Label("Sugerir a dónde va", systemImage: "sparkles")
                    }
                    if store.state.suggestionsEnabled {
                        Toggle("Marcar solos los álbumes sugeridos", isOn: binding(\.autoSelectSuggestions))
                        rulePicker("Animales", systemImage: "pawprint.fill", rule: \.animalAlbumID)
                        rulePicker("Fotos de cámara", systemImage: "camera.fill", rule: \.cameraAlbumID)
                        rulePicker("Capturas de pantalla", systemImage: "camera.viewfinder",
                                   rule: \.screenshotAlbumID)
                        Toggle("Capturas también a General", isOn: binding(\.screenshotsToGeneral))
                        if let progress = store.learningProgress {
                            LabeledContent("Aprendiendo de tus álbumes") {
                                ProgressView(value: progress).frame(width: 100)
                            }
                        } else {
                            LabeledContent("Aprendió de", value: fotosText(store.learnedCount))
                        }
                        Button("Volver a aprender de mis álbumes") { store.learn(again: true) }
                            .disabled(store.learningProgress != nil)
                    }
                } header: {
                    Text("Sugerencias con IA")
                } footer: {
                    Text("Todo se analiza en tu iPhone con la IA de Apple, sin internet. Además de estas reglas, aprende de las fotos que ya tienes en cada álbum y de lo que vas clasificando. Fotos ya junta todas tus capturas en su colección Capturas de pantalla; elige un álbum aquí solo si quieres otro aparte.")
                }

                Section {
                    DatePicker("Desde", selection: startBinding, in: ...Date.now, displayedComponents: .date)
                    Toggle("Incluir videos", isOn: binding(\.includeVideos))
                    Toggle("Ocultar capturas de pantalla", isOn: binding(\.hideScreenshots))
                } header: {
                    Text("Qué fotos aparecen")
                } footer: {
                    Text("También aparecen las fotos que llegan a tu iPhone aunque tengan fecha más vieja, por ejemplo por AirDrop.")
                }

                Section {
                    Toggle("Anotar las que borro", isOn: binding(\.noteGoogleDeletes))
                } header: {
                    Text("Google Fotos")
                } footer: {
                    Text("Al borrar con 🗑, la foto queda en la lista \"Borrar en Google Fotos\" para que la borres también ahí. Apágalo si tu copia de Google Fotos es semanal: lo que borras antes de que se suba nunca llega a Google.")
                }

                Section("Números") {
                    LabeledContent("Pendientes", value: "\(store.queue.count)")
                    LabeledContent("Clasificadas en esta sesión", value: "\(store.sessionClassified)")
                    LabeledContent("Clasificadas en total", value: "\(store.state.totalClassified)")
                }

                Section {
                    Button("Volver a mostrar las fotos saltadas", role: .destructive) {
                        confirmReset = true
                    }
                } footer: {
                    Text("Vuelven a la pila las fotos que no mandaste a tu álbum general.")
                }

                Section("Cómo se usa") {
                    Label("Derecha: va a tu álbum general", systemImage: "arrow.right.circle.fill")
                    Label("Izquierda: no va a General", systemImage: "arrow.left.circle.fill")
                    Label("Toca un álbum antes de deslizar para guardarla también ahí", systemImage: "hand.tap.fill")
                    Label("✨ La IA marca los álbumes que sugiere; Aceptar la manda ahí", systemImage: "sparkles")
                    Label("Toca la foto para verla completa", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("Deshacer devuelve la última foto y la saca de los álbumes", systemImage: "arrow.uturn.backward.circle.fill")
                    Label("Borrar la quita del iPhone y de iCloud, no de Google Fotos", systemImage: "trash.circle.fill")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .confirmationDialog("¿Volver a mostrar las fotos saltadas?", isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("Volver a mostrar", role: .destructive) { store.resetReviewed() }
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<SavedState, T>) -> Binding<T> {
        Binding(
            get: { store.state[keyPath: keyPath] },
            set: { value in store.update { $0[keyPath: keyPath] = value } }
        )
    }

    /// Elegir a qué álbum va una regla (o ninguno).
    private func rulePicker(_ title: String, systemImage: String,
                            rule: WritableKeyPath<SavedState, String?>) -> some View {
        let emptied = store.emptiedAlbumIDs
        let options = store.albums.filter { $0.id != store.state.generalAlbumID && !emptied.contains($0.id) }
        return Picker(selection: ruleBinding(rule)) {
            Text("Ninguno").tag(String?.none)
            ForEach(options) { album in
                Text(album.title).tag(Optional(album.id))
            }
        } label: {
            Label(title, systemImage: systemImage)
        }
        .pickerStyle(.navigationLink)
    }

    private func ruleBinding(_ rule: WritableKeyPath<SavedState, String?>) -> Binding<String?> {
        Binding(
            // Si borraste el álbum en Fotos, se muestra "Ninguno".
            get: { store.album(withID: store.state[keyPath: rule])?.id },
            set: { id in store.update { $0[keyPath: rule] = id } }
        )
    }

    private var generalBinding: Binding<[String]> {
        Binding(
            get: { store.state.generalAlbumID.map { [$0] } ?? [] },
            set: { ids in
                if let id = ids.last { store.update { $0.generalAlbumID = id } }
            }
        )
    }

    private var emptiedSummary: String {
        store.state.emptyAlbumTitles.isEmpty ? "Ninguno" : store.state.emptyAlbumTitles.joined(separator: ", ")
    }

    /// Se elige por álbum, pero se guarda por nombre (WhatsApp vuelve a crear su álbum si lo borras).
    private var emptiedBinding: Binding<[String]> {
        Binding(
            get: { Array(store.emptiedAlbumIDs) },
            set: { ids in
                // Conserva los nombres de álbumes que ahora no existen, para cuando vuelvan a aparecer.
                var titles = store.state.emptyAlbumTitles.filter { title in
                    !store.albums.contains { PhotoStore.sameName($0.title, title) }
                }
                for title in ids.compactMap({ store.album(withID: $0)?.title })
                where !titles.contains(where: { PhotoStore.sameName($0, title) }) {
                    titles.append(title)
                }
                store.update { $0.emptyAlbumTitles = titles }
            }
        )
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { store.state.startDate ?? .now },
            set: { date in store.update { $0.startDate = Calendar.current.startOfDay(for: date) } }
        )
    }
}
