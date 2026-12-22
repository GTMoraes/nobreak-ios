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
                // A ilha corta os quatro cantos do conteúdo numa curva de ~20 pt (medida no print de 22/12):
                // tudo fica com a mesma margem dos lados, a linha de baixo também. O título tem linha própria;
                // na região do centro ele espremia a autonomia ("~1 h 12...").
                DynamicIslandExpandedRegion(.leading) {
                    Bloco(titulo: "bateria", valor: VisualLA.bateria(context.state),
                          cor: VisualLA.cor(context.state), alinhamento: .leading)
                        .padding(.leading, VisualLA.margemIlha)
                        .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Bloco(titulo: context.state.fase == NobreakAtributos.voltou ? "na bateria" : "autonomia",
                          valor: VisualLA.direita(context.state), cor: .primary, alinhamento: .trailing)
                        .padding(.trailing, VisualLA.margemIlha)
                        .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CorpoIlha(s: context.state, velho: context.isStale)
                        .padding(.horizontal, VisualLA.margemIlha)
                        .padding(.bottom, 2)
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
                    // 52 pt é o que cabe ao lado da câmera; depois de 1 h ("1:02:45") a letra diminui
                    Text(timerInterval: context.state.desde...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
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

/// Embaixo da bateria e da autonomia: o título com o tempo na bateria, a barra e o rodapé (ou o resumo).
private struct CorpoIlha: View {
    let s: EstadoLA
    let velho: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: VisualLA.icone(s))
                    .foregroundStyle(VisualLA.cor(s))
                Text(VisualLA.titulo(s))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
                Spacer(minLength: 6)
                if s.fase != NobreakAtributos.voltou {
                    // há quanto tempo na bateria, contando sozinho
                    Text(timerInterval: s.desde...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
            }
            .font(.subheadline.weight(.semibold))
            if s.fase == NobreakAtributos.voltou {
                Text(s.resumo ?? "A energia voltou.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                ProgressView(value: VisualLA.fracao(s))
                    .tint(VisualLA.cor(s))
                HStack(spacing: 6) {
                    Text(VisualLA.consumo(s))
                    Spacer(minLength: 4)
                    if velho || s.semNoticia == true {
                        Image(systemName: "clock")
                        Text(s.semNoticia == true ? "sem notícia desde " : "atualizado ") + Text(s.atualizado, style: .time)
                    } else if let fim = s.fim {
                        Text("até ") + Text(fim, style: .time)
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
    /// Margem dos lados na ilha expandida, além da do sistema (18 pt).
    static let margemIlha: CGFloat = 14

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
            guard seg > 0 else { return "--" }
            return seg < 60 ? "\(seg) s" : FmtLA.curta(minutos: seg / 60)
        }
        return s.autonomia.map { "~" + FmtLA.curta(minutos: $0) } ?? "--"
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
