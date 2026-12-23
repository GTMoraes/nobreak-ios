import SwiftUI

struct PainelView: View {
    @Environment(Nobreak.self) private var nobreak
    @Binding var aba: Int

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        cabecalho
                        if let e = nobreak.estado {
                            situacao(e)
                            entrada(e)
                            HStack(alignment: .top, spacing: 16) {
                                bateria(e)
                                consumo(e)
                            }
                            .fixedSize(horizontal: false, vertical: true)      // os dois com a altura do maior
                            if e.naBateria { saida(e) }
                            ultimosEventos
                            rodape(e)
                        } else {
                            semDados
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .refreshable {
                if let k = Chaveiro.chave, !nobreak.conectadoPorBluetooth { await nobreak.leInternet(k) }
            }
            .navigationTitle("Nobreak")
            .telaEscura()
        }
    }

    // MARK: partes

    private var cabecalho: some View {
        HStack(spacing: 10) {
            Image(systemName: iconeConexao)
            Text(textoConexao).font(.subheadline.weight(.semibold))
            Spacer()
            if let t = nobreak.atualizadoEm {
                Text(t, style: .time).font(.caption).foregroundStyle(Tema.texto2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }

    private var iconeConexao: String {
        switch nobreak.origem {
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        case .internet: return "globe"
        case .nenhuma: return nobreak.ble == .desligado ? "antenna.radiowaves.left.and.right.slash" : "magnifyingglass"
        }
    }

    private var textoConexao: String {
        switch nobreak.origem {
        case .bluetooth: return "Pelo Bluetooth"
        case .internet: return nobreak.workerOnline ? "Pela internet" : "Pela internet (sem notícia do ESP)"
        case .nenhuma:
            if let erro = nobreak.internetErro, nobreak.ble != .conectado { return erro }
            return nobreak.ble.texto
        }
    }

    private func situacao(_ e: EstadoNobreak) -> some View {
        let (texto, cor, icone) = resumo(e)
        return HStack(spacing: 12) {
            Image(systemName: icone)
                .font(.title2)
                .foregroundStyle(cor)
            VStack(alignment: .leading, spacing: 2) {
                Text(texto).font(.title3.weight(.semibold))
                if let extra = detalheSituacao(e) {
                    Text(extra).font(.subheadline).foregroundStyle(Tema.texto2)
                }
            }
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(cor.opacity(0.25)), in: .rect(cornerRadius: 24))
    }

    private func resumo(_ e: EstadoNobreak) -> (String, Color, String) {
        if nobreak.origem == .internet && !nobreak.workerOnline {
            return ("Sem notícia do ESP " + Fmt.faz(nobreak.workerRecebido), Tema.vermelho, "wifi.exclamationmark")
        }
        if !e.temLeitura { return ("Esperando a primeira leitura", Tema.texto2, "hourglass") }
        if !e.comunicacao { return ("O nobreak não responde", Tema.vermelho, "cable.connector.slash") }
        if e.naBateria { return ("Na bateria há \(Fmt.duracao(e.naBateriaS))", Tema.laranja, "bolt.slash.fill") }
        if e.falha { return ("Falha interna do nobreak", Tema.vermelho, "exclamationmark.octagon.fill") }
        if e.sobrecarga { return ("Sobrecarga", Tema.vermelho, "flame.fill") }
        if e.redeBaixa { return ("Na rede, tensão baixa", Tema.laranja, "arrow.down.circle.fill") }
        if e.redeAlta { return ("Na rede, tensão alta", Tema.laranja, "arrow.up.circle.fill") }
        return ("Na rede", Tema.verde, "bolt.fill")
    }

    private func detalheSituacao(_ e: EstadoNobreak) -> String? {
        if e.naBateria {
            if e.bateriaBaixa { return "Bateria crítica" }
            if let p = e.bateriaPct {
                return "Bateria \(p)%" + (e.autonomiaTexto.map { " · autonomia \($0)" } ?? "")
            }
            return "Saída \(Fmt.n(e.saida, 0)) V"
        }
        if !e.comunicacao, e.temLeitura { return "Última leitura há \(Fmt.duracao(e.idadeLeitura))" }
        return nil
    }

    private func entrada(_ e: EstadoNobreak) -> some View {
        Cartao(titulo: "Entrada (rede)", icone: "powerplug") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(e.naBateria ? "--" : Fmt.n(e.entrada, 0))
                    .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text("V").font(.title2.weight(.semibold)).foregroundStyle(Tema.texto2)
                Spacer()
                if !e.naBateria {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Fmt.n(e.freq)) Hz").font(.subheadline.monospacedDigit())
                        Text("Q1 \(Fmt.n(e.entradaBruta, 0))").font(.caption).foregroundStyle(Tema.texto2)
                    }
                }
            }
            if let a = nobreak.ajustes, !e.naBateria {
                faixaRede(e.entrada, a)
            }
        }
    }

    /// Onde a tensão está entre os limites (191 a 233 V por padrão).
    private func faixaRede(_ v: Double, _ a: Ajustes) -> some View {
        let lo = Double(a.redeMin) - 15, hi = Double(a.redeMax) + 15
        let pos = min(max((v - lo) / (hi - lo), 0), 1)
        let ini = (Double(a.redeMin) - lo) / (hi - lo), fim = (Double(a.redeMax) - lo) / (hi - lo)
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Tema.vermelho.opacity(0.35))
                Capsule().fill(Tema.verde.opacity(0.45))
                    .frame(width: g.size.width * (fim - ini))
                    .offset(x: g.size.width * ini)
                Circle().fill(.white).frame(width: 12, height: 12)
                    .offset(x: g.size.width * pos - 6)
            }
        }
        .frame(height: 12)
        .overlay(alignment: .bottom) {
            HStack {
                Text("\(a.redeMin) V")
                Spacer()
                Text("\(a.redeMax) V")
            }
            .font(.caption2)
            .foregroundStyle(Tema.texto2)
            .offset(y: 16)
        }
        .padding(.bottom, 14)
    }

    /// Consumo em W (o "carga" do nobreak): a % fica de apoio, com a barra até 100%.
    private func consumo(_ e: EstadoNobreak) -> some View {
        let limite = nobreak.ajustes?.sobrecarga ?? 80
        let cor = e.carga >= limite ? Tema.vermelho : (e.carga >= limite - 20 ? Tema.laranja : Tema.verde)
        return CartaoMedida(
            titulo: "Consumo", icone: "gauge.with.dots.needle.33percent",
            valor: e.cargaTexto,
            linha: "\(e.carga)% do nobreak",
            fracao: min(Double(e.carga) / 100, 1), cor: cor,
            // na recarga o nobreak soma o carregador à leitura (visto em 20 e 22/12)
            nota: e.recarregando && !e.naBateria ? "inclui a recarga" : "sobrecarga em \(limite)%")
    }

    /// Carga estimada da bateria (firmware 1.0.4 em diante); antes disso, a tensão.
    private func bateria(_ e: EstadoNobreak) -> some View {
        guard let p = e.bateriaPct else {
            return CartaoMedida(
                titulo: "Bateria", icone: iconeBateria(e),
                valor: "\(Fmt.n(e.batBanco)) V", corValor: e.bateriaBaixa ? Tema.vermelho : .primary,
                linha: "\(Fmt.n(e.batUnidade, 2)) V por bateria",
                fracao: nil, cor: Tema.verde,
                nota: "a % vem no firmware 1.0.4")
        }
        let noLimite = e.bateriaBaixa || p <= (nobreak.ajustes?.avisoBat ?? 20)
        let situacao = e.naBateria ? "estimativa" : (e.recarregando ? "recarregando" : "carregada")
        return CartaoMedida(
            titulo: "Bateria", icone: iconeBateria(e),
            valor: "\(p)%", corValor: noLimite ? Tema.vermelho : .primary,
            linha: e.autonomiaTexto.map { "autonomia \($0)" } ?? "autonomia: calculando",
            fracao: Double(p) / 100, cor: noLimite ? Tema.vermelho : (p <= 40 ? Tema.laranja : Tema.verde),
            nota: "\(situacao) · \(Fmt.n(e.batBanco)) V")
    }

    private func iconeBateria(_ e: EstadoNobreak) -> String {
        if !e.naBateria { return "battery.100percent.bolt" }
        guard let p = e.bateriaPct else { return "battery.50percent" }
        switch p {
        case 76...: return "battery.100percent"
        case 51...75: return "battery.75percent"
        case 26...50: return "battery.50percent"
        case 11...25: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private func saida(_ e: EstadoNobreak) -> some View {
        Cartao(titulo: "Saída (inversor)", icone: "powerplug.fill") {
            LinhaInfo(rotulo: "Tensão", valor: "\(Fmt.n(e.saida, 0)) V")
            LinhaInfo(rotulo: "Na bateria há", valor: Fmt.duracao(e.naBateriaS))
        }
    }

    private var ultimosEventos: some View {
        Cartao(titulo: "Últimos eventos", icone: "list.bullet.rectangle") {
            let ultimos = Array(nobreak.eventos.suffix(4).reversed())
            if ultimos.isEmpty {
                Text("Nenhum ainda.").font(.subheadline).foregroundStyle(Tema.texto2)
            }
            ForEach(ultimos) { ev in
                LinhaEvento(e: ev, compacta: true)
                if ev.id != ultimos.last?.id { Divider().opacity(0.4) }
            }
            if nobreak.eventos.count > 4 {
                Button("Ver todos") { aba = 2 }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func rodape(_ e: EstadoNobreak) -> some View {
        VStack(spacing: 4) {
            Text("Firmware \(e.versaoFirmware) · ESP ligado há \(Fmt.duracao(e.uptime)) · leitura a cada \(e.intervalo) s")
            Text("App build \(BuildInfo.run) · \(BuildInfo.commit)")
        }
        .font(.caption2)
        .foregroundStyle(Tema.texto2)
        .frame(maxWidth: .infinity)
    }

    private var semDados: some View {
        Cartao(titulo: "Procurando o nobreak", icone: "magnifyingglass") {
            Text(nobreak.temChave
                 ? "Perto do nobreak, o app conecta pelo Bluetooth. Longe, lê pelo Worker (precisa de internet)."
                 : "Perto do nobreak, o app conecta pelo Bluetooth. Para ler de longe, configure a chave em Ajustes.")
                .font(.subheadline)
                .foregroundStyle(Tema.texto2)
            if let erro = nobreak.internetErro {
                Text(erro).font(.caption).foregroundStyle(Tema.laranja)
            }
        }
    }
}

/// Bateria e Consumo, lado a lado no Painel: as mesmas linhas nos dois, para os cartões saírem iguais.
private struct CartaoMedida: View {
    let titulo: String
    let icone: String
    let valor: String
    var corValor: Color = .primary
    let linha: String
    let fracao: Double?      // nil: sem barra, mas com o lugar dela
    let cor: Color
    let nota: String

    var body: some View {
        Cartao(titulo: titulo, icone: icone, preenche: true) {
            ZStack(alignment: .leading) {
                Text("0").hidden()      // segura a altura da linha quando o valor encolhe para caber
                Text(valor)
                    .foregroundStyle(corValor)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
            }
            .font(.title.weight(.bold).monospacedDigit())
            Text(linha)
                .font(.caption)
                .foregroundStyle(Tema.texto2)
                .minimumScaleFactor(0.8)
            ProgressView(value: fracao ?? 0)
                .tint(cor)
                .opacity(fracao == nil ? 0 : 1)
            Text(nota)
                .font(.caption2)
                .foregroundStyle(Tema.texto2)
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
    }
}

/// Uma linha de evento (lista e painel).
struct LinhaEvento: View {
    let e: Evento
    var compacta = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: e.icone)
                .foregroundStyle(e.cor)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(e.titulo).font(.body.weight(.semibold))
                    Spacer()
                    Text(Fmt.hora(e.data)).font(.caption.monospacedDigit()).foregroundStyle(Tema.texto2)
                }
                Text(e.detalhe)
                    .font(.caption)
                    .foregroundStyle(Tema.texto2)
                    .lineLimit(compacta ? 2 : nil)
            }
        }
    }
}
