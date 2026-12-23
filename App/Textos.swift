import SwiftUI

// Textos dos eventos: na lista, nos avisos do app e no painel. Os mesmos do Bark (worker.js).

extension Evento {
    var porBateria: String { Fmt.n(batBanco / 6, 2) }

    var titulo: String {
        switch tipo {
        case 1: return "Monitor iniciado"
        case 2: return "Queda de energia"
        case 3: return "Energia voltou"
        case 4: return "Bateria crítica"
        case 5: return "Bateria fora da faixa crítica"
        case 6: return "Nobreak sobrecarregado"
        case 7: return "Consumo normal"
        case 8: return "Tensão da rede baixa"
        case 9: return "Tensão da rede alta"
        case 10: return "Tensão da rede normal"
        case 11: return "Falha interna do nobreak"
        case 12: return "Falha interna saiu"
        case 13: return "Nobreak sem resposta"
        case 14: return "Nobreak respondeu de novo"
        case 15: return "Aviso de teste"
        case 16: return "Bateria em \(motivo)%"
        default: return "Evento \(tipo)"
        }
    }

    var detalhe: String {
        switch tipo {
        case 1:
            let m: String
            switch motivo {
            case 1: m = "ligou na energia"
            case 2: m = "botão de reset"
            case 3: m = "reinício pedido"
            case 4: m = "travou com erro"
            case 5, 6, 7: m = "cão de guarda"
            case 9: m = "queda de tensão na placa"
            case 11: m = "pela USB"
            default: m = "outro motivo"
            }
            return "ESP32 ligou (\(m)), boot \(extra)"
        case 2:
            var t = "Consumo em \(carga)% do nobreak"
            if entrada > 0 { t += " · rede antes \(Fmt.n(entrada, 0)) V" }
            if motivo == 1 { t += " · já estava na bateria quando o monitor ligou" }
            return t
        case 3:
            // 1.0.4: motivo = carga da bateria + 1 (0 = firmware antigo, que só mandava a menor tensão)
            if motivo > 0 { return "\(Fmt.duracao(duracao)) na bateria · bateria em \(Int(motivo) - 1)% · rede \(Fmt.n(entrada, 0)) V" }
            return "\(Fmt.duracao(duracao)) na bateria · menor tensão \(Fmt.n(Double(extra) / 10)) V · rede \(Fmt.n(entrada, 0)) V"
        case 4:
            return motivo == 2 ? "O nobreak acusou bateria baixa" : "O nobreak deve desligar em minutos · na bateria há \(Fmt.duracao(duracao))"
        case 5: return "A tensão voltou para cima do limite (\(porBateria) V por bateria)"
        case 6: return "Consumo ~\(Fmt.inteiro(extra)) W (\(carga)% do nobreak). Acima de 100% o nobreak corta."
        case 7: return "\(carga)% do nobreak · ficou \(Fmt.duracao(duracao)) acima do limite"
        case 8: return "Entrada \(Fmt.n(entrada, 0)) V, abaixo de \(extra) V (faixa crítica da ANEEL)"
        case 9: return "Entrada \(Fmt.n(entrada, 0)) V, acima de \(extra) V (faixa crítica da ANEEL)"
        case 10: return "Entrada \(Fmt.n(entrada, 0)) V · ficou \(Fmt.duracao(duracao)) fora da faixa"
        case 11: return "Bit de falha ligado no Q1 · consumo em \(carga)% do nobreak"
        case 12: return "Bit de falha desligou"
        case 13: return motivo == 2 ? "Chegam respostas, mas nenhuma é um Q1 válido" : "O nobreak parou de responder (DB9 solto ou nobreak desligado?)"
        case 14: return "Ficou \(Fmt.duracao(duracao)) sem resposta"
        case 15:
            let por = motivo == 1 ? "pelo app (Bluetooth)" : motivo == 2 ? "pelo app (internet)" : "no ESP32"
            return "Pedido \(por) · entrada \(Fmt.n(entrada, 0)) V"
        case 16:
            let aut = extra == 0xFFFF ? "" : "autonomia ~\(Fmt.duracao(extra * 60)) · "
            return aut + "na bateria há \(Fmt.duracao(duracao))"
        default: return ""
        }
    }

    var icone: String {
        switch tipo {
        case 1: return "power"
        case 2: return "bolt.slash.fill"
        case 3: return "bolt.fill"
        case 4: return "battery.25percent"
        case 5: return "battery.75percent"
        case 6: return "flame.fill"
        case 7: return "hand.thumbsup.fill"
        case 8: return "arrow.down.circle.fill"
        case 9: return "arrow.up.circle.fill"
        case 10: return "checkmark.circle.fill"
        case 11: return "exclamationmark.octagon.fill"
        case 12: return "checkmark.octagon.fill"
        case 13: return "cable.connector.slash"
        case 14: return "cable.connector"
        case 15: return "testtube.2"
        case 16: return "battery.25percent"
        default: return "circle"
        }
    }

    var cor: Color {
        switch tipo {
        case 2, 8, 9, 16: return Tema.laranja
        case 4, 6, 11, 13: return Tema.vermelho
        case 3, 10, 14: return Tema.verde
        case 15: return Tema.acento
        default: return Tema.texto2
        }
    }

    /// Toca pelo Bark, mesmo com o iPhone no silencioso; os outros vêm pelo push do app (1.6). A mesma lista do
    /// worker.js (URGENTES).
    var urgente: Bool { [2, 3, 4, 6, 11, 13, 16].contains(tipo) }

    /// O que precisa estar ligado em Ajustes para este aviso sair (worker.js, GRUPOS).
    var gruposPush: [GrupoPush] {
        switch tipo {
        case 1: return [.monitor]
        case 8, 9: return [.rede]
        case 10: return [.rede, .normal]
        case 5, 7, 12, 14: return [.normal]
        default: return []
        }
    }

    /// A categoria do evento (o filtro da aba Eventos).
    var grupo: GrupoAviso {
        switch tipo {
        case 2, 3: return .energia
        case 4, 5, 16: return .bateria
        case 6, 7: return .carga
        case 8, 9, 10: return .rede
        case 11, 12: return .falha
        case 13, 14: return .comunicacao
        case 15: return .teste
        default: return .monitor
        }
    }
}

enum GrupoAviso: String, CaseIterable, Identifiable {
    case energia, bateria, carga, rede, falha, comunicacao, monitor, teste

    var id: String { rawValue }
}

/// Os avisos que vêm pelo push do app (1.6), para ligar e desligar em Ajustes. Os nomes são os que o Worker conhece.
enum GrupoPush: String, CaseIterable, Identifiable {
    case versao, semNoticia, rede, normal, monitor

    var id: String { rawValue }

    var nome: String {
        switch self {
        case .versao: return "Versão nova do app"
        case .semNoticia: return "Sem notícia do monitor"
        case .rede: return "Tensão da rede baixa ou alta"
        case .normal: return "O que voltou ao normal"
        case .monitor: return "ESP32 reiniciou"
        }
    }

    var chave: String { "push." + rawValue }
    var ligado: Bool { UserDefaults.standard.object(forKey: chave) as? Bool ?? true }
}
