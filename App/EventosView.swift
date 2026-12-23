import SwiftUI

struct EventosView: View {
    @Environment(Nobreak.self) private var nobreak
    @State private var filtro: GrupoAviso? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        filtros
                        let lista = Array(nobreak.eventos.reversed().filter { filtro == nil || $0.grupo == filtro })
                        if lista.isEmpty {
                            Cartao(titulo: "Nenhum evento", icone: "list.bullet.rectangle") {
                                Text("Os eventos chegam pelo Bluetooth (o ESP guarda os 64 últimos) ou pelo Worker.")
                                    .font(.subheadline)
                                    .foregroundStyle(Tema.texto2)
                            }
                        } else {
                            ForEach(dias(lista)) { dia in
                                Cartao(titulo: dia.id, icone: "calendar") {
                                    ForEach(dia.eventos) { e in
                                        // toque: abre o log na hora do evento
                                        Button {
                                            Self.abreNoLog(e, nobreak)
                                        } label: {
                                            LinhaEvento(e: e)
                                                .contentShape(.rect)
                                        }
                                        .buttonStyle(.plain)
                                        if e.id != dia.eventos.last?.id { Divider().opacity(0.4) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .refreshable {
                if let k = Chaveiro.chave, !nobreak.conectadoPorBluetooth { await nobreak.leInternet(k) }
            }
            .navigationTitle("Eventos")
            .telaEscura()
        }
    }

    private var filtros: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Todos", nil)
                    ForEach(GrupoAviso.allCases) { g in chip(curto(g), g) }
                }
            }
            Text("Toque num evento para ver o log daquele momento.")
                .font(.caption)
                .foregroundStyle(Tema.texto2)
        }
    }

    /// Abre a aba Log no dia e na hora do evento (sem hora: busca a linha dele).
    static func abreNoLog(_ e: Evento, _ nobreak: Nobreak) {
        LogNobreak.shared.foco = FocoLog(data: e.data, texto: "[evento] #\(e.id) ")
        nobreak.pedeAba = 4
    }

    private func chip(_ texto: String, _ g: GrupoAviso?) -> some View {
        Button(texto) { filtro = g }
            .font(.subheadline.weight(filtro == g ? .semibold : .regular))
            .buttonStyle(.glass)
            .tint(filtro == g ? Tema.acento : nil)
    }

    private func curto(_ g: GrupoAviso) -> String {
        switch g {
        case .energia: return "Energia"
        case .bateria: return "Bateria"
        case .carga: return "Sobrecarga"
        case .rede: return "Rede"
        case .falha: return "Falha"
        case .comunicacao: return "Comunicação"
        case .monitor: return "ESP32"
        case .teste: return "Teste"
        }
    }

    private struct Dia: Identifiable {
        let id: String
        let eventos: [Evento]
    }

    /// Agrupa por dia (hora de Recife), do mais novo para o mais velho.
    private func dias(_ lista: [Evento]) -> [Dia] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "America/Recife")
        f.dateFormat = "EEEE, d 'de' MMMM"
        var ordem: [String] = []
        var grupos: [String: [Evento]] = [:]
        for e in lista {
            let chave = e.data.map { f.string(from: $0).capitalized } ?? "Sem hora"
            if grupos[chave] == nil { ordem.append(chave) }
            grupos[chave, default: []].append(e)
        }
        return ordem.map { Dia(id: $0, eventos: grupos[$0] ?? []) }
    }
}
