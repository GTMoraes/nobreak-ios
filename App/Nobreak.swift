import CoreBluetooth
import Foundation
import Observation

enum Origem: Equatable {
    case nenhuma, bluetooth, internet
}

struct RedeVista: Identifiable, Equatable {
    var id: String { nome }
    let nome: String
    let rssi: Int
    let canal: Int
    let aberta: Bool
}

/// O estado do app: o que veio do nobreak (pelo Bluetooth ou pelo Worker), os eventos e o histórico
/// guardados no iPhone, e os comandos (um de cada vez pelo Bluetooth, na ordem).
@MainActor
@Observable
final class Nobreak {
    static let shared = Nobreak()

    // MARK: o que as telas mostram

    var estado: EstadoNobreak?
    var origem: Origem = .nenhuma
    var atualizadoEm: Date?
    var ble: Bluetooth.Situacao = .desligado
    var internetErro: String?
    var workerOnline = false
    var workerRecebido: Date?
    /// Do mais velho para o mais novo.
    var eventos: [Evento] = []
    var hist: [RegHist] = []
    var ajustes: Ajustes?
    var info: [String: String] = [:]
    var redes: [RedeVista] = []
    var procurandoRedes = false
    /// Resultado de uma ação (aparece num alerta).
    var aviso: String?
    var temChave = Chaveiro.chave != nil
    /// Aba pedida de fora (toque num aviso do app abre Eventos).
    var pedeAba: Int?

    // MARK: por dentro

    private let bt = Bluetooth()  // let: o @Observable não acompanha
    @ObservationIgnored private var instancia: UInt32 = 0
    // começa fora: o iOS pode abrir o app em segundo plano (push da Atividade ao Vivo, Bluetooth);
    // com a tela aberta, a fase da cena avisa em seguida
    @ObservationIgnored private var primeiroPlano = false
    @ObservationIgnored private var bleDesde = Date()
    @ObservationIgnored private var ultimoHistInternet = Date.distantPast
    @ObservationIgnored private var ultimoHistBle = Date.distantPast
    @ObservationIgnored private var mandouHora = false
    @ObservationIgnored private var relogio: Timer?

    private struct Pendente {
        let cmd: UInt8
        let bytes: Data
        let prazo: TimeInterval
        let fim: ((Bool, UInt8, Data) -> Void)?
    }
    @ObservationIgnored private var fila: [Pendente] = []
    @ObservationIgnored private var emCurso: Pendente?
    @ObservationIgnored private var emCursoDesde = Date()
    @ObservationIgnored private var partes = Data()

