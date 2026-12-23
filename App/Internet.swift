import CryptoKit
import Foundation

/// O nobreak pela internet: o Worker da Cloudflare (nobreak.frx9.com), por https.
/// Leitura com o token (HMAC da chave com "leitura"); comandos assinados com a chave, que o Worker
/// confere e deixa na fila até o ESP buscar (em até 10 s). Wi-Fi, chave, endereço e janela só valem
/// pelo Bluetooth (o Worker e o ESP recusam pela internet).
enum Internet {
    struct Estado {
        var online = false
        var recebido: Date?
        var instancia: UInt32 = 0
        var estado: EstadoNobreak?
        var eventos: [Evento] = []
        /// A Atividade ao Vivo no Worker (1.3): aparelhos registrados e o último envio à Apple.
        var la: [String: Any]?
    }

    static let sessao: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private static func pedido(_ caminho: String, chave: Data, consulta: [URLQueryItem] = []) throws -> URLRequest {
        guard let base = Pref.enderecoURL,
              var c = URLComponents(url: base.appendingPathComponent(caminho), resolvingAgainstBaseURL: false)
        else { throw ErroApp("O endereço do Worker não é válido (Ajustes › Internet).") }
        if !consulta.isEmpty { c.queryItems = consulta }
        guard let url = c.url else { throw ErroApp("O endereço do Worker não é válido.") }
        var r = URLRequest(url: url)
        r.setValue("Bearer " + tokenLeitura(chave), forHTTPHeaderField: "Authorization")
        return r
    }

