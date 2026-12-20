import CoreBluetooth
import CryptoKit
import Foundation

// Os mesmos formatos do firmware (nucleo.h) e do Worker. Tudo little-endian. Ver PROTOCOLO.md.

enum UUIDs {
    static let servico = CBUUID(string: "C7360001-307E-4F0B-99FA-984CDD9FE1BB")
    static let estado = CBUUID(string: "C7360002-307E-4F0B-99FA-984CDD9FE1BB")
    static let evento = CBUUID(string: "C7360003-307E-4F0B-99FA-984CDD9FE1BB")
    static let comando = CBUUID(string: "C7360004-307E-4F0B-99FA-984CDD9FE1BB")
    static let resposta = CBUUID(string: "C7360005-307E-4F0B-99FA-984CDD9FE1BB")
}

// MARK: - bytes

extension Data {
    func u8(_ o: Int) -> UInt8 { o >= 0 && o < count ? self[startIndex + o] : 0 }
    func u16(_ o: Int) -> UInt16 { UInt16(u8(o)) | (UInt16(u8(o + 1)) << 8) }
    func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | (UInt32(u16(o + 2)) << 16) }
    func u64(_ o: Int) -> UInt64 { UInt64(u32(o)) | (UInt64(u32(o + 4)) << 32) }
    func i8(_ o: Int) -> Int8 { Int8(bitPattern: u8(o)) }
    func pedaco(_ o: Int, _ n: Int) -> Data {
        let a = Swift.max(0, Swift.min(o, count)), b = Swift.max(a, Swift.min(o + n, count))
        return Data(self[(startIndex + a)..<(startIndex + b)])
    }

    mutating func p16(_ v: UInt16) {
        append(UInt8(v & 0xFF))
        append(UInt8(v >> 8))
    }
    mutating func p32(_ v: UInt32) {
        for i in 0..<4 { append(UInt8((v >> UInt32(8 * i)) & 0xFF)) }
    }
    mutating func p64(_ v: UInt64) {
        for i in 0..<8 { append(UInt8((v >> UInt64(8 * i)) & 0xFF)) }
    }

    var hex: String { map { String(format: "%02x", $0) }.joined() }

    init?(hex h: String) {
        let t = h.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.count % 2 == 0, t.allSatisfy(\.isHexDigit) else { return nil }
        var d = Data()
        var i = t.startIndex
        while i < t.endIndex {
            let j = t.index(i, offsetBy: 2)
            guard let b = UInt8(t[i..<j], radix: 16) else { return nil }
            d.append(b)
            i = j
        }
        self = d
    }
}

// MARK: - estado (60 bytes no 1.0.0, 64 do 1.0.1 ao 1.0.3, 68 desde o 1.0.4)

struct EstadoNobreak: Equatable {
    var naBateria = false, comunicacao = false, bateriaBaixa = false, sobrecarga = false
    var redeBaixa = false, redeAlta = false, falha = false, temLeitura = false
    var wifi = false, worker = false, horaCerta = false, chave = false, wifiConfigurado = false
    var janela = false, bluetooth = false
    var bits: UInt8 = 0
    var consultas = 0
    var entrada = 0.0, entradaBruta = 0.0, saida = 0.0
    var carga = 0, intervalo = 2, cargaW = 0
    var freq = 0.0, batBruta = 0.0, batBanco = 0.0, batUnidade = 0.0
    var hora: UInt32 = 0
    var naBateriaS = 0, uptime = 0, validas = 0, falhas = 0
    var ultimoEvento: UInt32 = 0
    var batMin = 0.0
    var rssi = 0, ultimaFalha = 0, firmware = 0
    var ultimoMinuto: UInt32 = 0
    var idadeLeitura = 0
    /// 1.0.1 em diante (estado de 64 bytes): W = cargaBase + carga% x w100 / 100.
    var cargaBase: Int?
    var w100: Int?
    /// 1.0.4 em diante (68 bytes): carga estimada da bateria e autonomia em minutos
    /// (na rede: quanto duraria se faltasse energia agora, no consumo de agora).
    var bateriaPct: Int?
    var autonomiaMin: Int?
    var recarregando = false
    var bateriaPelaTensao = false

