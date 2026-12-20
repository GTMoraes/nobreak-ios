import Charts
import SwiftUI

/// Histórico por minuto: entrada (faixa mínima e máxima do minuto e a média), carga e bateria.
/// Os minutos na bateria aparecem em laranja.
struct GraficoView: View {
    @Environment(Nobreak.self) private var nobreak
    @State private var janela = 360  // minutos

    private let janelas = [60, 360, 1440, 2880, 10080]

    private func nome(_ m: Int) -> String { m >= 1440 && m % 1440 == 0 && m > 2880 ? "\(m / 1440) d" : "\(m / 60) h" }

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        Picker("Período", selection: $janela) {
                            ForEach(janelas, id: \.self) { m in Text(nome(m)).tag(m) }
                        }
                        .pickerStyle(.segmented)

                        let pontos = recorte
                        if pontos.isEmpty {
                            Cartao(titulo: "Sem histórico ainda", icone: "chart.xyaxis.line") {
                                Text("O ESP guarda um registro por minuto (48 h). O app baixa pelo Bluetooth ao conectar, ou pelo Worker de longe.")
                                    .font(.subheadline)
                                    .foregroundStyle(Tema.texto2)
                            }
                        } else {
                            graficoEntrada(pontos)
                            graficoCarga(pontos)
                            graficoBateria(pontos)
                            resumo(pontos)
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

    private var recorte: [RegHist] {
        let desde = UInt32(Date().timeIntervalSince1970 / 60) &- UInt32(janela)
        return reduz(nobreak.hist.filter { $0.minuto >= desde && !$0.semLeitura }, alvo: 720)
    }

    /// Muitos pontos deixam o gráfico lento: junta minutos vizinhos (mínimo, média e máximo do grupo).
    private func reduz(_ p: [RegHist], alvo: Int) -> [RegHist] {
        guard p.count > alvo else { return p }
        let k = (p.count + alvo - 1) / alvo
        var saida: [RegHist] = []
        saida.reserveCapacity(alvo + 1)
        var i = 0
        while i < p.count {
            let g = p[i..<min(i + k, p.count)]
            var r = g.first!
            let naRede = g.filter { $0.entMed > 0 }
            if !naRede.isEmpty {
                r.entMed = naRede.map(\.entMed).reduce(0, +) / Double(naRede.count)
                r.entMin = naRede.map(\.entMin).min() ?? r.entMin
                r.entMax = naRede.map(\.entMax).max() ?? r.entMax
            }
            r.cargaMed = g.map(\.cargaMed).reduce(0, +) / g.count
            r.cargaMax = g.map(\.cargaMax).max() ?? r.cargaMax
            let bats = g.map(\.batMin).filter { $0 > 0 }
            r.batMin = bats.min() ?? 0
            r.flags = g.reduce(UInt8(0)) { $0 | $1.flags }
            saida.append(r)
            i += k
        }
        return saida
    }

    private func graficoEntrada(_ p: [RegHist]) -> some View {
        let naRede = p.filter { $0.entMed > 0 }
        let lo = (naRede.map(\.entMin).min() ?? 190) - 5
        let hi = (naRede.map(\.entMax).max() ?? 230) + 5
        return Cartao(titulo: "Entrada (V)", icone: "powerplug") {
            Chart {
                ForEach(naRede) { r in
                    AreaMark(x: .value("Hora", r.data), yStart: .value("Mín", r.entMin), yEnd: .value("Máx", r.entMax))
                        .foregroundStyle(Tema.acento.opacity(0.25))
                    LineMark(x: .value("Hora", r.data), y: .value("Média", r.entMed))
                        .foregroundStyle(Tema.acento)
                }
                ForEach(p.filter(\.naBateria)) { r in
                    RuleMark(x: .value("Hora", r.data))
                        .foregroundStyle(Tema.laranja.opacity(0.35))
                }
                if let a = nobreak.ajustes {
                    RuleMark(y: .value("Mínimo", Double(a.redeMin)))
                        .foregroundStyle(Tema.vermelho.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartYScale(domain: min(lo, Double(nobreak.ajustes?.redeMin ?? 191) - 5)...hi)
            .frame(height: 180)
        }
    }

    private func graficoCarga(_ p: [RegHist]) -> some View {
        Cartao(titulo: "Consumo (% do nobreak)", icone: "gauge.with.dots.needle.33percent") {
            Chart {
                ForEach(p) { r in
                    LineMark(x: .value("Hora", r.data), y: .value("Média", r.cargaMed))
                        .foregroundStyle(Tema.verde)
                    PointMark(x: .value("Hora", r.data), y: .value("Máx", r.cargaMax))
                        .symbolSize(r.cargaMax > r.cargaMed + 5 ? 12 : 0)
                        .foregroundStyle(Tema.amarelo)
                }
            }
            .chartYScale(domain: 0...max(20, (p.map(\.cargaMax).max() ?? 10) + 5))
            .frame(height: 140)
        }
    }

    private func graficoBateria(_ p: [RegHist]) -> some View {
        let bat = p.filter { $0.batMin > 0 }
        let lo = (bat.map(\.batMin).min() ?? 70) - 1
        let hi = (bat.map(\.batMin).max() ?? 84) + 1
        return Cartao(titulo: "Bateria (V do banco)", icone: "battery.75percent") {
            Chart {
                ForEach(bat) { r in
                    LineMark(x: .value("Hora", r.data), y: .value("V", r.batMin))
                        .foregroundStyle(Tema.verde)
                }
                ForEach(bat.filter(\.naBateria)) { r in
                    PointMark(x: .value("Hora", r.data), y: .value("V", r.batMin))
                        .symbolSize(14)
                        .foregroundStyle(Tema.laranja)
                }
            }
            .chartYScale(domain: lo...hi)
            .frame(height: 140)
        }
    }

    private func resumo(_ p: [RegHist]) -> some View {
        let naRede = p.filter { $0.entMed > 0 }
        let minBat = p.filter(\.naBateria).count
        return Cartao(titulo: "No período", icone: "sum") {
            if let lo = naRede.map(\.entMin).min(), let hi = naRede.map(\.entMax).max() {
                LinhaInfo(rotulo: "Entrada", valor: "\(Fmt.n(lo, 0)) a \(Fmt.n(hi, 0)) V")
            }
            LinhaInfo(rotulo: "Consumo máximo", valor: "\(p.map(\.cargaMax).max() ?? 0)%")
            LinhaInfo(rotulo: "Minutos na bateria", valor: "\(minBat)",
                      cor: minBat > 0 ? Tema.laranja : .primary)
            if let b = p.filter({ $0.batMin > 0 }).map(\.batMin).min() {
                LinhaInfo(rotulo: "Menor tensão da bateria", valor: "\(Fmt.n(b)) V")
            }
        }
    }
}
