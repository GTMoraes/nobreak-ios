import Foundation

// A conta do gráfico que arrasta e dá zoom: que pedaço do histórico está na tela, os pontos, as horas embaixo e a
// escala do lado. Só Foundation, sem nada de tela, para dar para testar fora do iPhone.

/// Até onde o gráfico pode ir (segundos desde 1970).
struct LimitesHist: Equatable {
    var primeiro: TimeInterval   // o registro mais velho no iPhone
    var agora: TimeInterval
}

/// O pedaço do histórico que está na tela. Os três gráficos usam o mesmo, por isso andam juntos.
struct JanelaHist: Equatable {
    /// O histórico tem um ponto por minuto: mais perto que isto não mostra nada a mais.
    static let menor: TimeInterval = 10 * 60
    static let maior: TimeInterval = 7 * 86400

    var duracao: TimeInterval = 6 * 3600
    /// Onde termina; nil = acompanha o agora.
    private(set) var fimFixo: TimeInterval?

    var aoVivo: Bool { fimFixo == nil }

    func fim(_ l: LimitesHist) -> TimeInterval {
        guard let f = fimFixo else { return l.agora }
        return prende(f, l)
    }

    func inicio(_ l: LimitesHist) -> TimeInterval { fim(l) - duracao }

    /// Arrastar: `fracao` é quanto da largura do gráfico o dedo andou. Para a direita (positivo), volta no tempo.
    mutating func arrasta(_ fracao: Double, _ l: LimitesHist) {
        guard fracao.isFinite else { return }
        // só gruda no agora quem vai na direção dele: um arrasto devagar para trás tem de conseguir sair de lá
        termina(em: fim(l) - fracao * duracao, folga: fracao < 0 ? duracao * 0.005 : 0, l)
    }

    /// Pinça: o instante que estava em `de` (0 = esquerda, 1 = direita) fica debaixo dos dedos, agora em `para`.
    mutating func aproxima(_ escala: Double, de: Double, para: Double, _ l: LimitesHist) {
        guard escala.isFinite, escala > 0 else { return }
        let t = inicio(l) + de * duracao
        duracao = min(Self.maior, max(Self.menor, duracao / escala))
        termina(em: t + (1 - para) * duracao, folga: 0, l)
    }

    /// Botões 1 h, 6 h...: ao vivo, continua ao vivo. Parado (ou com um ponto marcado), o meio fica no lugar.
    mutating func mostra(_ d: TimeInterval, centro: TimeInterval?, _ l: LimitesHist) {
        let c = centro ?? inicio(l) + duracao / 2
        let parado = !aoVivo || centro != nil
        duracao = d
        if parado { termina(em: c + d / 2, folga: 0, l) }
    }

    mutating func voltaAoVivo() { fimFixo = nil }

    /// Encostou no agora (ou chegou a `folga` segundos dele): volta a acompanhar.
    private mutating func termina(em f: TimeInterval, folga: TimeInterval, _ l: LimitesHist) {
        let p = prende(f, l)
        fimFixo = p >= l.agora - folga ? nil : p
    }

    /// Nem depois do agora, nem antes do primeiro registro.
    private func prende(_ f: TimeInterval, _ l: LimitesHist) -> TimeInterval {
        min(l.agora, max(f, l.primeiro + duracao))
    }
}

/// Um ponto do gráfico: um minuto, ou alguns juntos com o zoom aberto (média, mínimo e máximo do grupo).
struct PontoHist: Equatable {
    var hora: TimeInterval       // o meio do grupo
    var entrada: Double?         // média; nil = na bateria o grupo todo
    var entMin = 0.0
    var entMax = 0.0
    var carga = 0.0
    var cargaMax = 0.0
    var bateria: Double?
    var naBateria = false
    /// Falta registro logo antes (o ESP estava desligado ou sem leitura): a linha não liga os dois.
    var separado = false
}

enum ContaGrafico {
    // MARK: registros

