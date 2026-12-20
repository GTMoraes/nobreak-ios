import Foundation
import SQLite3

// O log permanente do ESP (firmware 1.0.2 em diante) guardado no iPhone, para ver e buscar por data,
// categoria e texto sem internet. Chega do Worker (GET /log, a vida inteira) e, perto do nobreak, pelo
// Bluetooth (comando 06, firmware 1.0.3 em diante: o que ainda não subiu). Formatos no PROTOCOLO.md.

/// Uma linha do log, a mesma da flash do ESP, do Worker e do Bluetooth. `numero` é o id da linha no ESP
/// (cresce sempre, por placa: `instancia`).
struct LinhaLog: Identifiable, Hashable, Sendable {
    var instancia: UInt32
    var numero: UInt32
    /// 0 = o ESP ainda não sabia a hora quando escreveu.
    var hora: UInt32
    var uptime: UInt32
    var boot: UInt16
    var texto: String
    /// A hora para ordenar e separar por dia: `hora`, ou a estimada pela vizinha do mesmo boot.
    var quando: Int64 = 0

    var id: UInt64 { UInt64(instancia) << 32 | UInt64(numero) }
    var data: Date? { quando > 0 ? Date(timeIntervalSince1970: TimeInterval(quando)) : nil }
    var categoria: CatLog { CatLog.de(texto) }

    /// Texto para a busca: sem maiúsculas e sem acentos ("conexao" acha "conexão").
    static func dobra(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
    }

    private static let prefixos = ["[evento] ", "[estado] ", "[nobreak] ", "[bateria] ", "[wifi] ", "[worker] ", "[ble] ", "[cmd] ",
                                   "[console] ", "[registro] ", "[hora] ", "[janela] ", "[atualizacao] "]

    private static let nomesEvento: [String: String] = [
        "MONITOR_INICIADO": "Monitor iniciado", "QUEDA_ENERGIA": "Queda de energia", "RETORNO_ENERGIA": "Energia voltou",
        "BATERIA_BAIXA": "Bateria crítica", "BATERIA_NORMAL": "Bateria fora da faixa crítica",
        "SOBRECARGA": "Nobreak sobrecarregado", "SOBRECARGA_FIM": "Consumo normal", "REDE_BAIXA": "Tensão da rede baixa",
        "REDE_ALTA": "Tensão da rede alta", "REDE_NORMAL": "Tensão da rede normal", "FALHA_UPS": "Falha interna do nobreak",
        "FALHA_UPS_FIM": "Falha interna saiu", "CABO_DESCONECTADO": "Nobreak sem resposta",
        "CABO_RECONECTADO": "Nobreak respondeu de novo", "TESTE": "Aviso de teste", "BATERIA_AVISO": "Bateria no limite",
    ]

    /// Para a lista: sem o prefixo da categoria (o ícone já diz) e com o nome do evento por extenso.
    var textoCurto: String {
        var t = texto
        for p in Self.prefixos where t.hasPrefix(p) {
            t = String(t.dropFirst(p.count))
            break
        }
        if categoria == .evento {
            // "#2 QUEDA_ENERGIA hora=1797700000 ent=206.1 ..." -> "Queda de energia #2 · ent=206.1 ..."
            let partes = t.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            if partes.count >= 2, let nome = Self.nomesEvento[String(partes[1])] {
                var resto = partes.count == 3 ? String(partes[2]) : ""
                resto = resto.replacingOccurrences(of: #"hora=\d+ ?"#, with: "", options: .regularExpression)
                var curto = nome + " " + String(partes[0])
                if !resto.isEmpty { curto += " · " + resto }
                t = curto
            }
        }
        return t
    }
}

/// As categorias do filtro, pelo começo da linha.
enum CatLog: Int, CaseIterable, Identifiable, Sendable {
    case evento = 1, estado, nobreak, wifi, worker, bluetooth, comando, sistema, outro

    var id: Int { rawValue }

