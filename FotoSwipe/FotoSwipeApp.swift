import SwiftUI

@main
struct FotoSwipeApp: App {
    @State private var store = PhotoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(PhotoStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch store.phase {
            case .needsPermission: PermissionView()
            case .denied: AccessProblemView(limited: false)
            case .limited: AccessProblemView(limited: true)
            case .needsSetup: SetupView()
            case .ready: SwipeView()
            }
        }
        // Cada vez que vuelves a la app busca fotos nuevas.
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            if newPhase == .active { store.refresh() }
        }
        .alert("Algo salió mal", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

enum Palette {
    static let yes = Color(red: 0.20, green: 0.78, blue: 0.45)
    static let no = Color(red: 0.96, green: 0.30, blue: 0.36)
    static let undo = Color(red: 1.00, green: 0.62, blue: 0.10)
}

func fotosText(_ n: Int) -> String {
    n == 1 ? "1 foto" : "\(n) fotos"
}