    init?(_ d: Data) {
        guard d.count >= 60, d.u8(0) == 1 else { return nil }  // 60 bytes até o 1.0.0; 64 a partir do 1.0.1
        let f = d.u8(1), f2 = d.u8(2)
        naBateria = f & 1 != 0
        comunicacao = f & 2 != 0
        bateriaBaixa = f & 4 != 0
        sobrecarga = f & 8 != 0
        redeBaixa = f & 16 != 0
        redeAlta = f & 32 != 0
        falha = f & 64 != 0
        temLeitura = f & 128 != 0
        wifi = f2 & 1 != 0
        worker = f2 & 2 != 0
        horaCerta = f2 & 4 != 0
        chave = f2 & 8 != 0
        wifiConfigurado = f2 & 16 != 0
        janela = f2 & 32 != 0
        bluetooth = f2 & 64 != 0
        bits = d.u8(3)
        consultas = Int(d.u16(4))
        entrada = Double(d.u16(6)) / 10
        entradaBruta = Double(d.u16(8)) / 10
        saida = Double(d.u16(10)) / 10
        carga = Int(d.u8(12))
        intervalo = Int(d.u8(13))
        cargaW = Int(d.u16(14))
        freq = Double(d.u16(16)) / 10
        batBruta = Double(d.u16(18)) / 100
        batBanco = Double(d.u16(20)) / 10
        batUnidade = Double(d.u16(22)) / 100
        hora = d.u32(24)
        naBateriaS = Int(d.u32(28))
        uptime = Int(d.u32(32))
        validas = Int(d.u32(36))
        falhas = Int(d.u32(40))
        ultimoEvento = d.u32(44)
        batMin = Double(d.u16(48)) / 10
        rssi = Int(d.i8(50))
        ultimaFalha = Int(d.u8(51))
        firmware = Int(d.u16(52))
        ultimoMinuto = d.u32(54)
        idadeLeitura = Int(d.u16(58))
        if d.count >= 64 {
            cargaBase = Int(d.u16(60))
            w100 = Int(d.u16(62))
        }
        if d.count >= 68 {
            let p = Int(d.u8(64)), f3 = d.u8(65), a = Int(d.u16(66))
            bateriaPct = p <= 100 ? p : nil
            recarregando = f3 & 1 != 0
            bateriaPelaTensao = f3 & 2 != 0
            autonomiaMin = a == 0xFFFF ? nil : a
        }
    }

    /// "~1 h 10 min" (nil se o firmware não estima).
    var autonomiaTexto: String? { autonomiaMin.map { "~" + Fmt.duracao($0 * 60) } }

    var versaoFirmware: String { String(format: "%d.%02d", firmware / 100, firmware % 100) }

    /// Até 3% o KP-594 não separa as cargas pequenas (testes de 19/12): aí o W é só um teto.
    static let cargaCegaPct = 3
    var cargaCega: Bool { cargaBase != nil && carga <= Self.cargaCegaPct }

    /// Consumo: "~785 W", ou "até ~203 W" quando o nobreak não consegue medir.
    var cargaTexto: String {
        if cargaCega, let b = cargaBase, let w = w100 {
            return "até ~" + Fmt.inteiro(Int((Double(b) + Double(Self.cargaCegaPct * w) / 100).rounded())) + " W"
        }
        return "~" + Fmt.inteiro(cargaW) + " W"
    }
}

// MARK: - evento (28 bytes)

struct Evento: Codable, Identifiable, Equatable {
    var id: UInt32
    var tipo: UInt8
    var motivo: UInt8
    var hora: UInt32
    var uptime: UInt32
    var entrada: Double
    var batBanco: Double
    var carga: Int
    var bits: UInt8
    var duracao: Int
    var extra: Int
    var saida: Double

    init?(_ d: Data) {
        guard d.count >= 28 else { return nil }
        id = d.u32(0)
        tipo = d.u8(4)
        motivo = d.u8(5)
        hora = d.u32(6)
        uptime = d.u32(10)
        entrada = Double(d.u16(14)) / 10
        batBanco = Double(d.u16(16)) / 10
        carga = Int(d.u8(18))
        bits = d.u8(19)
        duracao = Int(d.u32(20))
        extra = Int(d.u16(24))
        saida = Double(d.u16(26)) / 10
    }

    var data: Date? { hora > 0 ? Date(timeIntervalSince1970: TimeInterval(hora)) : nil }
}

