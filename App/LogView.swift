import SwiftUI
import UIKit

/// Datas do log, na hora de Recife (a do nobreak), como na lista de Eventos.
enum FmtLog {
    static let fuso = TimeZone(identifier: "America/Recife") ?? .current
    static let locale = Locale(identifier: "pt_BR")
    static let calendario: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = FmtLog.fuso
        c.locale = FmtLog.locale
        return c
    }()

    private static func formato(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = FmtLog.locale
        d.timeZone = FmtLog.fuso
        d.dateFormat = f
        return d
    }

    static let hora = formato("HH:mm:ss")
    static let diaHora = formato("dd/MM/yyyy HH:mm:ss")
    static let diaLongo = formato("EEEE, d 'de' MMMM 'de' yyyy")

    static func inicioDoDia(_ d: Date) -> Date { FmtLog.calendario.startOfDay(for: d) }

    /// "14:23:05"; com "~" quando a hora foi estimada (o ESP ainda não sabia a hora).
    static func horaTexto(_ l: LinhaLog) -> String {
        guard let d = l.data else { return "boot \(l.boot)" }
        return (l.hora > 0 ? "" : "~") + FmtLog.hora.string(from: d)
    }
}

/// O log permanente do ESP: por dia, por categoria e por texto. Do Eventos, o toque num evento abre
/// aqui na hora dele.
struct LogView: View {
    @Environment(Nobreak.self) private var nobreak
    private var log: LogNobreak { LogNobreak.shared }

    @State private var dia = FmtLog.inicioDoDia(Date())
    @State private var cats: Set<CatLog> = Set(CatLog.allCases)
    @State private var busca = ""
    @State private var linhas: [LinhaLog] = []
    @State private var carregou = false
    @State private var detalhe: LinhaLog?
    /// A hora de um evento aberto pelo Eventos: as linhas perto dela ficam marcadas.
    @State private var alvo: Date?
    @State private var rolarPara: String?
    @State private var confirmar: Confirmacao?

    private struct Chave: Equatable {
        var dia: Date
        var cats: Set<CatLog>
        var busca: String
        var versao: Int
    }

    private static let limiteBusca = 300