    static func de(_ t: String) -> CatLog {
        if t.hasPrefix("[evento]") { return .evento }
        if t.hasPrefix("[estado]") { return .estado }
        if t.hasPrefix("[nobreak]") || t.hasPrefix("[bateria]") { return .nobreak }
        if t.hasPrefix("[wifi]") || t.hasPrefix("Wi-Fi:") { return .wifi }
        if t.hasPrefix("[worker]") { return .worker }
        if t.hasPrefix("[ble]") { return .bluetooth }
        if t.hasPrefix("[cmd]") || t.hasPrefix(">") || t.hasPrefix("ok:") || t.hasPrefix("[console]") { return .comando }
        if t.hasPrefix("===") || t.hasPrefix("[registro]") || t.hasPrefix("[hora]") || t.hasPrefix("[janela]")
            || t.hasPrefix("[atualizacao]") {
            return .sistema
        }
        return .outro
    }

    var nome: String {
        switch self {
        case .evento: return "Eventos"
        case .estado: return "Estado"
        case .nobreak: return "Nobreak"
        case .wifi: return "Wi-Fi"
        case .worker: return "Worker"
        case .bluetooth: return "Bluetooth"
        case .comando: return "Comandos"
        case .sistema: return "ESP32"
        case .outro: return "Outros"
        }
    }

    var icone: String {
        switch self {
        case .evento: return "bolt.fill"
        case .estado: return "waveform.path.ecg"
        case .nobreak: return "bolt.batteryblock"
        case .wifi: return "wifi"
        case .worker: return "cloud"
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        case .comando: return "terminal"
        case .sistema: return "cpu"
        case .outro: return "text.alignleft"
        }
    }
}

/// Resposta do comando 06 (log pelo Bluetooth, firmware 1.0.3):
/// 01 | flags(bit0 = a placa tem o log) | instancia(4) | ultimo(4) | boot(2) | n(2) | linhas x n,
/// cada linha: id(4) hora(4) uptime(4) boot(2) len(1) texto(len).
struct RespostaLogBle: Sendable {
    var ativo: Bool
    var instancia: UInt32
    var ultimo: UInt32
    var boot: UInt16
    var linhas: [LinhaLog]

