import Foundation
import Observation

/// Pedido de "ver no log" (um evento da lista de Eventos): o dia e a hora, ou o texto da linha.
struct FocoLog: Equatable {
    let id = UUID()
    var data: Date?
    var texto: String?
}

/// O log do ESP no iPhone: guarda no banco (LogBanco) e sincroniza com a tela de Log aberta.
/// Perto do nobreak, primeiro pelo Bluetooth (o que ainda não subiu ao Worker; firmware 1.0.3); depois
/// do Worker, que tem a vida inteira (firmware 1.0.2 em diante).
@MainActor
@Observable
final class LogNobreak {
    static let shared = LogNobreak()

    var total = 0
    var sincronizando = false
    var progresso: String?
    var erroWorker: String?
    var avisoBle: String?
    var ultimaSync: Date?
    /// Muda a cada leva guardada: a tela recarrega.
    var versao = 0
    var foco: FocoLog?

    let banco = LogBanco()

    func atualizaTotal() async {
        total = await banco.total()
    }

    func sincroniza() async {
        guard !sincronizando else { return }
        sincronizando = true
        defer { sincronizando = false }
        let nb = Nobreak.shared
        if nb.conectadoPorBluetooth {
            if (nb.estado?.firmware ?? 0) >= 103 {
                await sincronizaBle(nb)
            } else {
                avisoBle = "O firmware da placa é anterior ao 1.0.3: pelo Bluetooth o app não lê o log (o Worker tem tudo)."
            }
        } else {
            avisoBle = nil
        }
        if let k = Chaveiro.chave {
            await sincronizaWorker(k)
        } else {
            erroWorker = "Falta a chave do nobreak no iPhone (Ajustes › Chave): sem ela, nada do Worker."
        }
        total = await banco.total()
        ultimaSync = Date()
        versao &+= 1
    }

    /// Apaga o log do iPhone e baixa tudo de novo do Worker.
    func recomeca() async {
        // espera a sincronização em curso acabar: ela gravaria o cursor velho depois de apagar
        while sincronizando { try? await Task.sleep(for: .milliseconds(200)) }
        sincronizando = true
        await banco.apagaTudo()
        total = 0
        versao &+= 1
        sincronizando = false
        await sincroniza()
    }

    // MARK: Bluetooth

    private func pedeBle(desde: UInt32, max: UInt16) async -> RespostaLogBle? {
        var dados = Data()
        dados.p32(desde)
        dados.p16(max)
        return await withCheckedContinuation { (c: CheckedContinuation<RespostaLogBle?, Never>) in
            MainActor.assumeIsolated {
                Nobreak.shared.enviaLivre(.log, dados, prazo: 30) { ok, _, d in
                    c.resume(returning: ok ? RespostaLogBle(d) : nil)
                }
            }
        }
    }

    private func sincronizaBle(_ nb: Nobreak) async {
        avisoBle = nil
        let guardada = UInt32(truncatingIfNeeded: await banco.meta("ble.instancia"))
        // de onde parou nesta placa; sem nada dela, só as 200 últimas (o resto vem do Worker)
        var desde = UInt32.max
        if guardada != 0 {
            let m = await banco.maiorNumero(instancia: guardada)
            if m > 0 { desde = m }
        }
        for _ in 0..<10 {
            guard nb.conectadoPorBluetooth else { return }
            guard let r = await pedeBle(desde: desde, max: 200) else {
                avisoBle = "O ESP não respondeu ao pedido do log pelo Bluetooth."
                return
            }
            guard r.ativo else {
                avisoBle = "A placa está sem o log permanente: falta gravar o firmware pela USB uma vez (gravar.bat)."
                return
            }
            await banco.salva("ble.instancia", Int64(r.instancia))
            if desde != UInt32.max, r.instancia != guardada {
                desde = UInt32.max  // outra placa (ou NVS apagado): começa pelas últimas
                continue
            }
            if !r.linhas.isEmpty {
                await banco.insere(r.linhas)
                versao &+= 1
            }
            guard r.linhas.count >= 200, let ultima = r.linhas.last?.numero, ultima < r.ultimo else { break }
            desde = ultima
        }
    }

    // MARK: Worker

    private func sincronizaWorker(_ k: Data) async {
        erroWorker = nil
        var cursor = await banco.meta("worker.n")
        for _ in 0..<500 {
            do {
                let p = try await Internet.log(chave: k, depois: cursor, limite: 1000)
                if !p.linhas.isEmpty {
                    await banco.insere(p.linhas)
                    versao &+= 1
                }
                cursor = p.proximo
                await banco.salva("worker.n", cursor)
                if p.fim { break }
                total = await banco.total()
                progresso = "Baixando o log do Worker: \(Fmt.inteiro(total)) linhas"
            } catch {
                if !Task.isCancelled { erroWorker = Internet.traduz(error) }
                break
            }
        }
        progresso = nil
    }
}
