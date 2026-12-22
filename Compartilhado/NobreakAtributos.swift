import ActivityKit
import Foundation

/// A Atividade ao Vivo da queda de energia. Compilado nos dois alvos (o app e a extensão).
///
/// O Worker manda este mesmo estado em JSON pela Apple (APNs), então os nomes dos campos são as chaves do
/// JSON e as datas vão em segundos desde 1/1/2001 (o padrão do JSONDecoder, que o iOS usa sem opção).
/// Mudar um campo aqui exige mudar junto o worker.js (função conteudoLA) e o PROTOCOLO.md.
struct NobreakAtributos: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// 0 na bateria, 1 a energia voltou (estado final), 2 teste
        var fase: Int
        /// quando a energia caiu
        var desde: Date
        /// carga estimada da bateria, em % (firmware 1.0.4 em diante)
        var bateria: Int? = nil
        /// minutos de bateria no consumo de agora
        var autonomia: Int? = nil
        /// quando a bateria acaba pela autonomia (só muda se a previsão errar por mais de 3 min)
        var fim: Date? = nil
        /// W
        var consumo: Int? = nil
        /// true: "até ~X W" (com até 3% o nobreak não separa as cargas pequenas)
        var consumoAte: Bool? = nil
        /// 0 normal, 1 bateria no limite (o aviso de 20%), 2 bateria crítica
        var nivel: Int = 0
        /// ao terminar: "Ficou 6 min 27 s na bateria · bateria em 92%"
        var resumo: String? = nil
        /// o Worker está sem notícia do ESP (internet de casa fora?)
        var semNoticia: Bool? = nil
        var atualizado: Date
    }

    /// Fixo: "Nobreak".
    var nome: String

    static let naBateria = 0
    static let voltou = 1
    static let teste = 2
}

/// Textos curtos da Atividade ao Vivo (a extensão não enxerga o Fmt do app).
enum FmtLA {
    /// "45 min", "1 h 10 min", "2 h"
    static func duracao(minutos m: Int) -> String {
        guard m >= 0 else { return "-" }
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r > 0 ? "\(h) h \(r) min" : "\(h) h"
    }

    /// Para a ilha, onde cabe pouco: "45 min", "1h12", "2h"
    static func curta(minutos m: Int) -> String {
        guard m >= 0 else { return "-" }
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r > 0 ? "\(h)h" + (r < 10 ? "0" : "") + "\(r)" : "\(h)h"
    }

    /// "6 min 27 s", "1 h 5 min"
    static func duracao(segundos s: Int) -> String {
        guard s >= 0 else { return "-" }
        if s < 60 { return "\(s) s" }
        let m = s / 60
        if m < 60 { return s % 60 > 0 ? "\(m) min \(s % 60) s" : "\(m) min" }
        return duracao(minutos: m)
    }

    /// "Ficou 6 min 27 s na bateria · bateria em 92%"
    static func resumo(segundos: Int, bateria: Int?) -> String {
        var t = "Ficou \(duracao(segundos: segundos)) na bateria"
        if let b = bateria { t += " · bateria em \(b)%" }
        return t
    }
}