    init?(_ d: Data) {
        guard d.count >= 14, d.u8(0) == 1 else { return nil }
        ativo = d.u8(1) & 1 != 0
        instancia = d.u32(2)
        ultimo = d.u32(6)
        boot = d.u16(10)
        let n = Int(d.u16(12))
        var k = 14
        var lista: [LinhaLog] = []
        lista.reserveCapacity(n)
        for _ in 0..<n {
            guard k + 15 <= d.count else { return nil }
            let len = Int(d.u8(k + 14))
            guard k + 15 + len <= d.count else { return nil }
            let texto = String(decoding: d.pedaco(k + 15, len), as: UTF8.self)
            lista.append(LinhaLog(instancia: instancia, numero: d.u32(k), hora: d.u32(k + 4), uptime: d.u32(k + 8),
                                  boot: d.u16(k + 12), texto: texto))
            k += 15 + len
        }
        linhas = lista
    }
}

private let TRANSIENTE = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// O banco (SQLite) do log no iPhone: Application Support/log.sqlite.
actor LogBanco {
    private var db: OpaquePointer?

    private func abre() -> OpaquePointer? {
        if let db { return db }
        let pasta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let caminho = pasta.appendingPathComponent("log.sqlite").path(percentEncoded: false)
        var p: OpaquePointer?
        if sqlite3_open_v2(caminho, &p, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) != SQLITE_OK {
            sqlite3_close(p)
            return nil
        }
        db = p
        roda("PRAGMA journal_mode=WAL")
        roda("PRAGMA synchronous=NORMAL")
        roda("""
            CREATE TABLE IF NOT EXISTS log (instancia INTEGER NOT NULL, numero INTEGER NOT NULL,
              hora INTEGER NOT NULL, quando INTEGER NOT NULL, uptime INTEGER NOT NULL, boot INTEGER NOT NULL,
              cat INTEGER NOT NULL, texto TEXT NOT NULL, busca TEXT NOT NULL,
              PRIMARY KEY (instancia, numero)) WITHOUT ROWID
            """)
        roda("CREATE INDEX IF NOT EXISTS log_quando ON log (quando)")
        roda("CREATE TABLE IF NOT EXISTS meta (chave TEXT PRIMARY KEY, valor INTEGER NOT NULL) WITHOUT ROWID")
        return p
    }

    private func roda(_ sql: String) {
        guard let db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func prepara(_ sql: String) -> OpaquePointer? {
        guard let db = abre() else { return nil }
        var st: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &st, nil) != SQLITE_OK {
            sqlite3_finalize(st)
            return nil
        }
        return st
    }

    /// Guarda as linhas novas; a que já existe só ganha a hora, se não tinha. Devolve quantas mudaram.
    @discardableResult
    func insere(_ novas: [LinhaLog]) -> Int {
        guard !novas.isEmpty, let db = abre() else { return 0 }
        let lista = novas.sorted { $0.instancia != $1.instancia ? $0.instancia < $1.instancia : $0.numero < $1.numero }
        guard let ins = prepara("""
            INSERT INTO log (instancia, numero, hora, quando, uptime, boot, cat, texto, busca)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (instancia, numero) DO UPDATE SET hora = excluded.hora, quando = excluded.quando
            WHERE log.hora = 0 AND excluded.hora > 0
            """) else { return 0 }
        defer { sqlite3_finalize(ins) }
        roda("BEGIN")
        var feitas = 0
        for i in lista.indices {
            let l = lista[i]
            sqlite3_bind_int64(ins, 1, Int64(l.instancia))
            sqlite3_bind_int64(ins, 2, Int64(l.numero))
            sqlite3_bind_int64(ins, 3, Int64(l.hora))
            sqlite3_bind_int64(ins, 4, quando(i, lista))
            sqlite3_bind_int64(ins, 5, Int64(l.uptime))
            sqlite3_bind_int64(ins, 6, Int64(l.boot))
            sqlite3_bind_int64(ins, 7, Int64(l.categoria.rawValue))
            sqlite3_bind_text(ins, 8, l.texto, -1, TRANSIENTE)
            sqlite3_bind_text(ins, 9, LinhaLog.dobra(l.texto), -1, TRANSIENTE)
            if sqlite3_step(ins) == SQLITE_DONE { feitas += Int(sqlite3_changes(db)) }
            sqlite3_reset(ins)
            sqlite3_clear_bindings(ins)
        }
        roda("COMMIT")
        return feitas
    }

    /// Hora para ordenar: a da linha; sem ela, a de uma vizinha do mesmo boot, corrigida pelo uptime.
    private func quando(_ i: Int, _ lista: [LinhaLog]) -> Int64 {
        let l = lista[i]
        if l.hora > 0 { return Int64(l.hora) }
        var j = i + 1
        while j < lista.count, lista[j].instancia == l.instancia, lista[j].boot == l.boot {
            if lista[j].hora > 0, lista[j].uptime >= l.uptime {
                return Int64(lista[j].hora) - Int64(lista[j].uptime - l.uptime)
            }
            j += 1
        }
        var k = i - 1
        while k >= 0, lista[k].instancia == l.instancia {
            if lista[k].hora > 0 { return estima(Int64(lista[k].hora), lista[k].uptime, lista[k].boot, l) }
            k -= 1
        }
        guard let st = prepara(
            "SELECT hora, uptime, boot FROM log WHERE instancia = ? AND numero < ? AND hora > 0 ORDER BY numero DESC LIMIT 1")
        else { return 0 }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_int64(st, 1, Int64(l.instancia))
        sqlite3_bind_int64(st, 2, Int64(l.numero))
        guard sqlite3_step(st) == SQLITE_ROW else { return 0 }
        return estima(sqlite3_column_int64(st, 0), UInt32(truncatingIfNeeded: sqlite3_column_int64(st, 1)),
                      UInt16(truncatingIfNeeded: sqlite3_column_int64(st, 2)), l)
    }

    private func estima(_ hora: Int64, _ up: UInt32, _ boot: UInt16, _ l: LinhaLog) -> Int64 {
        if boot == l.boot, l.uptime >= up { return hora + Int64(l.uptime - up) }
        return hora  // outro boot: fica logo depois da anterior
    }

    private func filtro(_ cats: Set<CatLog>) -> String {
        if cats.count >= CatLog.allCases.count { return "" }
        return " AND cat IN (" + cats.map { String($0.rawValue) }.sorted().joined(separator: ",") + ")"
    }

    private func le(_ st: OpaquePointer) -> [LinhaLog] {
        var r: [LinhaLog] = []
        while sqlite3_step(st) == SQLITE_ROW {
            let t = sqlite3_column_text(st, 5).map { String(cString: $0) } ?? ""
            r.append(LinhaLog(instancia: UInt32(truncatingIfNeeded: sqlite3_column_int64(st, 0)),
                              numero: UInt32(truncatingIfNeeded: sqlite3_column_int64(st, 1)),
                              hora: UInt32(truncatingIfNeeded: sqlite3_column_int64(st, 2)),
                              uptime: UInt32(truncatingIfNeeded: sqlite3_column_int64(st, 3)),
                              boot: UInt16(truncatingIfNeeded: sqlite3_column_int64(st, 4)),
                              texto: t,
                              quando: sqlite3_column_int64(st, 6)))
        }
        return r
    }

    private static let campos = "SELECT instancia, numero, hora, uptime, boot, texto, quando FROM log"
    private static let ordem = " ORDER BY quando DESC, instancia DESC, numero DESC"

    /// As linhas de um intervalo (o dia, na hora de Recife), da mais nova para a mais velha.
    func entre(_ inicio: Int64, _ fim: Int64, cats: Set<CatLog>) -> [LinhaLog] {
        guard !cats.isEmpty,
              let st = prepara(Self.campos + " WHERE quando >= ? AND quando < ?" + filtro(cats) + Self.ordem)
        else { return [] }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_int64(st, 1, inicio)
        sqlite3_bind_int64(st, 2, fim)
        return le(st)
    }

    /// Busca em todas as datas, sem maiúsculas e sem acentos; as mais novas primeiro.
    func busca(_ texto: String, cats: Set<CatLog>, limite: Int) -> [LinhaLog] {
        let q = LinhaLog.dobra(texto)
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        guard !cats.isEmpty, !q.isEmpty,
              let st = prepara(Self.campos + " WHERE busca LIKE ? ESCAPE '\\'" + filtro(cats) + Self.ordem + " LIMIT ?")
        else { return [] }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, "%" + q + "%", -1, TRANSIENTE)
        sqlite3_bind_int64(st, 2, Int64(limite))
        return le(st)
    }