    /// Os registros com leitura de `ini` a `fim`. O histórico vem em ordem: acha as pontas sem percorrer tudo.
    static func pedaco(_ h: [RegHist], de ini: TimeInterval, a fim: TimeInterval) -> ArraySlice<RegHist> {
        func acha(_ minuto: Double) -> Int {
            var a = 0, b = h.count
            while a < b {
                let m = (a + b) / 2
                if Double(h[m].minuto) < minuto { a = m + 1 } else { b = m }
            }
            return a
        }
        let i = acha((ini / 60).rounded(.down)), f = acha((fim / 60).rounded(.down) + 1)
        return i < f ? h[i..<f] : []
    }

    /// Quantos minutos vão em cada ponto, para não passar de `cabem` pontos na tela.
    static func minutosPorPonto(_ duracao: TimeInterval, cabem: Int) -> Int {
        let passos = [1, 2, 3, 5, 10, 15, 20, 30, 60, 120]
        return passos.first { duracao / 60 / Double($0) <= Double(max(cabem, 1)) } ?? 120
    }

    /// Os pontos da tela, com um grupo a mais de cada lado (a linha sai pela borda em vez de parar antes dela). Os
    /// grupos seguem o relógio, não a borda da tela: assim o desenho não treme ao arrastar.
    static func pontos(_ h: [RegHist], de ini: TimeInterval, a fim: TimeInterval, minutos k: Int) -> [PontoHist] {
        let passo = Double(k * 60)
        let de = ((ini / passo).rounded(.down) - 1) * passo
        let ate = ((fim / passo).rounded(.down) + 2) * passo - 60
        var saida: [PontoHist] = []
        var grupo = -1, anterior = -2
        var p = PontoHist(hora: 0)
        var n = 0.0, nRede = 0.0, soma = 0.0, somaCarga = 0.0

        func fecha() {
            guard n > 0 else { return }
            p.carga = somaCarga / n
            if nRede > 0 { p.entrada = soma / nRede }
            saida.append(p)
            anterior = grupo
        }
        for r in pedaco(h, de: de, a: ate) where !r.semLeitura {
            let g = Int(r.minuto) / k
            if g != grupo {
                fecha()
                grupo = g
                p = PontoHist(hora: (Double(g) + 0.5) * passo)
                p.separado = g != anterior + 1
                n = 0; nRede = 0; soma = 0; somaCarga = 0
            }
            n += 1
            somaCarga += Double(r.cargaMed)
            p.cargaMax = max(p.cargaMax, Double(r.cargaMax))
            if r.entMed > 0 {
                p.entMin = nRede > 0 ? min(p.entMin, r.entMin) : r.entMin
                p.entMax = nRede > 0 ? max(p.entMax, r.entMax) : r.entMax
                nRede += 1
                soma += r.entMed
            }
            if r.batMin > 0 { p.bateria = min(p.bateria ?? r.batMin, r.batMin) }
            if r.naBateria { p.naBateria = true }
        }
        fecha()
        return saida
    }

    /// O registro mais perto de `t`; nil se não houver nenhum a até `tolerancia` segundos.
    static func registro(_ h: [RegHist], em t: TimeInterval, tolerancia: TimeInterval) -> RegHist? {
        pedaco(h, de: t - tolerancia - 60, a: t + tolerancia + 60)
            .filter { !$0.semLeitura }
            .map { ($0, abs(Double($0.minuto) * 60 + 30 - t)) }
            .filter { $0.1 <= tolerancia + 30 }
            .min { $0.1 < $1.1 }?.0
    }

