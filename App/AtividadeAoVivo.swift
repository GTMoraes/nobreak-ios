import ActivityKit
import Foundation
import Observation
import UIKit

/// A Atividade ao Vivo da queda de energia (tela de bloqueio e Ilha Dinâmica).
///
/// Quem liga é o Worker (nobreak.frx9.com): na queda ele manda pela Apple (APNs) o push que começa a
/// atividade mesmo com o app fechado e longe de casa (push-to-start). O iOS acorda o app, que manda ao
/// Worker o código da atividade; com ele o Worker atualiza a bateria, a autonomia e o consumo e, quando
/// a energia volta, encerra com o resumo. Perto do nobreak o app também atualiza pelo Bluetooth. Com o
/// app aberto numa queda sem internet, o próprio app começa a atividade.
///
/// Precisa do app instalado pelo link assinado (conta paga, com push). O da AltStore não recebe push:
/// nele a atividade só aparece com o app aberto.
@MainActor
@Observable
final class AtividadeAoVivo {
    static let shared = AtividadeAoVivo()

    // MARK: o que a tela de Ajustes mostra

    /// Começar sozinha na queda (o Worker só manda o push se estiver ligada).
    private(set) var ligada: Bool = UserDefaults.standard.object(forKey: "laLigada") as? Bool ?? true
    /// Minutos que ela fica na tela depois que a energia volta.
    private(set) var someMin: Int = UserDefaults.standard.object(forKey: "laSome") as? Int ?? 5

    func mudaLigada(_ v: Bool) {
        ligada = v
        UserDefaults.standard.set(v, forKey: "laLigada")
        Task { await registra() }
    }

    func mudaSome(_ v: Int) {
        someMin = v
        UserDefaults.standard.set(v, forKey: "laSome")
        Task { await registra() }
    }

    /// O iOS deu o código de início: o app tem push (instalado pelo link assinado).
    private(set) var temPush = false
    /// Já esperou o código de início (sem ele em 8 s, o app não tem push).
    private(set) var verificou = false
    private(set) var ultimoOk: Date? = UserDefaults.standard.object(forKey: "laOk") as? Date
    private(set) var erro: String?
    private(set) var rodando = false
    /// O que o Worker diz (GET /estado e a resposta do registro): aparelhos, último envio à Apple.
    var statusWorker: [String: Any]?

    var permitidaNoSistema: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Push pronto: o aviso de queda do próprio app espera a atividade (sem aviso em dobro).
    var pushPronto: Bool { temPush && ligada && permitidaNoSistema && ultimoOk != nil }

    var situacao: String {
        if !permitidaNoSistema { return "Desligadas no iPhone: Ajustes › Nobreak › Atividades ao Vivo" }
        if !verificou && !temPush { return "Verificando…" }
        if !temPush { return "Sem push: este app não foi instalado pelo link assinado" }
        if let e = erro { return e }
        if ultimoOk == nil { return "Ainda não falou com o Worker" }
        return ligada ? "Pronta: o Worker liga sozinho na queda" : "Desligada"
    }

    /// O Bluetooth precisa do estado em segundo plano (atualizar a atividade perto do nobreak).
    @ObservationIgnored var aoMudarRodando: ((Bool) -> Void)?

    // MARK: por dentro

    @ObservationIgnored private var activity: Activity<NobreakAtributos>?
    @ObservationIgnored private var tokenInicio: String?
    @ObservationIgnored private var tokenAtividade: String?
    @ObservationIgnored private var tarefas: [Task<Void, Never>] = []
    @ObservationIgnored private var tarefaToken: Task<Void, Never>?
    @ObservationIgnored private var tarefaEstado: Task<Void, Never>?
    @ObservationIgnored private var comecou = false
    @ObservationIgnored private var appAtivo = false
    @ObservationIgnored private var ultimoLocal: NobreakAtributos.ContentState?
    @ObservationIgnored private var ultimoLocalEm = Date.distantPast
    @ObservationIgnored private var ancoraFim: Date?
    /// Quando o app viu a queda: com push pronto, espera o do Worker antes de começar uma.
    @ObservationIgnored private var viuQuedaEm: Date?
    /// A pessoa tirou a atividade da tela nesta queda: não volta sozinha até a próxima.
    @ObservationIgnored private var dispensadaNaQueda = false