    private func numero(_ sql: String, _ args: [Int64] = []) -> Int64 {
        guard let st = prepara(sql) else { return 0 }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() { sqlite3_bind_int64(st, Int32(i + 1), a) }
        guard sqlite3_step(st) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(st, 0)
    }

    func total() -> Int { Int(numero("SELECT COUNT(*) FROM log")) }

    func maiorNumero(instancia: UInt32) -> UInt32 {
        UInt32(truncatingIfNeeded: numero("SELECT MAX(numero) FROM log WHERE instancia = ?", [Int64(instancia)]))
    }

    /// A primeira data com linha (para o calendário).
    func primeiroQuando() -> Int64 { numero("SELECT MIN(quando) FROM log WHERE quando > 0") }

    func meta(_ chave: String) -> Int64 {
        guard let st = prepara("SELECT valor FROM meta WHERE chave = ?") else { return 0 }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, chave, -1, TRANSIENTE)
        guard sqlite3_step(st) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(st, 0)
    }

    func salva(_ chave: String, _ valor: Int64) {
        guard let st = prepara(
            "INSERT INTO meta (chave, valor) VALUES (?, ?) ON CONFLICT (chave) DO UPDATE SET valor = excluded.valor")
        else { return }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, chave, -1, TRANSIENTE)
        sqlite3_bind_int64(st, 2, valor)
        sqlite3_step(st)
    }

    /// Apaga o log do iPhone (a placa e o Worker continuam com tudo).
    func apagaTudo() {
        guard abre() != nil else { return }
        roda("DELETE FROM log")
        roda("DELETE FROM meta")
    }
}
