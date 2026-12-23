import CryptoKit
import Foundation
import Observation
import UIKit

/// Os avisos que não são urgentes chegam pelo push do próprio Nobreak (1.6), com o app fechado e de qualquer lugar. Quem
/// manda é o Worker; aqui o app conta a ele o código deste iPhone, o que você desligou em Ajustes e a build instalada.
///
/// Os urgentes (Evento.urgente) tocam pelo Bark: tocar com o iPhone no silencioso a Apple só libera para app com uma
/// autorização especial. Sem push (app da AltStore, avisos bloqueados no iPhone), o Worker manda tudo pelo Bark.
@MainActor
@Observable
final class AvisosPush {
    static let shared = AvisosPush()

    /// O código que a Apple deu a este app neste iPhone; nil = ainda não chegou.
    private(set) var codigo: String?
    /// A Apple não dá o código: o app não foi instalado pelo link assinado.
    private(set) var semPush = false
    /// O iPhone deixa o Nobreak avisar? nil = ainda não conferiu.
    private(set) var permitido: Bool?
    /// O Worker já manda os avisos por aqui.
    private(set) var pronto = UserDefaults.standard.bool(forKey: "pushPronto")
    private(set) var erro: String?

    @ObservationIgnored private var fila: Task<Void, Never>?

    private init() {}

    var situacao: String {
        if semPush { return "Sem push: este app não foi instalado pelo link assinado. Vêm pelo Bark" }
        if permitido == false { return "Bloqueados no iPhone (Ajustes › Notificações › Nobreak). Vêm pelo Bark" }
        if let erro { return erro }
        if codigo == nil || permitido == nil { return "Verificando…" }
        return pronto ? "Prontos: chegam por aqui" : "Faltam os segredos APNS_ no Worker. Vêm pelo Bark"
    }

    // MARK: a resposta da Apple (Delegado)

    func recebeuCodigo(_ d: Data) {
        codigo = d.hex
        semPush = false
        confere()
    }

    func naoDeu(_ e: Error) {
        // 3000: o app não tem a permissão do push na assinatura
        if (e as NSError).code == 3000 { semPush = true } else { erro = e.localizedDescription }
    }

    // MARK: o registro no Worker

    /// Na abertura, ao voltar para a tela, com chave nova e quando você mexe em Ajustes. Um de cada vez, na ordem: vale
    /// sempre o estado do último.
    func confere() {
        let antes = fila
        fila = Task { [weak self] in
            await antes?.value
            await self?.confereAgora()
        }
    }

    private func confereAgora() async {
        permitido = await Avisos.permitidos() ?? false
        guard codigo != nil, Chaveiro.chave != nil else { return }
        // só o que mudou, e uma vez por dia
        let d = UserDefaults.standard
        if d.string(forKey: "pushRegistro") == marca,
           let em = d.object(forKey: "pushRegistroEm") as? Date, abs(em.timeIntervalSinceNow) < 86400 { return }
        await registra()
    }

    /// `teste`: "app" (um push para este iPhone) ou "bark" (como tocam os urgentes).
    @discardableResult
    private func registra(teste: String? = nil) async -> [String: Any]? {
        guard let k = Chaveiro.chave else { return nil }
        let m = marca
        var j = dados
        if let teste { j["teste"] = teste }
        let tarefa = UIApplication.shared.beginBackgroundTask(withName: "nobreak-push", expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(tarefa) }
        do {
            let r = try await Internet.registraAviso(j, chave: k)
            erro = nil
            pronto = (r["pronto"] as? Bool) ?? false
            let d = UserDefaults.standard
            d.set(pronto, forKey: "pushPronto")
            d.set(m, forKey: "pushRegistro")
            d.set(Date(), forKey: "pushRegistroEm")
            return r
        } catch {
            erro = Internet.traduz(error)
            return nil
        }
    }

    private var dados: [String: Any] {
        let i = Bundle.main.infoDictionary
        var j: [String: Any] = [
            "inst": AtividadeAoVivo.instalacao, "permitido": permitido == true,
            "desligados": GrupoPush.allCases.filter { !$0.ligado }.map(\.rawValue),
            "build": Int(i?["CFBundleVersion"] as? String ?? "") ?? 0,
            "versao": i?["CFBundleShortVersionString"] as? String ?? "?",
        ]
        if let codigo { j["codigo"] = codigo }
        #if LINK_ASSINADO
        // de onde o Worker confere que saiu versão nova (o endereço secreto que o build pôs no app)
        if let u = Atualizacao.endereco?.absoluteString { j["url"] = u }
        #endif
        return j
    }

    /// Muda quando o Worker precisa saber de novo: os dados, o endereço dele ou a chave.
    private var marca: String {
        let j = (try? JSONSerialization.data(withJSONObject: dados, options: .sortedKeys)) ?? Data()
        return Data(SHA256.hash(data: j + Data((Pref.endereco + (Chaveiro.chaveHex ?? "")).utf8))).hex
    }

    // MARK: testes (Ajustes)

    func testarApp() async -> String {
        permitido = await Avisos.permitidos() ?? false
        if semPush || permitido == false { return situacao + "." }
        return await testa("app", "A Apple aceitou: o aviso aparece em alguns segundos.")
    }

    func testarUrgentes() async -> String {
        await testa("bark", "O Bark aceitou: ele toca em alguns segundos, mesmo com o iPhone no silencioso.")
    }

    private func testa(_ qual: String, _ certo: String) async -> String {
        guard let r = await registra(teste: qual) else { return erro ?? "O Worker não respondeu." }
        let t = r["teste"] as? [String: Any]
        let cod = (t?["cod"] as? NSNumber)?.intValue ?? 0
        if cod == 200 { return certo }
        let m = t?["motivo"] as? String ?? ""
        return "O teste não saiu: " + (m.isEmpty ? "resposta \(cod)" : m) + "."
    }
}