// MARK: - histórico (16 bytes por minuto)

struct RegHist: Equatable, Identifiable {
    var minuto: UInt32
    var entMed: Double, entMin: Double, entMax: Double
    var cargaMed: Int, cargaMax: Int
    var batMin: Double
    var flags: UInt8
    var leituras: Int

    var id: UInt32 { minuto }
    var data: Date { Date(timeIntervalSince1970: TimeInterval(minuto) * 60) }
    var naBateria: Bool { flags & 1 != 0 }
    var semLeitura: Bool { flags & 32 != 0 }

    init?(_ d: Data) {
        guard d.count >= 16 else { return nil }
        minuto = d.u32(0)
        entMed = Double(d.u16(4)) / 10
        entMin = Double(d.u16(6)) / 10
        entMax = Double(d.u16(8)) / 10
        cargaMed = Int(d.u8(10))
        cargaMax = Int(d.u8(11))
        batMin = Double(d.u16(12)) / 10
        flags = d.u8(14)
        leituras = Int(d.u8(15))
    }

    /// Os mesmos 16 bytes do ESP (para guardar no iPhone).
    var dados: Data {
        var d = Data()
        d.p32(minuto)
        d.p16(UInt16(clamping: Int((entMed * 10).rounded())))
        d.p16(UInt16(clamping: Int((entMin * 10).rounded())))
        d.p16(UInt16(clamping: Int((entMax * 10).rounded())))
        d.append(UInt8(clamping: cargaMed))
        d.append(UInt8(clamping: cargaMax))
        d.p16(UInt16(clamping: Int((batMin * 10).rounded())))
        d.append(flags)
        d.append(UInt8(clamping: leituras))
        return d
    }

    static func lista(_ d: Data) -> [RegHist] {
        stride(from: 0, to: d.count - 15, by: 16).compactMap { RegHist(d.pedaco($0, 16)) }
            .filter { $0.minuto & 0x8000_0000 == 0 }
    }
}

// MARK: - ajustes (19 bytes; 15 no firmware 1.0.0, 17 do 1.0.1 ao 1.0.3)

struct Ajustes: Equatable {
    var fator = 0.821
    var w100 = 1765
    /// W que o nobreak não enxerga: W = cargaBase + carga% x w100 / 100 (1.0.1 em diante).
    var cargaBase = 150
    var batBaixa = 11.0
    var sobrecarga = 80
    var redeMin = 191
    var redeMax = 233
    var intervalo = 2
    var escala = 18.0
    var baterias = 6
    /// 1.0.4: Ah de cada bateria (para a porcentagem) e o aviso de bateria no limite.
    var ahBateria = 7
    var avisoBat = 20
    /// O firmware conhece os dois campos acima (respondeu com 19 bytes).
    var temBateria = false

    init() {}

    init?(_ d: Data) {
        guard d.count >= 15 else { return nil }
        fator = Double(d.u16(0)) / 10000
        w100 = Int(d.u16(2))
        batBaixa = Double(d.u16(4)) / 100
        sobrecarga = Int(d.u8(6))
        redeMin = Int(d.u16(7))
        redeMax = Int(d.u16(9))
        intervalo = Int(d.u8(11))
        escala = Double(d.u16(12)) / 100
        baterias = Int(d.u8(14))
        if d.count >= 17 { cargaBase = Int(d.u16(15)) }
        if d.count >= 19 {
            ahBateria = Int(d.u8(17))
            avisoBat = Int(d.u8(18))
            temBateria = true
        }
    }

    var dados: Data {
        var d = Data()
        d.p16(UInt16(clamping: Int((fator * 10000).rounded())))
        d.p16(UInt16(clamping: w100))
        d.p16(UInt16(clamping: Int((batBaixa * 100).rounded())))
        d.append(UInt8(clamping: sobrecarga))
        d.p16(UInt16(clamping: redeMin))
        d.p16(UInt16(clamping: redeMax))
        d.append(UInt8(clamping: intervalo))
        d.p16(UInt16(clamping: Int((escala * 100).rounded())))
        d.append(UInt8(clamping: baterias))
        d.p16(UInt16(clamping: cargaBase))
        // firmware antigo (17 bytes): manda só o que ele conhece
        if temBateria {
            d.append(UInt8(clamping: ahBateria))
            d.append(UInt8(clamping: avisoBat))
        }
        return d
    }

