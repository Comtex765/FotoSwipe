import SwiftUI

/// Primera configuración: álbum general, álbumes rápidos y desde cuándo clasificar.
struct SetupView: View {
    enum StartChoice: String, CaseIterable, Identifiable {
        case today = "Desde hoy"
        case week = "Últimos 7 días"
        case month = "Últimos 30 días"
        case custom = "Elegir fecha"
        var id: Self { self }
    }

    @Environment(PhotoStore.self) private var store
    @State private var general: [String] = []
    @State private var quick: [String] = []
    @State private var start: StartChoice = .week
    @State private var customDate = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "hand.draw.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.tint)
                        Text("Configura tus álbumes")
                            .font(.title3.bold())
                        Text("Desliza a la derecha para mandar una foto a tu álbum general, el de los widgets. Tus otros álbumes aparecen como botones debajo de cada foto.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    NavigationLink {
                        AlbumPickerList(title: "Álbum general", selection: $general, allowsMultiple: false,
                                        footer: "Elige el álbum que muestran tus widgets en la Mac.")
                    } label: {
                        LabeledContent("Álbum general") {
                            Text(store.album(withID: general.first)?.title ?? "Elegir…")
                        }
                    }
                } header: {
                    Text("Deslizar a la derecha →")
                } footer: {
                    Text("El álbum que muestran tus widgets en la Mac.")
                }

                Section {
                    NavigationLink {
                        AlbumPickerList(title: "Álbumes rápidos", selection: $quick, allowsMultiple: true,
                                        excluded: general.first,
                                        footer: "Aparecen como botones en el orden en que los marques.")
                    } label: {
                        LabeledContent("Álbumes rápidos") {
                            Text(quickSummary).lineLimit(1)
                        }
                    }
                } header: {
                    Text("Botones debajo de cada foto")
                } footer: {
                    Text("Por ejemplo: tus mascotas, fotos de cámara, viajes…")
                }

                Section {
                    Picker("Empezar con", selection: $start) {
                        ForEach(StartChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if start == .custom {
                        DatePicker("Desde", selection: $customDate, in: ...Date.now, displayedComponents: .date)
                    }
                } header: {
                    Text("¿Qué fotos clasificar?")
                } footer: {
                    Text("Después, cada foto nueva que llegue a tu iPhone aparecerá sola en la pila. Las que ya están en tu álbum general no aparecen.")
                }
            }
            .navigationTitle("FotoSwipe")
            .safeAreaInset(edge: .bottom) {
                Button {
                    finish()
                } label: {
                    Text("Empezar")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(general.isEmpty)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .onAppear(perform: loadExisting)
        }
    }

    private var quickSummary: String {
        let names = quick.filter { $0 != general.first }.compactMap { store.album(withID: $0)?.title }
        return names.isEmpty ? "Ninguno" : names.joined(separator: ", ")
    }

    /// Si ya habías configurado algo (por ejemplo, borraste el álbum general), se conserva.
    private func loadExisting() {
        guard !didLoad else { return }
        didLoad = true
        if let id = store.state.generalAlbumID { general = [id] }
        quick = store.state.quickAlbumIDs
        if let date = store.state.startDate {
            start = .custom
            customDate = date
        }
    }

    private func finish() {
        guard let generalID = general.first else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let date: Date
        switch start {
        case .today: date = today
        case .week: date = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        case .month: date = calendar.date(byAdding: .day, value: -30, to: today) ?? today
        case .custom: date = calendar.startOfDay(for: customDate)
        }
        store.completeSetup(generalID: generalID, quickIDs: quick, startDate: date)
    }
}