    init() {
        carrega()
        bt.dono = self
        AtividadeAoVivo.shared.aoMudarRodando = { [weak self] _ in self?.atualizaAssinatura() }
        relogio = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tique() }
        }
    }

    var conectadoPorBluetooth: Bool { ble == .conectado }

    // MARK: Bluetooth (chamado pela classe Bluetooth, na fila principal)

    func bleMudou(_ s: Bluetooth.Situacao) {
        let antes = ble
        ble = s
        if s == .conectado {
            origem = .bluetooth
            internetErro = nil
            mandouHora = false
            aoConectar()
        } else if antes == .conectado {
            bleDesde = Date()
            if origem == .bluetooth { origem = .nenhuma }
            // quem esperava resposta fica sabendo (o pedido do log, por exemplo, não fica parado)
            let curso = emCurso, espera = fila
            emCurso = nil
            fila.removeAll()
            partes = Data()
            procurandoRedes = false
            curso?.fim?(false, 0xFF, Data())
            for p in espera { p.fim?(false, 0xFF, Data()) }
        }
    }

    func bleRecebeu(_ uuid: CBUUID, _ d: Data) {
        if uuid == UUIDs.estado {
            guard let e = EstadoNobreak(d) else { return }
            estado = e
            origem = .bluetooth
            atualizadoEm = Date()
            AtividadeAoVivo.shared.recebeu(e)
            if !e.horaCerta, !mandouHora, temChave {
                mandouHora = true
                enviaAssinado(.hora, Comandos.u32(UInt32(Date().timeIntervalSince1970)))
            }
        } else if uuid == UUIDs.evento {
            guard let e = Evento(d), e.id > 0 else { return }
            junta([e], aoVivo: true)
        } else if uuid == UUIDs.resposta {
            recebeuResposta(d)
        }
    }

    func bleFalhouEscrita(_ m: String) {
        aviso = "O comando não chegou ao nobreak: \(m)"
    }

    /// Tela aberta ou fechada.
    func fase(_ ativo: Bool) {
        primeiroPlano = ativo
        atualizaAssinatura()
        AtividadeAoVivo.shared.appFicouAtivo(ativo)
        if ativo { AvisosPush.shared.confere() }
        if ativo, conectadoPorBluetooth { pedeHist() }
    }

    /// O estado (a cada 2 s) com a tela aberta, ou com a Atividade ao Vivo na tela (perto do nobreak,
    /// o app atualiza a atividade pelo Bluetooth também em segundo plano). Fora isso, só o evento.
    private func atualizaAssinatura() {
        bt.assinaEstado(primeiroPlano || AtividadeAoVivo.shared.rodando)
    }

    func esquecerNobreak() {
        bt.esquecer()
        info = [:]
    }

    private func aoConectar() {
        let curso = emCurso, espera = fila
        fila.removeAll()
        emCurso = nil
        curso?.fim?(false, 0xFF, Data())
        for p in espera { p.fim?(false, 0xFF, Data()) }
        enviaLivre(.info) { [weak self] ok, _, d in
            guard let self else { return }
            if ok { self.recebeuInfo(d) }
            self.pedeEventos()
            self.pedeHist()
        }
        enviaLivre(.ajustesLer) { [weak self] ok, _, d in
            if ok, let a = Ajustes(d) { self?.ajustes = a }
        }
    }

    private func pedeEventos() {
        enviaLivre(.eventos, Comandos.u32(eventos.last?.id ?? 0), prazo: 20) { [weak self] ok, _, d in
            guard ok, let self else { return }
            let lista = stride(from: 0, to: d.count - 27, by: 28).compactMap { Evento(d.pedaco($0, 28)) }
            self.junta(lista, aoVivo: false)
        }
    }

    private func pedeHist() {
        ultimoHistBle = Date()
        enviaLivre(.hist, Comandos.u32(hist.last?.minuto ?? 0), prazo: 90) { [weak self] ok, _, d in
            guard ok, let self else { return }
            self.juntaHist(RegHist.lista(d))
        }
    }

    private func recebeuInfo(_ d: Data) {
        var m: [String: String] = [:]
        for linha in String(decoding: d, as: UTF8.self).split(separator: "\n") {
            let p = linha.split(separator: "=", maxSplits: 1)
            if p.count == 2 { m[String(p[0])] = String(p[1]) }
        }
        info = m
        if let h = m["instancia"], let i = UInt32(h, radix: 16), i != 0 { trocaInstancia(i) }
    }

    private func trocaInstancia(_ i: UInt32) {
        guard i != instancia else { return }
        if instancia != 0 { eventos = [] }  // NVS do ESP apagado: os números dos eventos recomeçam
        instancia = i
        salvaEventos()
    }

    // MARK: comandos

    /// Leitura (sem assinatura). Só pelo Bluetooth.
    func enviaLivre(_ c: Cmd, _ dados: Data = Data(), prazo: TimeInterval = 8,
                    fim: ((Bool, UInt8, Data) -> Void)? = nil) {
        guard bt.pronto else { fim?(false, 0xFF, Data()); return }
        coloca(Pendente(cmd: c.rawValue, bytes: Comandos.livre(c, dados), prazo: prazo, fim: fim))
    }

    /// Assinado com a chave. Pelo Bluetooth se perto; senão pela fila do Worker (quando o comando vale
    /// pela internet). Na internet, `fim` diz só se o Worker aceitou (o ESP busca em até 10 s).
    func enviaAssinado(_ c: Cmd, _ dados: Data = Data(), prazo: TimeInterval = 8,
                       fim: ((Bool, UInt8, Data) -> Void)? = nil) {
        guard let k = Chaveiro.chave else {
            aviso = "Falta a chave do nobreak (Ajustes › Chave)."
            fim?(false, 0x13, Data())
            return
        }
        let bytes = Comandos.assinado(c, dados, chave: k, seq: Pref.proximoSeq())
        if bt.pronto {
            coloca(Pendente(cmd: c.rawValue, bytes: bytes, prazo: prazo, fim: fim))
            return
        }
        guard !c.soBluetooth else {
            aviso = "Isso só vale com o iPhone perto do nobreak (Bluetooth)."
            fim?(false, 0x1A, Data())
            return
        }
        Task { [weak self] in
            do {
                try await Internet.comando(bytes)
                fim?(true, 0, Data())
            } catch {
                self?.aviso = Internet.traduz(error)
                fim?(false, 0xFF, Data())
            }
        }
    }

    private func coloca(_ p: Pendente) {
        fila.append(p)
        proximo()
    }

    private func proximo() {
        guard emCurso == nil, !fila.isEmpty, bt.pronto else { return }
        let p = fila.removeFirst()
        emCurso = p
        emCursoDesde = Date()
        partes = Data()
        if !bt.escreve(p.bytes) {
            emCurso = nil
            p.fim?(false, 0xFF, Data())
        }
    }

    /// cmd | status | parte(u16) | dados. Status 1 = parte (vem mais), 2 = última parte, 0 = resposta inteira.
    private func recebeuResposta(_ d: Data) {
        guard d.count >= 4 else { return }
        let cmd = d.u8(0), st = d.u8(1)
        let dados = d.pedaco(4, d.count - 4)
        guard let p = emCurso, p.cmd == cmd else { return }  // resposta para outro aparelho conectado
        if st == 0x01 {
            partes.append(dados)
            emCursoDesde = Date()  // ainda chegando: o prazo conta da última parte
            return
        }
        var tudo = dados
        if st == 0x02 {
            partes.append(dados)
            tudo = partes
        }
        partes = Data()
        emCurso = nil
        p.fim?(st == 0x00 || st == 0x02, st, tudo)
        proximo()
    }

    private func tique() {
        if let p = emCurso, Date().timeIntervalSince(emCursoDesde) > p.prazo {
            emCurso = nil
            partes = Data()
            p.fim?(false, 0xFE, Data())
            proximo()
        }
        // com a tela aberta e o Bluetooth conectado, o histórico do minuto novo a cada 60 s
        if primeiroPlano, conectadoPorBluetooth, emCurso == nil, fila.isEmpty,
           Date().timeIntervalSince(ultimoHistBle) > 60 {
            pedeHist()
        }
    }

    // MARK: internet (só com a tela aberta e sem Bluetooth há 4 s)

    func cicloInternet() async {
        while !Task.isCancelled {
            if primeiroPlano, !conectadoPorBluetooth, Date().timeIntervalSince(bleDesde) > 4, let k = Chaveiro.chave {
                await leInternet(k)
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func leInternet(_ k: Data) async {
        do {
            let r = try await Internet.estado(chave: k)
            guard !conectadoPorBluetooth else { return }
            internetErro = nil
            workerOnline = r.online
            workerRecebido = r.recebido
            if let e = r.estado {
                estado = e
                origem = .internet
                atualizadoEm = r.recebido ?? Date()
                if r.online { AtividadeAoVivo.shared.recebeu(e) }
            }
            if let la = r.la { AtividadeAoVivo.shared.statusWorker = la }
            if r.instancia != 0 { trocaInstancia(r.instancia) }
            junta(r.eventos, aoVivo: false)
            if Date().timeIntervalSince(ultimoHistInternet) > 60 {
                ultimoHistInternet = Date()
                juntaHist(try await Internet.hist(chave: k, desde: hist.last?.minuto ?? 0))
            }
        } catch {
            internetErro = Internet.traduz(error)
            if origem == .internet { origem = .nenhuma }
        }
    }

    // MARK: eventos e histórico

    private func junta(_ novos: [Evento], aoVivo: Bool) {
        guard !novos.isEmpty else { return }
        var ids = Set(eventos.map(\.id))
        var mudou = false
        for e in novos where !ids.contains(e.id) {
            ids.insert(e.id)
            eventos.append(e)
            mudou = true
            // quem avisa é o Worker; os que chegam na hora pelo Bluetooth ficam de reserva, para quando a internet cai
            if aoVivo {
                Avisos.reserva(e, instancia: instancia)
                AtividadeAoVivo.shared.eventoAoVivo(e)
            }
        }
        // a hora que o ESP descobriu depois vem nas listas: atualiza os que estavam sem hora
        for e in novos where e.hora > 0 {
            if let i = eventos.firstIndex(where: { $0.id == e.id && $0.hora == 0 }) {
                eventos[i].hora = e.hora
                mudou = true
            }
        }
        guard mudou else { return }
        eventos.sort { $0.id < $1.id }
        if eventos.count > 500 { eventos.removeFirst(eventos.count - 500) }
        salvaEventos()
    }

    private func juntaHist(_ novos: [RegHist]) {
        guard !novos.isEmpty else { return }
        var porMinuto = Dictionary(hist.map { ($0.minuto, $0) }, uniquingKeysWith: { _, b in b })
        for r in novos { porMinuto[r.minuto] = r }
        let limite = UInt32(Date().timeIntervalSince1970 / 60) &- 7 * 1440
        hist = porMinuto.values.filter { $0.minuto >= limite }.sorted { $0.minuto < $1.minuto }
        salvaHist()
    }

    // MARK: ações

    func testarNoNobreak() {
        enviaAssinado(.teste) { [weak self] ok, st, _ in
            guard let self else { return }
            if ok {
                self.aviso = self.conectadoPorBluetooth
                    ? "Aviso de teste gerado: chega em alguns segundos."
                    : "Pedido mandado pela internet: o nobreak gera o aviso em até 10 s."
            } else if st != 0xFF {
                self.aviso = Comandos.textoStatus(st)
            }
        }
    }

    func reiniciarESP() {
        enviaAssinado(.reiniciar) { [weak self] ok, st, _ in
            self?.aviso = ok ? "O ESP32 está reiniciando (volta em uns 5 s)." : Comandos.textoStatus(st)
        }
    }

    func abrirJanela() {
        enviaAssinado(.janela) { [weak self] ok, st, _ in
            self?.aviso = ok
                ? "Janela de manutenção aberta por 5 min. No PC: firmware\\nobreak\\bin\\atualizar-pela-rede.bat"
                : Comandos.textoStatus(st)
        }
    }

    func mandaAjustes(_ a: Ajustes) {
        if let p = a.problema {
            aviso = p
            return
        }
        enviaAssinado(.ajustes, a.dados) { [weak self] ok, st, _ in
            guard let self else { return }
            if ok {
                self.ajustes = a
                self.aviso = "Ajustes gravados no nobreak."
            } else if st != 0xFF {
                self.aviso = Comandos.textoStatus(st)
            }
        }
    }

    func procurarRedes() {
        guard bt.pronto else {
            aviso = "Precisa do iPhone perto do nobreak (Bluetooth)."
            return
        }
        procurandoRedes = true
        enviaLivre(.wifiLista, prazo: 25) { [weak self] ok, _, d in
            guard let self else { return }
            self.procurandoRedes = false
            guard ok else {
                self.aviso = "O nobreak não respondeu à procura de redes."
                return
            }
            var vistas: [String: RedeVista] = [:]
            for linha in String(decoding: d, as: UTF8.self).split(separator: "\n") {
                let p = linha.split(separator: ";", maxSplits: 3, omittingEmptySubsequences: false)
                guard p.count == 4, let rssi = Int(p[0]), let canal = Int(p[1]) else { continue }
                let nome = String(p[3])
                guard !nome.isEmpty else { continue }
                if let v = vistas[nome], v.rssi >= rssi { continue }
                vistas[nome] = RedeVista(nome: nome, rssi: rssi, canal: canal, aberta: p[2] == "1")
            }
            self.redes = vistas.values.sorted { $0.rssi > $1.rssi }
        }
    }

    func mandaWifi(nome: String, senha: String, reserva: Bool) {
        var d = Data([reserva ? 1 : 0])
        d.append(Data(nome.utf8))
        d.append(0)
        d.append(Data(senha.utf8))
        enviaAssinado(.wifi, d) { [weak self] ok, st, _ in
            guard let self else { return }
            self.aviso = ok ? "Wi-Fi gravado. O nobreak conecta em alguns segundos." : Comandos.textoStatus(st)
            if ok { self.enviaLivre(.info) { ok2, _, d2 in if ok2 { self.recebeuInfo(d2) } } }
        }
    }

    func atualizaInfo() {
        enviaLivre(.info) { [weak self] ok, _, d in if ok { self?.recebeuInfo(d) } }
    }

    // MARK: chave

    /// Manda ao nobreak, pelo Bluetooth e sem assinatura, a chave do iPhone (`nova == false`: o Worker
    /// continua igual) ou uma sorteada agora. O ESP só aceita assim se ainda não tiver chave ou com a
    /// janela de manutenção aberta (botão BOOT da placa por 3 s).
    func mandaChave(nova: Bool) {
        guard bt.pronto else {
            aviso = "Precisa do iPhone perto do nobreak (Bluetooth)."
            return
        }
        guard let hex = nova ? Chaveiro.sorteia() : Chaveiro.chaveHex, let k = Data(hex: hex) else {
            aviso = "Não há chave no iPhone para mandar."
            return
        }
        enviaLivre(.chave, k) { [weak self] ok, st, _ in
            guard let self else { return }
            if ok {
                self.guardaChave(hex, nova: nova)
            } else if st == 0x14 {
                self.aviso = "O nobreak já tem chave e só aceita outra com a janela de manutenção aberta: aperte o botão BOOT da placa por 3 s (o LED pisca roxo) e tente de novo. Ou cole aqui a chave que ele já tem."
            } else {
                self.aviso = Comandos.textoStatus(st)
            }
        }
    }

    /// Troca a chave com a atual (assinado): não precisa da janela. Depois o Worker precisa da nova.
    func trocarChave() {
        guard bt.pronto else {
            aviso = "Precisa do iPhone perto do nobreak (Bluetooth)."
            return
        }
        let hex = Chaveiro.sorteia()
        guard let k = Data(hex: hex) else { return }
        enviaAssinado(.chave, k) { [weak self] ok, st, _ in
            guard let self else { return }
            if ok {
                self.guardaChave(hex, nova: true)
            } else if st == 0x11 {
                self.aviso = "O nobreak não reconheceu a chave do iPhone (são diferentes). Aperte o botão BOOT da placa por 3 s e use \"Gerar uma chave e mandar\" depois de apagar a do iPhone, ou cole a chave certa."
            } else if st != 0xFF {
                self.aviso = Comandos.textoStatus(st)
            }
        }
    }

    private func guardaChave(_ hex: String, nova: Bool) {
        Chaveiro.guarda(hex)
        temChave = true
        Task { await AtividadeAoVivo.shared.registra() }
        AvisosPush.shared.confere()
        aviso = nova
            ? "Chave nova gravada no nobreak e no iPhone. Agora copie (Ajustes › Chave) e cole no segredo CHAVE do Worker: até lá, a leitura de longe e os avisos param."
            : "O nobreak recebeu a chave do iPhone."
        atualizaInfo()
    }

    func colarChave(_ texto: String) -> Bool {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.count == 64, Data(hex: t) != nil else { return false }
        Chaveiro.guarda(t)
        temChave = true
        // com a chave, o app já se registra no Worker para a Atividade ao Vivo e os avisos
        Task { await AtividadeAoVivo.shared.registra() }
        AvisosPush.shared.confere()
        return true
    }

    func apagarChave() {
        Chaveiro.guarda(nil)
        temChave = false
    }

    // MARK: guardar no iPhone

    private var pasta: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private struct Guardado: Codable {
        var instancia: UInt32
        var eventos: [Evento]
    }

    private func carrega() {
        if let d = try? Data(contentsOf: pasta.appendingPathComponent("eventos.json")),
           let g = try? JSONDecoder().decode(Guardado.self, from: d) {
            instancia = g.instancia
            eventos = g.eventos
        }
        if let d = try? Data(contentsOf: pasta.appendingPathComponent("hist.bin")) {
            hist = RegHist.lista(d)
        }
    }

    private func salvaEventos() {
        let g = Guardado(instancia: instancia, eventos: eventos)
        if let d = try? JSONEncoder().encode(g) {
            try? d.write(to: pasta.appendingPathComponent("eventos.json"), options: .atomic)
        }
    }

    private func salvaHist() {
        var d = Data()
        d.reserveCapacity(hist.count * 16)
        for r in hist { d.append(r.dados) }
        try? d.write(to: pasta.appendingPathComponent("hist.bin"), options: .atomic)
    }
}