    /// As mesmas faixas que o ESP aceita.
    var problema: String? {
        if !(0.5...1.5).contains(fator) { return "O fator da entrada vai de 0,5 a 1,5." }
        if !(300...6000).contains(w100) { return "W com 100% de carga vai de 300 a 6000." }
        if !(0...1000).contains(cargaBase) { return "A carga que o nobreak não vê vai de 0 a 1000 W." }
        if !(9.5...12.8).contains(batBaixa) { return "Bateria baixa vai de 9,5 a 12,8 V por bateria." }
        if !(30...110).contains(sobrecarga) { return "Sobrecarga vai de 30% a 110%." }
        if !(120...215).contains(redeMin) { return "Rede mínima vai de 120 a 215 V." }
        if !(225...270).contains(redeMax) { return "Rede máxima vai de 225 a 270 V." }
        if !(1...10).contains(intervalo) { return "O intervalo vai de 1 a 10 s." }
        if !(1...200).contains(ahBateria) { return "A bateria vai de 1 a 200 Ah." }
        if !(5...60).contains(avisoBat) { return "O aviso de bateria vai de 5% a 60%." }
        return nil
    }
}

// MARK: - comandos

enum Cmd: UInt8 {
    case info = 0x01, ajustesLer = 0x02, eventos = 0x03, hist = 0x04, wifiLista = 0x05, log = 0x06
    case ajustes = 0x10, wifi = 0x11, wifiEsquecer = 0x12, url = 0x13, hora = 0x14
    case teste = 0x20, reiniciar = 0x21, janela = 0x22, chave = 0x30

    /// Comandos que o ESP só aceita pelo Bluetooth.
    var soBluetooth: Bool { [.wifi, .wifiEsquecer, .url, .chave, .janela].contains(self) }
    /// Os de leitura vão sem assinatura (o log, 06, desde o firmware 1.0.3).
    var livre: Bool { rawValue <= 0x06 }
}

enum Comandos {
    /// 5A | cmd | len | dados
    static func livre(_ c: Cmd, _ dados: Data = Data()) -> Data {
        var d = Data([0x5A, c.rawValue, UInt8(dados.count)])
        d.append(dados)
        return d
    }

    /// A5 | seq | cmd | len | dados | HMAC-SHA256("NBC1" + seq + cmd + len + dados)
    static func assinado(_ c: Cmd, _ dados: Data, chave: Data, seq: UInt64) -> Data {
        var corpo = Data()
        corpo.p64(seq)
        corpo.append(c.rawValue)
        corpo.append(UInt8(dados.count))
        corpo.append(dados)
        var assinar = Data("NBC1".utf8)
        assinar.append(corpo)
        let mac = HMAC<SHA256>.authenticationCode(for: assinar, using: SymmetricKey(data: chave))
        var d = Data([0xA5])
        d.append(corpo)
        d.append(Data(mac))
        return d
    }

    static func u32(_ v: UInt32) -> Data {
        var d = Data()
        d.p32(v)
        return d
    }

    /// Status da resposta (cmd | status | parte | dados).
    static func textoStatus(_ s: UInt8) -> String {
        switch s {
        case 0x00, 0x02: return "ok"
        case 0x10: return "formato errado"
        case 0x11: return "assinatura errada: a chave do app não é a do nobreak"
        case 0x12: return "comando repetido (relógio do iPhone atrasado?)"
        case 0x13: return "o nobreak ainda não tem chave"
        case 0x14: return "precisa da chave do nobreak"
        case 0x15: return "valor fora da faixa"
        case 0x16: return "a janela de manutenção está fechada"
        case 0x17: return "o nobreak não conhece esse comando (firmware antigo?)"
        case 0x19: return "o nobreak não conseguiu"
        case 0x1A: return "esse comando só vale pelo Bluetooth"
        case 0xFE: return "o nobreak não respondeu a tempo"
        case 0xFF: return "o Bluetooth caiu antes de o comando chegar"
        default: return String(format: "erro 0x%02X", s)
        }
    }
}

/// Token de leitura do Worker: hex(HMAC(chave, "leitura")).
func tokenLeitura(_ chave: Data) -> String {
    Data(HMAC<SHA256>.authenticationCode(for: Data("leitura".utf8), using: SymmetricKey(data: chave))).hex
}
