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
        .safeAreaInset(edge: .top, spacing: 0) { FaixaAtualizacao() }
        // o toque num aviso do Bark abre nobreak:// (se for o de versão nova, nobreak://atualizar)
        .onOpenURL { url in if !Atualizacao.shared.abriu(url) { aba = 0 } }
        .onAppear { ligarAtualizacao() }
        .onChange(of: fase) { _, nova in Atualizacao.shared.faseMudou(nova) }
        // initial: o toque num aviso com o app fechado pede a aba antes de esta tela existir
        .onChange(of: nobreak.pedeAba, initial: true) { _, nova in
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

    /// Nada aqui precisa terminar antes de o app se fechar. O que muda: fechado, ele não ouve o Bluetooth.
    private func ligarAtualizacao() {
        Atualizacao.shared.avisar = { Nobreak.shared.aviso = $0 }
        Atualizacao.shared.lembrete = "Depois abra o Nobreak de novo, para ele voltar a ouvir o Bluetooth."
        Task { await Atualizacao.shared.procurar() }
    }
}

/// Os avisos (o push do Worker e a reserva pelo Bluetooth): mostra também com o app aberto; o toque abre o app.
final class Delegado: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Avisos.pedePermissao()
        application.registerForRemoteNotifications()       // 1.6: o código do push, para os avisos do Worker
        // a Atividade ao Vivo: o código de início e as atividades que o push do Worker começa (o iOS
        // abre o app em segundo plano para isso; sem tela, a cena não roda, então começa aqui)
        MainActor.assumeIsolated { AtividadeAoVivo.shared.comeca() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { AvisosPush.shared.recebeuCodigo(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        MainActor.assumeIsolated { AvisosPush.shared.naoDeu(error) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    // o toque: no de versão nova, pede a instalação; no de sem notícia, o Painel; nos outros, a lista de eventos
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let url = (response.notification.request.content.userInfo["url"] as? String).flatMap { URL(string: $0) }
        await MainActor.run {
            if let url, Atualizacao.shared.abriu(url) { return }
            Nobreak.shared.pedeAba = url?.host == "painel" ? 0 : 2
        }
    }
}