    private static func json(_ r: URLRequest) async throws -> [String: Any] {
        let (d, resp) = try await sessao.data(for: r)
        let cod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if cod == 401 { throw ErroApp("O Worker não aceitou a chave: a CHAVE dele é outra.") }
        guard cod == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw ErroApp("O Worker respondeu \(cod).")
        }
        return j
    }

    static func estado(chave: Data) async throws -> Estado {
        let j = try await json(pedido("estado", chave: chave))
        var r = Estado()
        r.online = (j["online"] as? Bool) ?? false
        if let t = (j["recebido"] as? NSNumber)?.doubleValue { r.recebido = Date(timeIntervalSince1970: t) }
        if let i = j["instancia"] as? NSNumber { r.instancia = i.uint32Value }
        if let b = j["pacote"] as? String, let d = Data(base64Encoded: b) { r.estado = EstadoNobreak(d) }
        r.la = j["la"] as? [String: Any]
        if let lista = j["eventos"] as? [[String: Any]] {
            r.eventos = lista.compactMap { item -> Evento? in
                guard let b = item["pacote"] as? String, let d = Data(base64Encoded: b), var e = Evento(d) else { return nil }
                if let h = item["hora"] as? NSNumber, h.uint32Value > 0 { e.hora = h.uint32Value }
                return e
            }
        }
        return r
    }

    static func hist(chave: Data, desde: UInt32) async throws -> [RegHist] {
        let j = try await json(pedido("hist", chave: chave, consulta: [URLQueryItem(name: "desde", value: String(desde))]))
        guard let b = j["dados"] as? String, let d = Data(base64Encoded: b) else { return [] }
        return RegHist.lista(d)
    }

    struct PaginaLog {
        var linhas: [LinhaLog] = []
        var proximo: Int64 = 0
        var fim = true
    }

    /// O log do ESP guardado no Worker (firmware 1.0.2 em diante), na ordem em que chegou:
    /// as linhas depois de `depois` (o número da linha no Worker), até `limite`.
    static func log(chave: Data, depois: Int64, limite: Int) async throws -> PaginaLog {
        let r = try pedido("log", chave: chave, consulta: [
            URLQueryItem(name: "depois", value: String(depois)),
            URLQueryItem(name: "limite", value: String(limite)),
        ])
        let (d, resp) = try await sessao.data(for: r)
        let cod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if cod == 401 { throw ErroApp("O Worker não aceitou a chave: a CHAVE dele é outra.") }
        if cod == 404 { throw ErroApp("O Worker ainda não tem o log: cole o worker.js novo no painel da Cloudflare.") }
        guard cod == 200, let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            throw ErroApp("O Worker respondeu \(cod) ao pedido do log.")
        }
        var p = PaginaLog()
        p.proximo = (j["proximo"] as? NSNumber)?.int64Value ?? depois
        p.fim = (j["fim"] as? Bool) ?? true
        for item in (j["linhas"] as? [[Any]]) ?? [] {
            // [n, instancia, id, hora, uptime, boot, texto]
            guard item.count >= 7,
                  let inst = item[1] as? NSNumber, let num = item[2] as? NSNumber, let hora = item[3] as? NSNumber,
                  let up = item[4] as? NSNumber, let boot = item[5] as? NSNumber, let t = item[6] as? String
            else { continue }
            p.linhas.append(LinhaLog(instancia: inst.uint32Value, numero: num.uint32Value, hora: hora.uint32Value,
                                     uptime: up.uint32Value, boot: boot.uint16Value, texto: t))
        }
        return p
    }

    /// Comando assinado (os mesmos bytes do Bluetooth) para a fila do Worker.
    static func comando(_ bytes: Data) async throws {
        guard let base = Pref.enderecoURL else { throw ErroApp("O endereço do Worker não é válido.") }
        var r = URLRequest(url: base.appendingPathComponent("cmd"))
        r.httpMethod = "POST"
        r.httpBody = bytes
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (d, resp) = try await sessao.data(for: r)
        let cod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard cod == 200 else {
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let m = j?["erro"] as? String ?? "HTTP \(cod)"
            throw ErroApp("O Worker recusou o comando: \(m).")
        }
    }

    /// O Worker já tem este evento? Então ele já avisou (pelo Bark ou pelo push do app).
    static func temEvento(_ id: UInt32, instancia: UInt32, chave: Data) async throws -> Bool {
        let j = try await json(pedido("eventos", chave: chave, consulta: [URLQueryItem(name: "desde", value: String(id - 1))]))
        guard let i = j["instancia"] as? NSNumber, instancia == 0 || i.uint32Value == instancia else { return false }
        return (j["eventos"] as? [[String: Any]] ?? []).contains { ($0["id"] as? NSNumber)?.uint32Value == id }
    }

    /// Atividade ao Vivo (1.3): conta ao Worker o código de início, a atividade da vez, o fim e os ajustes.
    static func registraLA(_ j: [String: Any], chave: Data) async throws -> [String: Any] {
        try await registra("la", "NBL1", j, chave: chave)
    }

    /// Avisos pelo app (1.6): conta ao Worker o código do push, o que está desligado em Ajustes e a build.
    static func registraAviso(_ j: [String: Any], chave: Data) async throws -> [String: Any] {
        try await registra("aviso", "NBA1", j, chave: chave)
    }

    /// ts(8, ms) | json | HMAC-SHA256(chave, prefixo + ts + json)
    private static func registra(_ caminho: String, _ prefixo: String, _ j: [String: Any],
                                 chave: Data) async throws -> [String: Any] {
        guard let base = Pref.enderecoURL else { throw ErroApp("O endereço do Worker não é válido.") }
        var corpo = Data()
        corpo.p64(UInt64(Date().timeIntervalSince1970 * 1000))
        corpo.append(try JSONSerialization.data(withJSONObject: j))
        var assinar = Data(prefixo.utf8)
        assinar.append(corpo)
        corpo.append(Data(HMAC<SHA256>.authenticationCode(for: assinar, using: SymmetricKey(data: chave))))
        var r = URLRequest(url: base.appendingPathComponent(caminho))
        r.httpMethod = "POST"
        r.httpBody = corpo
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (d, resp) = try await sessao.data(for: r)
        let cod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let o = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:]
        // o Worker antigo não conhece a rota e pede o token de leitura
        if cod == 404 || (cod == 401 && (o["erro"] as? String) == "token") {
            throw ErroApp("O Worker ainda é o antigo: cole o worker.js novo na Cloudflare.")
        }
        if cod == 401 { throw ErroApp("O Worker não aceitou a chave: a CHAVE dele é outra.") }
        guard cod == 200 else { throw ErroApp((o["erro"] as? String) ?? "O Worker respondeu \(cod).") }
        return o
    }

    static func traduz(_ e: Error) -> String {
        if let a = e as? ErroApp { return a.mensagem }
        let n = e as NSError
        if n.domain == NSURLErrorDomain {
            switch n.code {
            case NSURLErrorNotConnectedToInternet: return "Sem internet no iPhone."
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "Não achei o Worker (o domínio existe?)."
            case NSURLErrorTimedOut: return "O Worker não respondeu."
            default: break
            }
        }
        return n.localizedDescription
    }
}
