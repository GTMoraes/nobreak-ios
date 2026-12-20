import ActivityKit
import SwiftUI
import WidgetKit

// A Atividade ao Vivo da queda de energia: tela de bloqueio e Ilha Dinâmica.
// Quem liga é o Worker (push pela Apple), ou o app aberto; o toque abre o app.

@main
struct NobreakAtividadeBundle: WidgetBundle {
    var body: some Widget {
        NobreakLiveActivity()
    }
}

typealias EstadoLA = NobreakAtributos.ContentState

struct NobreakLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NobreakAtributos.self) { context in
            TelaBloqueio(s: context.state, velho: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "nobreak://"))
        } dynamicIsland: { context in
            DynamicIsland {
                // as regiões laterais encostam na curva da ilha: sem margem, o texto sai cortado
                DynamicIslandExpandedRegion(.leading) {
                    Bloco(titulo: "bateria", valor: VisualLA.bateria(context.state),
                          cor: VisualLA.cor(context.state), alinhamento: .leading)
                        .padding(.leading, 10)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Bloco(titulo: context.state.fase == NobreakAtributos.voltou ? "na bateria" : "autonomia",
                          valor: VisualLA.direita(context.state), cor: .primary, alinhamento: .trailing)
                        .padding(.trailing, 10)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(VisualLA.titulo(context.state))
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    RodapeIlha(s: context.state, velho: context.isStale)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: VisualLA.icone(context.state))
                    Text(VisualLA.bateria(context.state))
                        .monospacedDigit()
                }
                .foregroundStyle(VisualLA.cor(context.state))
            } compactTrailing: {
                if context.state.fase == NobreakAtributos.voltou {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(VisualLA.cor(context.state))
                } else {
                    Text(timerInterval: context.state.desde...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 52, alignment: .trailing)
                        .foregroundStyle(VisualLA.cor(context.state))
                }
            } minimal: {
                Image(systemName: VisualLA.icone(context.state))
                    .foregroundStyle(VisualLA.cor(context.state))
            }
            .widgetURL(URL(string: "nobreak://"))
            .keylineTint(VisualLA.cor(context.state))
        }
    }
}

// MARK: - tela de bloqueio

private struct TelaBloqueio: View {
    let s: EstadoLA
    let velho: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: VisualLA.icone(s))
                    .font(.headline)
                    .foregroundStyle(VisualLA.cor(s))
                Text(VisualLA.titulo(s))
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if s.fase != NobreakAtributos.voltou {
                    // há quanto tempo na bateria, contando sozinho
                    Text(timerInterval: s.desde...Date.distantFuture, countsDown: false)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90, alignment: .trailing)
                }
            }
            if s.fase == NobreakAtributos.voltou {
                Text(s.resumo ?? "A energia voltou.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    Text(VisualLA.bateria(s))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(VisualLA.cor(s))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    VStack(alignment: .leading, spacing: 5) {
                        ProgressView(value: VisualLA.fracao(s))
                            .tint(VisualLA.cor(s))
                        VisualLA.linhaAutonomia(s)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                HStack(spacing: 6) {
                    Text(VisualLA.consumo(s))
                    Spacer(minLength: 4)
                    if velho || s.semNoticia == true {
                        Image(systemName: "clock")
                        Text(s.semNoticia == true ? "sem notícia desde" : "atualizado")
                        Text(s.atualizado, style: .time)
                    } else if s.fase == NobreakAtributos.teste {
                        Text("teste: some sozinha em 1 min")
                    }
                }
                .font(.caption)
                .foregroundStyle(velho || s.semNoticia == true ? Color.orange : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .padding(16)
    }
}

// MARK: - ilha expandida

private struct Bloco: View {
    let titulo: String
    let valor: String
    let cor: Color
    let alinhamento: HorizontalAlignment

    var body: some View {
        VStack(alignment: alinhamento, spacing: 2) {
            Text(titulo)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(valor)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(cor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

private struct RodapeIlha: View {
    let s: EstadoLA
    let velho: Bool

    var body: some View {
        if s.fase == NobreakAtributos.voltou {
            Text(s.resumo ?? "A energia voltou.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        } else {
            VStack(spacing: 5) {
                ProgressView(value: VisualLA.fracao(s))
                    .tint(VisualLA.cor(s))
                HStack(spacing: 6) {
                    Text(VisualLA.consumo(s))
                    Spacer(minLength: 4)
                    if velho || s.semNoticia == true {
                        Image(systemName: "clock")
                        Text(s.atualizado, style: .time)
                    } else if let fim = s.fim {
                        Text("até")
                        Text(fim, style: .time)
                    }
                }
                .font(.caption2)
                .foregroundStyle(velho || s.semNoticia == true ? Color.orange : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
    }
}

// MARK: - textos e cores

enum VisualLA {
    static func titulo(_ s: EstadoLA) -> String {
        switch s.fase {
        case NobreakAtributos.voltou: return "Energia voltou"
        case NobreakAtributos.teste: return "Teste: nobreak na bateria"
        default:
            if s.nivel >= 2 { return "Bateria crítica" }
            if s.nivel == 1 { return "Bateria no limite" }
            return "Nobreak na bateria"
        }
    }

    static func icone(_ s: EstadoLA) -> String {
        if s.fase == NobreakAtributos.voltou { return "bolt.fill" }
        if s.nivel >= 2 { return "battery.0percent" }
        if s.nivel == 1 { return "battery.25percent" }
        return "bolt.slash.fill"
    }

    static func cor(_ s: EstadoLA) -> Color {
        if s.fase == NobreakAtributos.voltou { return .green }
        if s.nivel >= 2 { return .red }
        if s.nivel == 1 { return .orange }
        return .yellow
    }

    static func bateria(_ s: EstadoLA) -> String {
        s.bateria.map { "\($0)%" } ?? "--"
    }

    static func fracao(_ s: EstadoLA) -> Double {
        min(1, max(0, Double(s.bateria ?? 0) / 100))
    }

    /// À direita na ilha: a autonomia na bateria; depois que a energia volta, quanto tempo ficou.
    static func direita(_ s: EstadoLA) -> String {
        if s.fase == NobreakAtributos.voltou {
            let seg = Int(s.atualizado.timeIntervalSince(s.desde))
            return seg > 0 ? FmtLA.duracao(segundos: seg) : "--"
        }
        return s.autonomia.map { "~" + FmtLA.duracao(minutos: $0) } ?? "--"
    }

    /// "autonomia ~1 h 10 min · até 11:05"
    static func linhaAutonomia(_ s: EstadoLA) -> Text {
        guard let a = s.autonomia else { return Text("autonomia: calculando") }
        let base = Text("autonomia ~" + FmtLA.duracao(minutos: a))
        guard let fim = s.fim else { return base }
        return base + Text(" · até ") + Text(fim, style: .time)
    }

    static func consumo(_ s: EstadoLA) -> String {
        guard let w = s.consumo else { return "" }
        return (s.consumoAte == true ? "consumo até ~" : "consumo ~") + "\(w) W"
    }
}