    /// Os trechos na bateria. A hora certa, com segundos, vem dos eventos; sem o evento, vale o minuto do histórico.
    static func quedas(_ h: ArraySlice<RegHist>, eventos: [(tipo: UInt8, hora: TimeInterval, duracao: TimeInterval)],
                       agora: TimeInterval) -> [ClosedRange<TimeInterval>] {
        var saida: [ClosedRange<TimeInterval>] = []
        var aberta: TimeInterval?
        for e in eventos where e.hora > 0 {
            if e.tipo == 1 { aberta = nil }      // o ESP reiniciou no meio: o fim, só o histórico sabe
            if e.tipo == 2 { aberta = e.hora }
            if e.tipo == 3 {
                saida.append(max(0, e.hora - e.duracao)...e.hora)
                aberta = nil
            }
        }
        if let a = aberta, a < agora {
            let jaVoltou = h.last.map { !$0.naBateria && Double($0.minuto) * 60 > a + 60 } ?? false
            if !jaVoltou { saida.append(a...agora) }
        }

        var ini: UInt32?, ult: UInt32 = 0
        func fecha() {
            guard let i = ini else { return }
            let trecho = Double(i) * 60...(Double(ult) + 1) * 60
            if !saida.contains(where: { $0.overlaps(trecho) }) { saida.append(trecho) }
            ini = nil
        }
        for r in h {
            if r.naBateria, ini != nil, r.minuto == ult + 1 { ult = r.minuto; continue }
            fecha()
            if r.naBateria { ini = r.minuto; ult = r.minuto }
        }
        fecha()
        return saida.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Quantos segundos de `trechos` caem entre `ini` e `fim`.
    static func soma(_ trechos: [ClosedRange<TimeInterval>], de ini: TimeInterval, a fim: TimeInterval) -> TimeInterval {
        trechos.reduce(0) { $0 + max(0, min($1.upperBound, fim) - max($1.lowerBound, ini)) }
    }

    // MARK: escalas

    /// As horas marcadas embaixo: redondas no relógio de casa, e no máximo `cabem`.
    static func horas(de ini: TimeInterval, a fim: TimeInterval, cabem: Int, fuso: TimeInterval) -> (minutos: Int, horas: [TimeInterval]) {
        let passos = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720, 1440, 2880]
        let total = (fim - ini) / 60
        let m = passos.first { total / Double($0) <= Double(max(cabem, 1)) } ?? 2880
        let p = Double(m * 60)
        var t = ((ini + fuso) / p).rounded(.up) * p - fuso
        var saida: [TimeInterval] = []
        while t <= fim, saida.count < 50 {
            saida.append(t)
            t += p
        }
        return (m, saida)
    }

    /// Os valores marcados do lado: de 2 a 5 linhas, em números redondos.
    static func valores(de lo: Double, a hi: Double) -> [Double] {
        let passos = [0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 25, 50, 100]
        let p = passos.first { (hi - lo) / $0 <= 4.5 } ?? 100
        var v = (lo / p - 0.001).rounded(.up) * p + 0      // o + 0 tira o "-0"
        var saida: [Double] = []
        while v <= hi + p * 0.001, saida.count < 20 {
            saida.append(v)
            v += p
        }
        return saida
    }

    // MARK: textos

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return c
    }()

    static func hhmm(_ t: TimeInterval, fuso: TimeInterval) -> String {
        let s = Int((t + fuso).rounded(.down)) % 86400
        return doisDigitos(s / 3600) + ":" + doisDigitos(s % 3600 / 60)
    }

    static func diaMes(_ t: TimeInterval, fuso: TimeInterval) -> String {
        let c = utc.dateComponents([.day, .month], from: Date(timeIntervalSince1970: t + fuso))
        return doisDigitos(c.day ?? 0) + "/" + doisDigitos(c.month ?? 0)
    }

    /// Embaixo do gráfico: a hora; na virada do dia, a data.
    static func rotulo(_ t: TimeInterval, minutos: Int, fuso: TimeInterval) -> String {
        let s = Int((t + fuso).rounded()) % 86400
        return minutos >= 1440 || s == 0 ? diaMes(t, fuso: fuso) : hhmm(t, fuso: fuso)
    }

    /// "Hoje, 11:25 a 12:25"; "Ontem 14:05 a hoje 14:05"; "22/12, 14:05 a 15:20".
    static func periodo(de ini: TimeInterval, a fim: TimeInterval, agora: TimeInterval, fuso: TimeInterval) -> String {
        func dia(_ t: TimeInterval) -> Int { Int(((t + fuso) / 86400).rounded(.down)) }
        func nome(_ t: TimeInterval) -> String {
            switch dia(agora) - dia(t) {
            case 0: return "hoje"
            case 1: return "ontem"
            default: return diaMes(t, fuso: fuso)
            }
        }
        let texto = dia(ini) == dia(fim)
            ? nome(ini) + ", " + hhmm(ini, fuso: fuso) + " a " + hhmm(fim, fuso: fuso)
            : nome(ini) + " " + hhmm(ini, fuso: fuso) + " a " + nome(fim) + " " + hhmm(fim, fuso: fuso)
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    private static func doisDigitos(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