    private static let validade: TimeInterval = 150
    private static let esperaPush: TimeInterval = 25
    private static let intervaloLocal: TimeInterval = 15

    private init() {}

    /// Um número desta instalação do app (o Worker guarda um registro por aparelho).
    static var instalacao: String {
        if let s = UserDefaults.standard.string(forKey: "laInst") { return s }
        let s = UUID().uuidString.lowercased()
        UserDefaults.standard.set(s, forKey: "laInst")
        return s
    }

    // MARK: ciclo de vida

    /// Na abertura do app (também quando o iOS acorda o app em segundo plano pelo push).
    func comeca() {
        guard !comecou else { return }
        comecou = true
        // o código de início (push-to-start): muda de vez em quando; o Worker sempre fica com o último
        tarefas.append(Task { [weak self] in
            for await d in Activity<NobreakAtributos>.pushToStartTokenUpdates {
                guard let self else { return }
                let h = d.hex
                self.temPush = true
                if h != self.tokenInicio {
                    self.tokenInicio = h
                    await self.registra()
                }
            }
        })
        // as atividades novas: a que o push do Worker começou, ou a que o app pediu
        tarefas.append(Task { [weak self] in
            for await a in Activity<NobreakAtributos>.activityUpdates {
                self?.adota(a)
            }
        })
        // sem o código em 8 s, o app não tem push (AltStore)
        tarefas.append(Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            self?.verificou = true
        })
        // a que já estava na tela (app reaberto)
        for a in Activity<NobreakAtributos>.activities where Self.viva(a) {
            adota(a)
        }
    }

    func appFicouAtivo(_ ativo: Bool) {
        appAtivo = ativo
        guard ativo else { return }
        verificaSeAcabou()
        // de tempos em tempos o Worker ouve de novo (se a pessoa mexeu nos Ajustes do iPhone, por exemplo)
        if let ok = ultimoOk, Date().timeIntervalSince(ok) < 6 * 3600 { return }
        Task { await registra() }
    }

    // MARK: dados do nobreak (Bluetooth, ou o Worker com o app aberto)

    func recebeu(_ e: EstadoNobreak) {
        verificaSeAcabou()
        guard e.temLeitura else { return }
        if e.naBateria {
            let desde = Date().addingTimeInterval(-Double(e.naBateriaS))
            if viuQuedaEm == nil { viuQuedaEm = Date() }
            if let a = activity {
                if a.content.state.fase != NobreakAtributos.voltou {
                    atualiza(a, monta(e, desde: desde))
                }
            } else if appAtivo, ligada, permitidaNoSistema, !dispensadaNaQueda, podeComecar(e) {
                inicia(monta(e, desde: desde))
            }
        } else {
            viuQuedaEm = nil
            ancoraFim = nil
            dispensadaNaQueda = false
            if let a = activity, a.content.state.fase == NobreakAtributos.naBateria {
                let s = a.content.state
                termina(a, segundos: Int(Date().timeIntervalSince(s.desde)), bateria: e.bateriaPct ?? s.bateria)
            }
        }
    }

    /// Evento que chegou na hora pelo Bluetooth (também com o app em segundo plano).
    func eventoAoVivo(_ ev: Evento) {
        verificaSeAcabou()
        if ev.tipo == 3, let a = activity, a.content.state.fase == NobreakAtributos.naBateria {
            // a volta: motivo = % da bateria + 1 (firmware 1.0.4)
            termina(a, segundos: ev.duracao, bateria: ev.motivo > 0 ? Int(ev.motivo) - 1 : a.content.state.bateria)
        }
    }

    // MARK: ações dos Ajustes

    /// Pede ao Worker uma atividade de teste pelo push (some sozinha em ~1 min).
    func testar() async -> String {
        guard permitidaNoSistema else {
            return "As Atividades ao Vivo estão desligadas para o Nobreak: Ajustes do iPhone › Nobreak."
        }
        guard temPush else {
            return "Este app não recebe push (instalado pela AltStore?). Instale pelo link assinado."
        }
        guard let r = await registra(teste: true) else { return erro ?? "O Worker não respondeu." }
        if let t = r["teste"] as? [String: Any] {
            let cod = (t["cod"] as? NSNumber)?.intValue ?? 0
            if cod == 200 {
                return "A Apple aceitou: a atividade de teste aparece em alguns segundos (bloqueie a tela para ver) e some sozinha em ~1 min."
            }
            let m = t["motivo"] as? String ?? ""
            return "A Apple recusou o teste (\(cod)\(m.isEmpty ? "" : ": " + m)). Confira os segredos APNS_ no Worker."
        }
        return (r["erro"] as? String) ?? "O Worker não mandou o teste: falta configurar o push nele (APNS_P8, APNS_KEY_ID, APNS_TEAM_ID)."
    }

    func encerrarAgora() {
        guard let a = activity else { return }
        dispensadaNaQueda = true
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: interno

    private static func viva(_ a: Activity<NobreakAtributos>) -> Bool {
        a.activityState == .active || a.activityState == .stale
    }

    private func podeComecar(_ e: EstadoNobreak) -> Bool {
        // sem push, começa já; com push, dá tempo ao Worker (o push traz a atividade sozinho)
        guard pushPronto else { return true }
        if e.naBateriaS > 90 { return true }
        guard let v = viuQuedaEm else { return false }
        return Date().timeIntervalSince(v) > Self.esperaPush
    }

    private func adota(_ a: Activity<NobreakAtributos>) {
        guard Self.viva(a) else { return }
        if let atual = activity, atual.id != a.id {
            // duas na tela (o app começou uma e o push trouxe outra): fica só a nova
            Task { await atual.end(nil, dismissalPolicy: .immediate) }
        }
        activity = a
        rodando = true
        aoMudarRodando?(true)
        Avisos.cancelaQuedaAdiada()
        tokenAtividade = nil
        tarefaToken?.cancel()
        tarefaToken = Task { [weak self] in
            for await d in a.pushTokenUpdates {
                guard let self, !Task.isCancelled else { return }
                let h = d.hex
                guard h != self.tokenAtividade else { continue }
                self.tokenAtividade = h
                await self.registra(atividade: h)
            }
        }
        tarefaEstado?.cancel()
        tarefaEstado = Task { [weak self] in
            for await st in a.activityStateUpdates {
                guard let self, !Task.isCancelled else { return }
                if st == .dismissed { self.dispensadaNaQueda = true }
                if st == .ended || st == .dismissed {
                    await self.acabou(a)
                    return
                }
            }
        }
        // a de teste some sozinha (o Worker também encerra, no minuto seguinte)
        if a.content.state.fase == NobreakAtributos.teste {
            Task {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func acabou(_ a: Activity<NobreakAtributos>) async {
        guard activity?.id == a.id else { return }
        let token = tokenAtividade
        activity = nil
        tokenAtividade = nil
        ultimoLocal = nil
        rodando = false
        tarefaToken?.cancel()
        tarefaToken = nil
        aoMudarRodando?(false)
        if let t = token { await registra(fim: t) }
    }

    private func verificaSeAcabou() {
        guard let a = activity, !Self.viva(a) else { return }
        if a.activityState == .dismissed { dispensadaNaQueda = true }
        Task { await acabou(a) }
    }

    private func inicia(_ s: NobreakAtributos.ContentState) {
        let c = ActivityContent(state: s, staleDate: Date().addingTimeInterval(Self.validade))
        let atr = NobreakAtributos(nome: "Nobreak")
        do {
            // com código de push (o Worker atualiza de longe); se o iOS recusar (app sem push), sem ele
            let a: Activity<NobreakAtributos>
            if let x = try? Activity.request(attributes: atr, content: c, pushType: .token) {
                a = x
            } else {
                a = try Activity.request(attributes: atr, content: c, pushType: nil)
            }
            ultimoLocal = s
            ultimoLocalEm = Date()
            adota(a)
        } catch {
            erro = "O iOS não deixou começar: \(error.localizedDescription)"
        }
    }

    private func atualiza(_ a: Activity<NobreakAtributos>, _ s: NobreakAtributos.ContentState) {
        let agora = Date()
        if let u = ultimoLocal {
            let mudou = s.bateria != u.bateria || s.nivel != u.nivel || s.fim != u.fim || s.fase != u.fase
            guard mudou || agora.timeIntervalSince(ultimoLocalEm) >= Self.intervaloLocal else { return }
        }
        ultimoLocal = s
        ultimoLocalEm = agora
        Task { await a.update(ActivityContent(state: s, staleDate: agora.addingTimeInterval(Self.validade))) }
    }

    /// A energia voltou: mostra o resumo e sai da tela N minutos depois (o próprio iOS tira).
    private func termina(_ a: Activity<NobreakAtributos>, segundos: Int, bateria: Int?) {
        var s = a.content.state
        let agora = Date()
        s.fase = NobreakAtributos.voltou
        s.bateria = bateria
        s.autonomia = nil
        s.fim = nil
        s.nivel = 0
        s.semNoticia = nil
        s.resumo = FmtLA.resumo(segundos: max(0, segundos), bateria: bateria)
        s.atualizado = agora
        ultimoLocal = s
        ultimoLocalEm = agora
        let ate = agora.addingTimeInterval(Double(someMin) * 60)
        Task { await a.end(ActivityContent(state: s, staleDate: nil), dismissalPolicy: .after(ate)) }
    }

    private func monta(_ e: EstadoNobreak, desde: Date) -> NobreakAtributos.ContentState {
        let agora = Date()
        // previsão do fim ancorada: só muda quando erra por mais de 3 min (senão a hora fica pulando)
        var fim: Date?
        if let m = e.autonomiaMin {
            let novo = agora.addingTimeInterval(Double(m) * 60)
            if let a = ancoraFim, abs(novo.timeIntervalSince(a)) <= max(180, Double(m) * 6) {
                fim = a
            } else {
                ancoraFim = novo
                fim = novo
            }
        } else {
            ancoraFim = nil
        }
        var w = e.cargaW
        var ate = false
        if e.cargaCega, let b = e.cargaBase, let w100 = e.w100 {
            w = Int((Double(b) + Double(EstadoNobreak.cargaCegaPct * w100) / 100).rounded())
            ate = true
        }
        let aviso = Nobreak.shared.ajustes?.avisoBat ?? 20
        var nivel = 0
        if e.bateriaBaixa { nivel = 2 } else if let p = e.bateriaPct, p <= aviso { nivel = 1 }
        return NobreakAtributos.ContentState(
            fase: NobreakAtributos.naBateria, desde: desde, bateria: e.bateriaPct, autonomia: e.autonomiaMin,
            fim: fim, consumo: w, consumoAte: ate ? true : nil, nivel: nivel, resumo: nil, semNoticia: nil,
            atualizado: agora)
    }

    private var versao: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    /// Conta ao Worker (assinado com a chave): o código de início, a atividade da vez, o fim, os ajustes.
    @discardableResult
    func registra(atividade: String? = nil, fim: String? = nil, teste: Bool = false) async -> [String: Any]? {
        guard let k = Chaveiro.chave else {
            erro = "Falta a chave do nobreak (Ajustes › Chave)."
            return nil
        }
        var j: [String: Any] = [
            "inst": Self.instalacao, "ligada": ligada, "some": someMin,
            "habilitada": permitidaNoSistema, "frequente": ActivityAuthorizationInfo().frequentPushesEnabled,
            "versao": versao,
        ]
        if let t = tokenInicio { j["inicio"] = t }
        if let a = atividade { j["atividade"] = a }
        if let f = fim { j["fim"] = f }
        if teste { j["teste"] = true }
        // o iOS pode ter acordado o app só para isto: garante tempo para o pedido terminar
        let tarefa = UIApplication.shared.beginBackgroundTask(withName: "nobreak-la", expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(tarefa) }
        do {
            let r = try await Internet.registraLA(j, chave: k)
            erro = nil
            ultimoOk = Date()
            UserDefaults.standard.set(ultimoOk, forKey: "laOk")
            if let s = r["la"] as? [String: Any] { statusWorker = s }
            return r
        } catch {
            erro = Internet.traduz(error)
            return nil
        }
    }
}
