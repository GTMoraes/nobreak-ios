import SwiftUI

// O visual do app Rede: fundo escuro com brilhos discretos e cartões de vidro (Liquid Glass).

enum Tema {
    static let acento = Color(red: 0.25, green: 0.62, blue: 1.00)      // azul
    static let verde = Color(red: 0.20, green: 0.74, blue: 0.42)
    static let laranja = Color(red: 0.95, green: 0.58, blue: 0.20)
    static let vermelho = Color(red: 0.93, green: 0.30, blue: 0.30)
    static let amarelo = Color(red: 0.98, green: 0.80, blue: 0.25)
    static let fundo = Color(red: 0.055, green: 0.070, blue: 0.100)
    static let texto2 = Color(white: 0.68)

    /// Fundo escuro com brilhos discretos, para o vidro ter o que refletir.
    static var gradiente: some View {
        ZStack {
            fundo
            RadialGradient(colors: [acento.opacity(0.26), .clear], center: .topTrailing,
                           startRadius: 10, endRadius: 520)
            RadialGradient(colors: [Color(red: 0.10, green: 0.78, blue: 0.68).opacity(0.15), .clear],
                           center: .bottomLeading, startRadius: 10, endRadius: 480)
        }
        .ignoresSafeArea()
    }
}

/// Cartão de vidro usado em todas as telas.
struct Cartao<Conteudo: View>: View {
    var titulo: String?
    var icone: String?
    /// Lado a lado com outro: o vidro vai até a altura do maior.
    var preenche = false
    @ViewBuilder var conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let titulo {
                Label(titulo, systemImage: icone ?? "circle")
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
            conteudo
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: preenche ? .infinity : nil, alignment: .topLeading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

/// Botão principal.
struct BotaoPrincipal: View {
    var titulo: String
    var icone: String
    var cor: Color = Tema.acento
    var desativado = false
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Label(titulo, systemImage: icone)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .tint(cor)
        .disabled(desativado)
    }
}

/// Linha "rótulo ........ valor" dos cartões.
struct LinhaInfo: View {
    var rotulo: String
    var valor: String
    var cor: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(rotulo).foregroundStyle(Tema.texto2)
            Spacer(minLength: 12)
            Text(valor)
                .foregroundStyle(cor)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.subheadline)
    }
}

/// Bolinha de estado.
struct Bolinha: View {
    var cor: Color
    var body: some View {
        Circle().fill(cor).frame(width: 9, height: 9)
    }
}

extension View {
    func telaEscura() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Tema.gradiente)
    }
}

/// Pergunta antes de uma ação. Uso: `confirmar = Confirmacao(titulo: "…") { … }` e `.confirmar($confirmar)`.
struct Confirmacao: Identifiable {
    let id = UUID()
    var titulo: String
    var mensagem = "Tem certeza?"
    var botao = "Confirmar"
    var destrutivo = true
    var acao: () -> Void
}

extension View {
    func confirmar(_ c: Binding<Confirmacao?>) -> some View {
        alert(c.wrappedValue?.titulo ?? "Tem certeza?",
              isPresented: Binding(get: { c.wrappedValue != nil }, set: { if !$0 { c.wrappedValue = nil } }),
              presenting: c.wrappedValue) { x in
            if x.destrutivo { Button(x.botao, role: .destructive) { x.acao() } }
            else { Button(x.botao) { x.acao() } }
            Button("Cancelar", role: .cancel) {}
        } message: { x in
            Text(x.mensagem)
        }
    }

    /// Alerta simples a partir de um texto opcional (some ao tocar em OK).
    func aviso(_ texto: Binding<String?>, titulo: String = "Nobreak") -> some View {
        alert(titulo, isPresented: Binding(get: { texto.wrappedValue != nil }, set: { if !$0 { texto.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(texto.wrappedValue ?? "")
        }
    }
}

struct ErroApp: LocalizedError {
    let mensagem: String
    init(_ m: String) { mensagem = m }
    var errorDescription: String? { mensagem }
}

// MARK: - formatação (vírgula decimal, como no Brasil)

enum Fmt {
    static func n(_ v: Double, _ casas: Int = 1) -> String {
        guard v.isFinite else { return "-" }
        let s = String(format: "%.\(casas)f", v)
        return s.replacingOccurrences(of: ".", with: ",")
    }

    static func inteiro(_ v: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "pt_BR")
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    static func duracao(_ s: Int) -> String {
        guard s >= 0 else { return "-" }
        let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60, seg = s % 60
        if d > 0 { return "\(d) d \(h) h" }
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m > 0 { return seg > 0 ? "\(m) min \(seg) s" : "\(m) min" }
        return "\(seg) s"
    }

    static func hora(_ d: Date?) -> String {
        guard let d else { return "sem hora" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "America/Recife")
        if Calendar.current.isDateInToday(d) {
            f.dateFormat = "HH:mm:ss"
        } else {
            f.dateFormat = "dd/MM HH:mm"
        }
        return f.string(from: d)
    }

    static func faz(_ d: Date?) -> String {
        guard let d else { return "-" }
        let s = Int(Date().timeIntervalSince(d))
        if s < 5 { return "agora" }
        return "há \(duracao(s))"
    }
}