    private var textoBusca: String { busca.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var buscando: Bool { !textoBusca.isEmpty }
    private var ehHoje: Bool { FmtLog.calendario.isDateInToday(dia) }
    private var todas: Bool { cats.count >= CatLog.allCases.count }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 16) {
                        if !buscando { navegaDia }
                        filtros
                        situacao
                        conteudo
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
                .onChange(of: rolarPara) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .top) }
                    rolarPara = nil
                }
            }
            .searchable(text: $busca, prompt: "Buscar em todas as datas")
            .refreshable { await log.sincroniza() }
            .navigationTitle("Log")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: exportado, subject: Text("Log do nobreak")) {
                        Label("Compartilhar", systemImage: "square.and.arrow.up")
                    }
                    .disabled(linhas.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await log.sincroniza() }
                        } label: {
                            Label("Atualizar agora", systemImage: "arrow.clockwise")
                        }
                        Button(role: .destructive) {
                            confirmar = Confirmacao(
                                titulo: "Apagar o log do iPhone?",
                                mensagem: "Tem certeza? O log do iPhone é apagado e baixado de novo do Worker. A placa e o Worker continuam com tudo.",
                                botao: "Apagar e baixar de novo") {
                                    Task { await log.recomeca() }
                                }
                        } label: {
                            Label("Apagar o log do iPhone e baixar de novo", systemImage: "trash")
                        }
                    } label: {
                        Label("Mais", systemImage: "ellipsis.circle")
                    }
                }
            }
            .telaEscura()
            .task(id: Chave(dia: dia, cats: cats, busca: textoBusca, versao: log.versao)) { await recarrega() }
            .task { await laco() }
            .onAppear { aplica(log.foco) }
            .onChange(of: log.foco) { _, f in aplica(f) }
            .sheet(item: $detalhe) { l in
                DetalheLogView(l: l) { verPerto(l) }
            }
            .confirmar($confirmar)
        }
    }

    // MARK: partes da tela

    private var navegaDia: some View {
        HStack(spacing: 10) {
            Button {
                mudaDia(-1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            Spacer(minLength: 0)
            DatePicker("Dia",
                       selection: Binding(get: { dia }, set: { novo in
                           dia = FmtLog.inicioDoDia(novo)
                           alvo = nil
                       }),
                       in: ...Date(),
                       displayedComponents: .date)
                .labelsHidden()
                .environment(\.timeZone, FmtLog.fuso)
                .environment(\.calendar, FmtLog.calendario)
                .environment(\.locale, FmtLog.locale)
            Spacer(minLength: 0)
            if !ehHoje {
                Button("Hoje") {
                    dia = FmtLog.inicioDoDia(Date())
                    alvo = nil
                }
                .buttonStyle(.glass)
            }
            Button {
                mudaDia(1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            .disabled(ehHoje)
        }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Todas", icone: nil, ativo: todas) { cats = Set(CatLog.allCases) }
                ForEach(CatLog.allCases) { c in
                    chip(c.nome, icone: c.icone, ativo: !todas && cats.contains(c)) { alterna(c) }
                }
            }
        }
    }

    private func chip(_ texto: String, icone: String?, ativo: Bool, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            if let icone {
                Label(texto, systemImage: icone)
            } else {
                Text(texto)
            }
        }
        .font(.subheadline.weight(ativo ? .semibold : .regular))
        .buttonStyle(.glass)
        .tint(ativo ? Tema.acento : nil)
    }

    private var situacao: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if log.sincronizando { ProgressView().controlSize(.small) }
            VStack(alignment: .leading, spacing: 2) {
                Text(resumo).font(.caption).foregroundStyle(Tema.texto2)
                if let p = log.progresso { Text(p).font(.caption).foregroundStyle(Tema.texto2) }
                if let e = log.erroWorker { Text(e).font(.caption).foregroundStyle(Tema.laranja) }
                if let e = log.avisoBle { Text(e).font(.caption).foregroundStyle(Tema.laranja) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private var resumo: String {
        var t = Fmt.inteiro(log.total) + " linhas no iPhone"
        if let u = log.ultimaSync { t += " · atualizado " + Fmt.faz(u) }
        if nobreak.conectadoPorBluetooth { t += " · perto do nobreak" }
        if buscando {
            t += linhas.count >= Self.limiteBusca ? " · as \(Self.limiteBusca) mais novas" : " · \(linhas.count) achadas"
        } else {
            t += " · \(linhas.count) neste dia"
        }
        return t
    }

    @ViewBuilder private var conteudo: some View {
        if carregou && linhas.isEmpty {
            Cartao(titulo: buscando ? "Nada achado" : "Nada neste dia", icone: "doc.text.magnifyingglass") {
                Text(textoVazio)
                    .font(.subheadline)
                    .foregroundStyle(Tema.texto2)
            }
        } else {
            ForEach(grupos) { g in
                Cartao(titulo: g.titulo, icone: buscando ? "calendar" : "clock") {
                    ForEach(g.linhas) { l in
                        Button {
                            detalhe = l
                        } label: {
                            LinhaLogView(l: l, destaque: perto(l))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .id(g.id)
            }
        }
    }

    private var textoVazio: String {
        if buscando { return "Nenhuma linha com esse texto. A busca ignora maiúsculas e acentos." }
        if !todas { return "Nenhuma linha neste dia com as categorias escolhidas." }
        if log.total == 0 {
            return "O log chega do Worker (firmware 1.0.2 em diante) e, perto do nobreak, pelo Bluetooth (1.0.3 em diante). Puxe para baixo para atualizar."
        }
        return "Nenhuma linha neste dia."
    }

    // MARK: grupos (por hora no dia; por dia na busca)

    private struct Grupo: Identifiable {
        let id: String
        let titulo: String
        let linhas: [LinhaLog]
    }

    private var grupos: [Grupo] {
        var ordem: [String] = []
        var titulos: [String: String] = [:]
        var porChave: [String: [LinhaLog]] = [:]
        for l in linhas {
            let chave: String
            let titulo: String
            if let d = l.data {
                if buscando {
                    let inicio = FmtLog.inicioDoDia(d)
                    chave = "d-\(Int(inicio.timeIntervalSince1970))"
                    titulo = FmtLog.diaLongo.string(from: d).capitalized
                } else {
                    let h = FmtLog.calendario.component(.hour, from: d)
                    chave = "h-\(h)"
                    titulo = (h < 10 ? "0" : "") + "\(h) h"
                }
            } else {
                chave = "sem-hora"
                titulo = "Sem hora"
            }
            if porChave[chave] == nil {
                ordem.append(chave)
                titulos[chave] = titulo
            }
            porChave[chave, default: []].append(l)
        }
        return ordem.map { Grupo(id: $0, titulo: titulos[$0] ?? $0, linhas: porChave[$0] ?? []) }
    }

    private func perto(_ l: LinhaLog) -> Bool {
        guard let a = alvo, let d = l.data else { return false }
        return abs(d.timeIntervalSince(a)) <= 180
    }

    /// O que vai no compartilhar: as linhas da tela, da mais velha para a mais nova.
    private var exportado: String {
        let titulo = buscando
            ? "Log do nobreak, busca \"\(textoBusca)\""
            : "Log do nobreak, " + FmtLog.diaLongo.string(from: dia)
        var t = titulo + "\n"
        for l in linhas.reversed() {
            let quando = l.data.map { FmtLog.diaHora.string(from: $0) } ?? "sem hora (boot \(l.boot))"
            t += quando + "  " + l.texto + "\n"
        }
        return t
    }

    // MARK: ações

    private func recarrega() async {
        let texto = textoBusca
        let novas: [LinhaLog]
        if !texto.isEmpty {
            try? await Task.sleep(for: .milliseconds(250))  // espera parar de digitar
            if Task.isCancelled { return }
            novas = await log.banco.busca(texto, cats: cats, limite: Self.limiteBusca)
        } else {
            let ini = Int64(dia.timeIntervalSince1970)
            let amanha = FmtLog.calendario.date(byAdding: .day, value: 1, to: dia) ?? dia.addingTimeInterval(86400)
            novas = await log.banco.entre(ini, Int64(amanha.timeIntervalSince1970), cats: cats)
        }
        if Task.isCancelled { return }
        linhas = novas
        carregou = true
        if let a = alvo, !buscando {
            rolarPara = "h-\(FmtLog.calendario.component(.hour, from: a))"
        }
    }

    private func laco() async {
        await log.atualizaTotal()
        while !Task.isCancelled {
            await log.sincroniza()
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func mudaDia(_ n: Int) {
        guard let novo = FmtLog.calendario.date(byAdding: .day, value: n, to: dia) else { return }
        dia = FmtLog.inicioDoDia(min(novo, Date()))
        alvo = nil
    }

    private func alterna(_ c: CatLog) {
        if todas {
            cats = [c]
            return
        }
        if cats.contains(c) { cats.remove(c) } else { cats.insert(c) }
        if cats.isEmpty { cats = Set(CatLog.allCases) }
    }

    /// Pedido de fora (Eventos): abre o dia e marca a hora; sem hora, busca a linha do evento.
    private func aplica(_ f: FocoLog?) {
        guard let f else { return }
        log.foco = nil
        cats = Set(CatLog.allCases)
        if let d = f.data {
            busca = ""
            dia = FmtLog.inicioDoDia(d)
            alvo = d
        } else if let t = f.texto {
            alvo = nil
            busca = t
        }
    }

    private func verPerto(_ l: LinhaLog) {
        guard let d = l.data else { return }
        cats = Set(CatLog.allCases)
        busca = ""
        dia = FmtLog.inicioDoDia(d)
        alvo = d
    }
}

/// Uma linha na lista: hora, ícone da categoria e o texto (sem o prefixo).
struct LinhaLogView: View {
    let l: LinhaLog
    var destaque = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(FmtLog.horaTexto(l))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Tema.texto2)
            Image(systemName: l.categoria.icone)
                .font(.caption)
                .foregroundStyle(l.categoria.cor)
                .frame(width: 16)
            Text(l.textoCurto)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(destaque ? Tema.acento.opacity(0.18) : Color.clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
    }
}

extension CatLog {
    var cor: Color {
        switch self {
        case .evento: return Tema.laranja
        case .estado: return Tema.texto2
        case .nobreak: return Tema.vermelho
        case .wifi: return Tema.acento
        case .worker: return Tema.verde
        case .bluetooth: return Tema.acento
        case .comando: return Tema.amarelo
        case .sistema: return Tema.texto2
        case .outro: return Tema.texto2
        }
    }
}

/// Uma linha inteira, com o resto dos dados e o atalho para ver o que aconteceu perto.
struct DetalheLogView: View {
    let l: LinhaLog
    var verPerto: () -> Void
    @Environment(\.dismiss) private var fechar

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Cartao(titulo: l.categoria.nome, icone: l.categoria.icone) {
                        Text(l.texto)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Cartao(titulo: "Quando", icone: "clock") {
                        LinhaInfo(rotulo: "Data e hora", valor: quando)
                        LinhaInfo(rotulo: "Linha", valor: "#\(l.numero)")
                        LinhaInfo(rotulo: "Boot do ESP", valor: "\(l.boot)")
                        LinhaInfo(rotulo: "Ligado havia", valor: Fmt.duracao(Int(l.uptime)))
                        LinhaInfo(rotulo: "Placa (instância)", valor: String(format: "%08x", l.instancia))
                    }
                    if l.data != nil {
                        BotaoPrincipal(titulo: "Ver o que aconteceu perto", icone: "clock.arrow.circlepath") {
                            fechar()
                            verPerto()
                        }
                    }
                    Button {
                        UIPasteboard.general.string = quando + "  " + l.texto
                    } label: {
                        Label("Copiar a linha", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                .padding()
            }
            .navigationTitle("Linha do log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { fechar() }
                }
            }
            .telaEscura()
        }
        .presentationDetents([.medium, .large])
    }

    private var quando: String {
        guard let d = l.data else { return "sem hora (boot \(l.boot), \(Fmt.duracao(Int(l.uptime))) depois de ligar)" }
        return FmtLog.diaHora.string(from: d) + (l.hora > 0 ? "" : " (estimada)")
    }
}
