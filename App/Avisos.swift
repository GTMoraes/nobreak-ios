import Foundation
import UIKit
import UserNotifications

/// Quem avisa é o Worker: os urgentes pelo Bark, que toca no silencioso, e os outros pelo push do próprio Nobreak
/// (AvisosPush). Aqui fica a reserva para quando a internet cai junto: perto do nobreak o evento chega pelo Bluetooth, e o
/// app avisa se o Worker não souber dele em 20 s.
enum Avisos {
    static func pedePermissao() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private static let espera: TimeInterval = 20

    /// O aviso de queda que ainda está esperando.
    @MainActor private static var queda: String?

    /// Evento que acabou de chegar pelo Bluetooth (o iOS acorda o app também em segundo plano).
    @MainActor static func reserva(_ e: Evento, instancia: UInt32) {
        guard e.urgente || e.gruposPush.allSatisfy(\.ligado) else { return }
        let c = UNMutableNotificationContent()
        c.title = e.titulo
        c.body = e.detalhe
        c.sound = .default
        c.threadIdentifier = "nobreak"
        let id = "evento-\(e.id)"       // o mesmo do push do Worker: se os dois chegarem, fica um só na tela
        let centro = UNUserNotificationCenter.current()
        guard let k = Chaveiro.chave else {
            // sem a chave o app não fala com o Worker: avisa já
            centro.add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
            return
        }
        // fica marcado para daqui a 20 s, mesmo que o iOS suspenda o app; se o Worker já tiver o evento, sai da fila
        centro.add(UNNotificationRequest(identifier: id, content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: espera, repeats: false)))
        if e.tipo == 2 { queda = id }
        Task { @MainActor in
            let tarefa = UIApplication.shared.beginBackgroundTask(withName: "nobreak-reserva", expirationHandler: nil)
            defer { UIApplication.shared.endBackgroundTask(tarefa) }
            // o ESP manda o evento na hora e, se falhar, de novo em 10 s. Em segundo plano o iOS dá ~30 s ao todo
            let fim = Date().addingTimeInterval(13)
            repeat {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if e.tipo == 2, queda != id { return }
                if (try? await Internet.temEvento(e.id, instancia: instancia, chave: k)) == true {
                    centro.removePendingNotificationRequests(withIdentifiers: [id])
                    return
                }
            } while Date() < fim
        }
    }

    /// A Atividade ao Vivo da queda apareceu: a reserva não precisa sair.
    @MainActor static func cancelaQueda() {
        guard let id = queda else { return }
        queda = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    static func permitidos() async -> Bool? {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        switch s.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return nil
        }
    }
}
