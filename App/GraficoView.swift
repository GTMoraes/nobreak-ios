import SwiftUI
import UIKit

/// Histórico por minuto: entrada (faixa mínima e máxima e a média), consumo e bateria. Os três andam juntos: arrastar
/// percorre as horas, a pinça aproxima ou afasta, o toque mostra o valor daquele minuto. O tempo na bateria aparece em
/// laranja e os eventos, com o ícone deles.
struct GraficoView: View {
    @Environment(Nobreak.self) private var nobreak
    @State private var janela = JanelaHist()
    /// O instante tocado.
    @State private var marca: TimeInterval?

    private let periodos: [TimeInterval] = [3600, 6 * 3600, 86400, 2 * 86400, 7 * 86400]

    private func nome(_ d: TimeInterval) -> String { d > 2 * 86400 ? "\(Int(d / 86400)) d" : "\(Int(d / 3600)) h" }

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        // com o zoom da pinça, nenhum botão fica marcado
                        Picker("Período", selection: periodo) {
                            ForEach(periodos, id: \.self) { d in Text(nome(d)).tag(d) }
                        }
                        .pickerStyle(.segmented)

                        if nobreak.hist.isEmpty {
                            Cartao(titulo: "Sem histórico ainda", icone: "chart.xyaxis.line") {
                                Text("O ESP guarda um registro por minuto (48 h). O app baixa pelo Bluetooth ao conectar, ou pelo Worker de longe.")
                                    .font(.subheadline)
                                    .foregroundStyle(Tema.texto2)
                            }
                        } else {
                            let t = tela
                            onde(t)
                            graficoEntrada(t)
                            graficoConsumo(t)
                            graficoBateria(t)
                            resumo(t)
                            eventosDoPeriodo(t)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Gráfico")
            .telaEscura()
        }
    }

    // MARK: o que está na tela

    /// Tudo o que os três gráficos desenham neste quadro.
    struct Tela {
        var ini: TimeInterval
        var fim: TimeInterval
        var agora: TimeInterval
        var fuso: TimeInterval
        var pontos: [PontoHist]
        var registros: ArraySlice<RegHist>
        var quedas: [ClosedRange<TimeInterval>]
        var eventos: [Evento]
        /// O registro do instante tocado e a hora dele, se estiver na tela.
        var marcado: RegHist?
        var marca: TimeInterval?
    }

    private var limites: LimitesHist {
        let agora = Date().timeIntervalSince1970
        return LimitesHist(primeiro: nobreak.hist.first.map { Double($0.minuto) * 60 } ?? agora, agora: agora)
    }

    private var tela: Tela {
        let l = limites
        let ini = janela.inicio(l), fim = janela.fim(l)
        let fuso = Double(TimeZone(identifier: "America/Recife")?.secondsFromGMT() ?? -10800)
        let h = nobreak.hist
        let registros = ContaGrafico.pedaco(h, de: ini, a: fim)
        let minutos = ContaGrafico.minutosPorPonto(janela.duracao, cabem: 220)
        let quedas = ContaGrafico.quedas(
            registros,
            eventos: nobreak.eventos.map { ($0.tipo, TimeInterval($0.hora), TimeInterval($0.duracao)) },
            agora: l.agora)
        let naTela = marca.flatMap { $0 >= ini && $0 <= fim ? $0 : nil }
        return Tela(
            ini: ini, fim: fim, agora: l.agora, fuso: fuso,
            pontos: ContaGrafico.pontos(h, de: ini, a: fim, minutos: minutos),
            registros: registros,
            quedas: quedas,
            eventos: nobreak.eventos.filter { TimeInterval($0.hora) >= ini && TimeInterval($0.hora) <= fim },
            marcado: naTela.flatMap { ContaGrafico.registro(h, em: $0, tolerancia: 60) },
            marca: naTela)
    }

    private var periodo: Binding<TimeInterval> {
        Binding(get: { janela.duracao }, set: { d in
            let l = limites
            let centro = marca.flatMap { $0 >= janela.inicio(l) && $0 <= janela.fim(l) ? $0 : nil }
            janela.mostra(d, centro: centro, l)
        })
    }

    /// Que horas estão na tela, e o caminho de volta.
    private func onde(_ t: Tela) -> some View {
        HStack(spacing: 10) {
            Text(ContaGrafico.periodo(de: t.ini, a: t.fim, agora: t.agora, fuso: t.fuso))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            // sempre no lugar, para nada pular quando ele aparece
            Button("Agora") {
                marca = nil
                janela.voltaAoVivo()
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.glass)
            .opacity(janela.aoVivo ? 0 : 1)
            .disabled(janela.aoVivo)
            .accessibilityHidden(janela.aoVivo)
        }
        .padding(.horizontal, 4)
    }

    // MARK: os três gráficos

    private func graficoEntrada(_ t: Tela) -> some View {
        let v = t.pontos.filter { $0.entrada != nil }
        let menor = v.map(\.entMin).min() ?? 200, maior = v.map(\.entMax).max() ?? 215
        let limBaixo = Double(nobreak.ajustes?.redeMin ?? 191), limAlto = Double(nobreak.ajustes?.redeMax ?? 233)
        // de 5 em 5 V, para a escala não mudar a cada quadro do arrasto
        let lo = min(((menor - 3) / 5).rounded(.down) * 5, limBaixo - 6)
        let hi = ((maior + 3) / 5).rounded(.up) * 5
        var leitura: String?
        if let r = t.marcado {
            leitura = r.entMed > 0 ? faixa(r.entMed, r.entMin, r.entMax, "V") : "na bateria"
        }
        return cartao("Entrada (V)", "powerplug", leitura, t) {
            DesenhoHist(tela: t, lo: lo, hi: hi, cor: Tema.acento, comIcones: true,
                        limites: [limBaixo, limAlto],
                        valor: { $0.entrada }, faixa: { $0.entrada == nil ? nil : ($0.entMin, $0.entMax) })
                .frame(height: 194)
        }
    }

    private func graficoConsumo(_ t: Tela) -> some View {
        let maior = t.pontos.map(\.cargaMax).max() ?? 0
        let hi = max(20, ((maior + 2) / 10).rounded(.up) * 10)
        var leitura: String?
        if let r = t.marcado {
            leitura = r.cargaMax > r.cargaMed ? "\(r.cargaMed)% (máx. \(r.cargaMax)%)" : "\(r.cargaMed)%"
        }
        return cartao("Consumo (%)", "gauge.with.dots.needle.33percent", leitura, t) {
            DesenhoHist(tela: t, lo: 0, hi: hi, cor: Tema.verde,
                        valor: { $0.carga }, faixa: { ($0.carga, $0.cargaMax) })
                .frame(height: 140)
        }
    }

    private func graficoBateria(_ t: Tela) -> some View {
        let v = t.pontos.compactMap(\.bateria)
        let lo = ((v.min() ?? 83) - 0.6).rounded(.down), hi = ((v.max() ?? 84) + 0.6).rounded(.up)
        let leitura = t.marcado.flatMap { $0.batMin > 0 ? Fmt.n($0.batMin) + " V" : nil }
        return cartao("Bateria (V do banco)", "battery.75percent", leitura, t) {
            DesenhoHist(tela: t, lo: lo, hi: hi, cor: Tema.verde, corNaBateria: Tema.laranja, valor: { $0.bateria })
                .frame(height: 140)
        }
    }

    /// O cartão com o gráfico e os dedos por cima; à direita do título, o valor do ponto tocado.
    private func cartao(_ titulo: String, _ icone: String, _ leitura: String?, _ t: Tela,
                        @ViewBuilder _ desenho: () -> some View) -> some View {
        let hora = t.marca.map { ContaGrafico.hhmm($0, fuso: t.fuso) }
        return Cartao {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(titulo, systemImage: icone)
                    .font(.headline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let hora {
                    Text(hora + " · " + (leitura ?? "sem registro"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Tema.texto2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            desenho()
                .overlay {
                    DedosGrafico(margem: DesenhoHist.margemDireita, arrastou: arrastou, pincou: pincou, tocou: tocou)
                }
                .accessibilityElement()
                .accessibilityLabel(titulo)
                .accessibilityValue(ContaGrafico.periodo(de: t.ini, a: t.fim, agora: t.agora, fuso: t.fuso))
        }
    }

    private func faixa(_ med: Double, _ lo: Double, _ hi: Double, _ u: String) -> String {
        let a = Fmt.n(lo, 0), b = Fmt.n(hi, 0)
        return a == b ? "\(a) \(u)" : "\(Fmt.n(med, 0)) \(u) (\(a) a \(b))"
    }

    // MARK: os dedos

    private func arrastou(_ fracao: Double) { janela.arrasta(fracao, limites) }

    private func pincou(_ escala: Double, _ de: Double, _ para: Double) {
        janela.aproxima(escala, de: de, para: para, limites)
    }

    /// Marca o minuto tocado; tocar de novo perto dele tira a marca.
    private func tocou(_ fracao: Double) {
        let t = janela.inicio(limites) + fracao * janela.duracao
        if let m = marca, abs(m - t) < janela.duracao * 0.03 { marca = nil } else { marca = t }
    }

    // MARK: em baixo

    private func resumo(_ t: Tela) -> some View {
        let comLeitura = t.registros.filter { !$0.semLeitura }
        let naRede = comLeitura.filter { $0.entMed > 0 }
        let bateria = ContaGrafico.soma(t.quedas, de: t.ini, a: t.fim)
        return Cartao(titulo: "No período", icone: "sum") {
            if let lo = naRede.map(\.entMin).min(), let hi = naRede.map(\.entMax).max() {
                LinhaInfo(rotulo: "Entrada", valor: "\(Fmt.n(lo, 0)) a \(Fmt.n(hi, 0)) V")
            }
            LinhaInfo(rotulo: "Consumo máximo", valor: "\(comLeitura.map(\.cargaMax).max() ?? 0)%")
            LinhaInfo(rotulo: "Tempo na bateria", valor: bateria >= 1 ? Fmt.duracao(Int(bateria.rounded())) : "nenhum",
                      cor: bateria >= 1 ? Tema.laranja : .primary)
            if let b = comLeitura.filter({ $0.batMin > 0 }).map(\.batMin).min() {
                LinhaInfo(rotulo: "Menor tensão da bateria", valor: "\(Fmt.n(b)) V")
            }
        }
    }

    /// Os eventos do pedaço que está na tela; o toque abre o log daquele momento, como na aba Eventos.
    @ViewBuilder private func eventosDoPeriodo(_ t: Tela) -> some View {
        if !t.eventos.isEmpty {
            let lista = Array(t.eventos.reversed().prefix(8))
            Cartao(titulo: "Eventos no período", icone: "list.bullet.rectangle") {
                ForEach(lista) { e in
                    Button { EventosView.abreNoLog(e, nobreak) } label: {
                        LinhaEvento(e: e, compacta: true).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if e.id != lista.last?.id { Divider().opacity(0.4) }
                }
                if t.eventos.count > lista.count {
                    Text("E mais \(t.eventos.count - lista.count) na aba Eventos.")
                        .font(.caption)
                        .foregroundStyle(Tema.texto2)
                }
            }
        }
    }
}

// MARK: - o desenho

/// Um gráfico do histórico. É desenhado direto (Canvas), e não com o Charts, para os três acompanharem o dedo.
struct DesenhoHist: View {
    static let margemDireita: CGFloat = 36   // os valores
    private static let margemBaixo: CGFloat = 18     // as horas

    let tela: GraficoView.Tela
    let lo: Double
    let hi: Double
    let cor: Color
    var corNaBateria: Color?
    var comIcones = false
    /// Linhas tracejadas em vermelho (tensão mínima e máxima da rede), se couberem na escala.
    var limites: [Double] = []
    let valor: (PontoHist) -> Double?
    var faixa: ((PontoHist) -> (Double, Double)?)?

    var body: some View {
        Canvas { ctx, tamanho in
            let topo: CGFloat = comIcones ? 16 : 7      // os ícones, ou metade do valor de cima
            let area = CGRect(x: 0, y: topo, width: max(tamanho.width - Self.margemDireita, 1),
                              height: max(tamanho.height - topo - Self.margemBaixo, 1))
            grade(ctx, area)
            var dentro = ctx
            dentro.clip(to: Path(area))
            quedas(dentro, area)
            serie(dentro, area)
            eventos(ctx, area)
            cursor(ctx, area)
        }
    }

    private func x(_ t: TimeInterval, _ a: CGRect) -> CGFloat {
        a.minX + a.width * CGFloat((t - tela.ini) / (tela.fim - tela.ini))
    }

    private func y(_ v: Double, _ a: CGRect) -> CGFloat {
        a.maxY - a.height * CGFloat((v - lo) / (hi - lo))
    }

    private func reta(_ de: CGPoint, _ ate: CGPoint) -> Path {
        var p = Path()
        p.move(to: de)
        p.addLine(to: ate)
        return p
    }

    private func grade(_ ctx: GraphicsContext, _ a: CGRect) {
        let fina = Color.white.opacity(0.22)
        for v in ContaGrafico.valores(de: lo, a: hi) {
            let yy = y(v, a)
            ctx.stroke(reta(CGPoint(x: a.minX, y: yy), CGPoint(x: a.maxX, y: yy)), with: .color(fina), lineWidth: 0.5)
            let casas = v == v.rounded() ? 0 : 1
            ctx.draw(Text(Fmt.n(v, casas)).font(.caption2).foregroundStyle(Tema.texto2),
                     at: CGPoint(x: a.maxX + 5, y: yy), anchor: .leading)
        }
        let h = ContaGrafico.horas(de: tela.ini, a: tela.fim, cabem: Int(a.width / 72), fuso: tela.fuso)
        for t in h.horas {
            let xx = x(t, a)
            ctx.stroke(reta(CGPoint(x: xx, y: a.minY), CGPoint(x: xx, y: a.maxY + 14)), with: .color(fina),
                       style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
            // a hora fica à direita da linha dela; na ponta, só se couber sem encostar nos valores
            if xx + 28 <= a.maxX {
                ctx.draw(Text(ContaGrafico.rotulo(t, minutos: h.minutos, fuso: tela.fuso)).font(.caption2)
                            .foregroundStyle(Tema.texto2),
                         at: CGPoint(x: xx + 4, y: a.maxY + 10), anchor: .leading)
            }
        }
        for v in limites where v > lo && v < hi {
            ctx.stroke(reta(CGPoint(x: a.minX, y: y(v, a)), CGPoint(x: a.maxX, y: y(v, a))),
                       with: .color(Tema.vermelho.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
    }

    /// O tempo na bateria: um fundo laranja (com 2 pt no mínimo, para uma queda curta não sumir em 7 dias).
    private func quedas(_ ctx: GraphicsContext, _ a: CGRect) {
        for q in tela.quedas where q.upperBound >= tela.ini && q.lowerBound <= tela.fim {
            let de = x(q.lowerBound, a), ate = x(q.upperBound, a)
            ctx.fill(Path(CGRect(x: de, y: a.minY, width: max(ate - de, 2), height: a.height)),
                     with: .color(Tema.laranja.opacity(0.16)))
        }
    }

    /// A faixa (mínimo a máximo) e a linha. Onde falta registro, a linha se interrompe.
    private func serie(_ ctx: GraphicsContext, _ a: CGRect) {
        var trechos: [[PontoHist]] = [[]]
        for p in tela.pontos {
            if p.separado || valor(p) == nil { trechos.append([]) }
            if valor(p) != nil { trechos[trechos.count - 1].append(p) }
        }
        for trecho in trechos where !trecho.isEmpty {
            if let faixa {
                var cima: [CGPoint] = [], baixo: [CGPoint] = []
                for p in trecho {
                    guard let (mn, mx) = faixa(p) else { continue }
                    cima.append(CGPoint(x: x(p.hora, a), y: y(mx, a)))
                    baixo.append(CGPoint(x: x(p.hora, a), y: y(mn, a)))
                }
                var f = Path()
                f.addLines(cima + baixo.reversed())
                f.closeSubpath()
                ctx.fill(f, with: .color(cor.opacity(0.25)))
            }
            linha(ctx, a, trecho)
        }
    }

    private func linha(_ ctx: GraphicsContext, _ a: CGRect, _ trecho: [PontoHist]) {
        let estilo = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        func corDe(_ p: PontoHist) -> Color { p.naBateria ? corNaBateria ?? cor : cor }
        func lugar(_ p: PontoHist) -> CGPoint { CGPoint(x: x(p.hora, a), y: y(valor(p) ?? lo, a)) }

        if trecho.count == 1 {      // um minuto sozinho: um ponto
            let c = lugar(trecho[0])
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)), with: .color(corDe(trecho[0])))
            return
        }
        var i = 0
        while i < trecho.count - 1 {
            // um pedaço de cada cor; o seguinte começa onde este termina
            let c = corDe(trecho[i + 1])
            var p = Path()
            p.move(to: lugar(trecho[i]))
            repeat {
                i += 1
                p.addLine(to: lugar(trecho[i]))
            } while i < trecho.count - 1 && corDe(trecho[i + 1]) == c
            ctx.stroke(p, with: .color(c), style: estilo)
        }
    }

    /// Uma linha em cada evento e, no primeiro gráfico, o ícone em cima. Colados, fica o mais importante: a queda
    /// primeiro, e os reinícios e testes por último.
    private func eventos(_ ctx: GraphicsContext, _ a: CGRect) {
        for e in tela.eventos {
            let xx = x(TimeInterval(e.hora), a)
            ctx.stroke(reta(CGPoint(x: xx, y: a.minY), CGPoint(x: xx, y: a.maxY)), with: .color(e.cor.opacity(0.7)),
                       lineWidth: 1)
        }
        guard comIcones else { return }
        var ocupados: [CGFloat] = []
        for grupo in [[2], [4, 6, 11, 13, 16], [3, 5, 7, 8, 9, 10, 12, 14], [1, 15]] as [[UInt8]] {
            for e in tela.eventos where grupo.contains(e.tipo) {
                let xx = min(max(x(TimeInterval(e.hora), a), 6), a.maxX - 6)
                guard ocupados.allSatisfy({ abs($0 - xx) >= 14 }) else { continue }
                ocupados.append(xx)
                ctx.draw(Text(Image(systemName: e.icone)).font(.system(size: 10)).foregroundStyle(e.cor),
                         at: CGPoint(x: xx, y: 7))
            }
        }
    }

    private func cursor(_ ctx: GraphicsContext, _ a: CGRect) {
        guard let t = tela.marca else { return }
        let xx = x(t, a)
        ctx.stroke(reta(CGPoint(x: xx, y: a.minY), CGPoint(x: xx, y: a.maxY)), with: .color(.white.opacity(0.9)), lineWidth: 1)
    }
}

// MARK: - os dedos

/// Os gestos por cima do gráfico: arrastar para os lados, pinça e toque. São os do UIKit porque o gráfico está dentro
/// de uma tela que rola: o arrasto só começa se for mais para o lado do que para cima, e o resto continua rolando.
struct DedosGrafico: UIViewRepresentable {
    let margem: CGFloat
    /// Quanto da largura do gráfico o dedo andou desde a última vez.
    let arrastou: (Double) -> Void
    /// Quanto os dedos abriram desde a última vez, onde estava o meio deles e onde está (0 = esquerda, 1 = direita).
    let pincou: (Double, Double, Double) -> Void
    let tocou: (Double) -> Void

    func makeUIView(context: Context) -> AreaDeToque {
        let v = AreaDeToque(frame: .zero)
        updateUIView(v, context: context)
        return v
    }

    func updateUIView(_ v: AreaDeToque, context: Context) {
        v.margem = margem
        v.arrastou = arrastou
        v.pincou = pincou
        v.tocou = tocou
    }
}

final class AreaDeToque: UIView, UIGestureRecognizerDelegate {
    var margem: CGFloat = 0
    var arrastou: (Double) -> Void = { _ in }
    var pincou: (Double, Double, Double) -> Void = { _, _, _ in }
    var tocou: (Double) -> Void = { _ in }

    private let arrasto = UIPanGestureRecognizer()
    private let pinca = UIPinchGestureRecognizer()
    private let toque = UITapGestureRecognizer()

    private var ultimoX: CGFloat = 0
    /// A pinça na última vez: a abertura (0 = não há dois dedos), o meio deles e a hora.
    private var abertura: CGFloat = 0
    private var meio = 0.5
    private var doisDedosEm: TimeInterval = 0

    /// O embalo depois de soltar: pontos por segundo, caindo no mesmo ritmo das telas do iPhone.
    private var embalo: CADisplayLink?
    private var velocidade: CGFloat = 0
    private var quadroAnterior: CFTimeInterval = 0
    /// A hora do último toque, e a do que serviu para parar o embalo: esse não marca nada.
    private var encostouEm: TimeInterval = 0
    private var parouEm: TimeInterval = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        arrasto.maximumNumberOfTouches = 1
        arrasto.addTarget(self, action: #selector(arrasta))
        pinca.addTarget(self, action: #selector(aproxima))
        toque.addTarget(self, action: #selector(toca))
        for g in [arrasto, pinca, toque] as [UIGestureRecognizer] {
            g.delegate = self
            addGestureRecognizer(g)
        }
    }

    required init?(coder: NSCoder) { fatalError("sem storyboard") }

    private var largura: CGFloat { max(bounds.width - margem, 1) }

    private func fracao(_ x: CGFloat) -> Double { Double(min(max(x / largura, 0), 1)) }

    // MARK: quem fica com o dedo

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === arrasto else { return true }
        let v = arrasto.velocity(in: self)
        return abs(v.x) > abs(v.y)
    }

    /// Os daqui convivem entre si (começar com um dedo e pôr o segundo). O arrasto e a pinça não esperam a rolagem da
    /// tela: quando um deles começa, ela para (`seguraRolagem`).
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith outro: UIGestureRecognizer) -> Bool {
        g !== toque || outro.view === self
    }

    /// Cancela a rolagem da tela que já tenha começado com esses dedos.
    private func seguraRolagem() {
        var v = superview
        while let s = v {
            if let tela = s as? UIScrollView {
                tela.panGestureRecognizer.isEnabled = false
                tela.panGestureRecognizer.isEnabled = true
                return
            }
            v = s.superview
        }
    }

    /// Chega assim que o dedo encosta (uma vez por gesto, com o mesmo toque).
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool {
        encostouEm = t.timestamp
        if embalo != nil {
            parouEm = t.timestamp
            para()
        }
        return true
    }

    // MARK: gestos

    @objc private func arrasta() {
        let xx = arrasto.translation(in: self).x
        switch arrasto.state {
        case .began:
            seguraRolagem()
            ultimoX = xx      // o que o dedo andou até valer como arrasto não conta: sem pulo
        case .changed:
            let d = xx - ultimoX
            ultimoX = xx
            if abertura == 0 { arrastou(Double(d / largura)) }      // com dois dedos, quem move é a pinça
        case .ended:
            // os dedos da pinça não saem juntos: o último a sair não dá embalo
            if CACurrentMediaTime() - doisDedosEm > 0.25 { solta(arrasto.velocity(in: self).x) }
        default:
            break
        }
    }

    @objc private func aproxima() {
        guard pinca.state == .began || pinca.state == .changed, pinca.numberOfTouches >= 2 else {
            abertura = 0      // acabou, ou saiu um dedo (o meio pularia para o outro)
            return
        }
        if pinca.state == .began {
            para()
            seguraRolagem()
        }
        let m = fracao(pinca.location(in: self).x)
        if abertura > 0 { pincou(Double(pinca.scale / abertura), meio, m) }
        abertura = pinca.scale
        meio = m
        doisDedosEm = CACurrentMediaTime()
    }

    @objc private func toca() {
        guard encostouEm != parouEm else { return }
        let xx = toque.location(in: self).x
        if xx <= largura { tocou(fracao(xx)) }
    }

    // MARK: embalo

    private func solta(_ v: CGFloat) {
        para()
        guard abs(v) > 80 else { return }
        velocidade = v
        quadroAnterior = 0
        let l = CADisplayLink(target: self, selector: #selector(quadro))
        l.add(to: .main, forMode: .common)
        embalo = l
    }

    private func para() {
        embalo?.invalidate()
        embalo = nil
    }

    @objc private func quadro(_ l: CADisplayLink) {
        let dt = quadroAnterior == 0 ? l.duration : l.timestamp - quadroAnterior
        quadroAnterior = l.timestamp
        arrastou(Double(velocidade * CGFloat(dt) / largura))
        velocidade *= CGFloat(exp(-dt / 0.5))
        if abs(velocidade) < 12 { para() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { para() }       // mudou de aba no meio do embalo
    }
}
