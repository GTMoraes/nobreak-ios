import Foundation
import UserNotifications

/// Avisos do próprio app (notificação local, sem push da Apple: funciona pelo AltStore).
/// Chegam pelo Bluetooth, com o app em segundo plano: o iOS acorda o app quando o ESP manda um evento.
/// Fora de casa, quem avisa é o Bark (pelo Worker).
enum Avisos {
    static var ligados: Bool {
        get { UserDefaults.standard.object(forKey: "avisos") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "avisos") }
    }

    static func pedePermissao() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// `adiarQueda` (1.3): com a Atividade ao Vivo por push pronta, o aviso de queda espera 20 s; se a
    /// atividade chegar antes (ela já avisa), este aviso é cancelado e não sai em dobro.
    static func avisa(_ e: Evento, adiarQueda: Bool = false) {
        guard ligados, e.grupo.ligado else { return }
        let c = UNMutableNotificationContent()
        c.title = e.titulo
        c.body = e.detalhe
        c.sound = .default
        c.threadIdentifier = "nobreak"
        c.userInfo = ["evento": Int(e.id)]
        let adia = adiarQueda && e.tipo == 2
        let r = UNNotificationRequest(identifier: adia ? idQuedaAdiada : "evento-\(e.id)", content: c,
                                      trigger: adia ? UNTimeIntervalNotificationTrigger(timeInterval: 20, repeats: false) : nil)
        UNUserNotificationCenter.current().add(r)
    }

    static let idQuedaAdiada = "queda-adiada"

    /// A Atividade ao Vivo chegou: o aviso de queda que estava esperando não sai.
    static func cancelaQuedaAdiada() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [idQuedaAdiada])
    }

    static func teste() {
        let c = UNMutableNotificationContent()
        c.title = "Teste de aviso"
        c.body = "Os avisos do app estão chegando."
        c.sound = .default
        c.threadIdentifier = "nobreak"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "teste", content: c, trigger: nil))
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
