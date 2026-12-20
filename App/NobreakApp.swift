import SwiftUI
import UIKit
import UserNotifications

@main
struct NobreakApp: App {
    @UIApplicationDelegateAdaptor(Delegado.self) private var delegado
    @State private var nobreak = Nobreak.shared

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environment(nobreak)
                .preferredColorScheme(.dark)
                .tint(Tema.acento)
        }
    }
}

struct RaizView: View {
    @Environment(Nobreak.self) private var nobreak
    @Environment(\.scenePhase) private var fase
    @State private var aba = 0

    var body: some View {
        TabView(selection: $aba) {
            Tab("Painel", systemImage: "bolt.batteryblock", value: 0) {
                PainelView(aba: $aba)
            }
            Tab("Gráfico", systemImage: "chart.xyaxis.line", value: 1) {
                GraficoView()
            }
            Tab("Eventos", systemImage: "list.bullet.rectangle", value: 2) {
                EventosView()
            }
            Tab("Log", systemImage: "doc.text.magnifyingglass", value: 4) {
                LogView()
            }
            Tab("Ajustes", systemImage: "gearshape", value: 3) {
                AjustesView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // o toque no aviso do Bark abre nobreak://
        .onOpenURL { _ in aba = 0 }
        .onChange(of: nobreak.pedeAba) { _, nova in
            guard let nova else { return }
            aba = nova
            nobreak.pedeAba = nil
        }
        .task(id: fase) {
            nobreak.fase(fase == .active)
            guard fase == .active else { return }
            await nobreak.cicloInternet()
        }
        .aviso(Binding(get: { nobreak.aviso }, set: { nobreak.aviso = $0 }))
    }
}

/// Avisos locais: mostra também com o app aberto; o toque abre o app.
final class Delegado: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Avisos.pedePermissao()
        // a Atividade ao Vivo: o código de início e as atividades que o push do Worker começa (o iOS
        // abre o app em segundo plano para isso; sem tela, a cena não roda, então começa aqui)
        MainActor.assumeIsolated { AtividadeAoVivo.shared.comeca() }
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    // toque num aviso do app: abre a lista de eventos
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await MainActor.run { Nobreak.shared.pedeAba = 2 }
    }
}
