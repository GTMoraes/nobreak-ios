import SwiftUI
import UIKit

struct AjustesView: View {
    @Environment(Nobreak.self) private var nobreak
    @AppStorage("endereco") private var endereco = Pref.enderecoPadrao
    @State private var chaveColada = ""
    @State private var confirmar: Confirmacao? = nil
    @State private var redeEscolhida: RedeVista? = nil
    @State private var senhaWifi = ""
    @State private var reserva = false
    @State private var limites = Ajustes()
    @State private var limitesCarregados = false

    private var perto: Bool { nobreak.conectadoPorBluetooth }

    var body: some View {
        NavigationStack {
            Form {
                conexao
                chave
                wifi
                internet
                limitesSecao
                avisos
                atividadeSecao
                manutencao
                sobre
            }
            .navigationTitle("Ajustes")
            .telaEscura()
            .confirmar($confirmar)
            .onAppear { carregaLimites(forcar: false) }
            .onChange(of: nobreak.ajustes) { _, _ in carregaLimites(forcar: true) }
            .sheet(item: $redeEscolhida) { r in senhaSheet(r) }
        }
    }

    // MARK: conexão

    private var conexao: some View {
        Section {
            LabeledContent("Bluetooth", value: nobreak.ble.texto)
            if let ip = nobreak.info["ip"], !ip.isEmpty {
                LabeledContent("IP do ESP na rede", value: ip)
            }
            if let w = nobreak.info["worker"] {
                LabeledContent("Envio ao Worker", value: w == "ok" ? "ok" : "falhando (\(w))")
            }
            Button("Esquecer este nobreak", role: .destructive) {
                confirmar = Confirmacao(titulo: "Esquecer este nobreak?",
                                        mensagem: "O app procura de novo e conecta no primeiro que achar.",
                                        botao: "Esquecer") { nobreak.esquecerNobreak() }
            }
        } header: {
            Text("Conexão")
        } footer: {
            Text("Perto do nobreak, o app usa o Bluetooth, também em segundo plano. Longe, lê pelo Worker.")
        }
    }

    // MARK: chave

    private var chave: some View {
        Section {
            LabeledContent("No iPhone", value: nobreak.temChave ? "guardada" : "nenhuma")
            if let e = nobreak.estado, perto {
                LabeledContent("No nobreak", value: e.chave ? (e.janela ? "definida (janela aberta)" : "definida") : "nenhuma")
            }
            if nobreak.temChave {
                Button("Copiar a chave (para o segredo CHAVE do Worker)") {
                    UIPasteboard.general.string = Chaveiro.chaveHex
                    nobreak.aviso = "Chave copiada."
                }
                Button("Copiar o link da página (abre em qualquer navegador)") {
                    if let k = Chaveiro.chave {
                        UIPasteboard.general.string = endereco + "/#t=" + tokenLeitura(k)
                        nobreak.aviso = "Link copiado. Abra uma vez no navegador: ele guarda o acesso."
                    }
                }
                if perto, let e = nobreak.estado {
                    if !e.chave {
                        Button("Mandar esta chave ao nobreak") { nobreak.mandaChave(nova: false) }
                    } else {
                        Button("Trocar a chave") {
                            confirmar = Confirmacao(titulo: "Trocar a chave?",
                                                    mensagem: "O nobreak e o iPhone passam a usar uma chave nova. Depois, cole a nova no segredo CHAVE do Worker: até lá, a leitura de longe e os avisos param.",
                                                    botao: "Trocar") { nobreak.trocarChave() }
                        }
                    }
                }
                Button("Apagar a chave do iPhone", role: .destructive) {
                    confirmar = Confirmacao(titulo: "Apagar a chave do iPhone?",
                                            mensagem: "O nobreak e o Worker continuam com ela. Sem a chave, o app não manda comandos nem lê pela internet.",
                                            botao: "Apagar") { nobreak.apagarChave() }
                }
            } else {
                SecureField("Cole a chave (64 caracteres)", text: $chaveColada)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("Guardar a chave colada") {
                    if nobreak.colarChave(chaveColada) {
                        chaveColada = ""
                        nobreak.aviso = "Chave guardada no iPhone."
                    } else {
                        nobreak.aviso = "A chave tem 64 caracteres (0 a 9 e a a f)."
                    }
                }
                .disabled(chaveColada.isEmpty)
                if perto {
                    Button("Gerar uma chave e mandar ao nobreak") { nobreak.mandaChave(nova: true) }
                }
            }
        } header: {
            Text("Chave")
        } footer: {
            Text(textoChave)
        }
    }

    private var textoChave: String {
        let base = "A mesma chave fica no ESP, no Worker e aqui: ela assina os comandos e libera a leitura pela internet."
        if nobreak.temChave { return base }
        if perto, let e = nobreak.estado, e.chave, !e.janela {
            return base + " O nobreak já tem uma: cole a mesma aqui, ou aperte o botão BOOT da placa por 3 s (o LED pisca roxo) para ele aceitar uma nova, gerada aqui."
        }
        return base + " Perto do nobreak, \"Gerar\" cria uma e manda pelo Bluetooth; depois copie e cole no segredo CHAVE do Worker."
    }

    // MARK: Wi-Fi

    private var wifi: some View {
        Section {
            if let w = nobreak.info["wifi1"] {
                LabeledContent("Rede principal", value: w.isEmpty ? "nenhuma" : w)
            }
            if let w = nobreak.info["wifi2"], !w.isEmpty {
                LabeledContent("Rede reserva", value: w)
            }
            if let e = nobreak.estado, perto {
                LabeledContent("Conectado", value: e.wifi ? "sim (\(e.rssi) dBm)" : "não")
            }
            Button {
                nobreak.procurarRedes()
            } label: {
                HStack {
                    Text("Procurar redes")
                    Spacer()
                    if nobreak.procurandoRedes { ProgressView() }
                }
            }
            .disabled(!perto || nobreak.procurandoRedes || !nobreak.temChave)
            ForEach(nobreak.redes) { r in
                Button {
                    senhaWifi = ""
                    redeEscolhida = r
                } label: {
                    HStack {
                        Text(r.nome).foregroundStyle(.primary)
                        Spacer()
                        Text("\(r.rssi) dBm").font(.caption.monospacedDigit()).foregroundStyle(Tema.texto2)
                        if !r.aberta { Image(systemName: "lock.fill").font(.caption).foregroundStyle(Tema.texto2) }
                    }
                }
            }
        } header: {
            Text("Wi-Fi do nobreak")
        } footer: {
            Text(perto ? (nobreak.temChave ? "Só 2,4 GHz. A senha vai pelo Bluetooth, assinada com a chave." : "Primeiro a chave (acima).")
                       : "O Wi-Fi só muda com o iPhone perto do nobreak (Bluetooth).")
        }
    }

    private func senhaSheet(_ r: RedeVista) -> some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Rede", value: r.nome)
                    if !r.aberta {
                        SecureField("Senha", text: $senhaWifi)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Toggle("Usar como rede reserva", isOn: $reserva)
                } footer: {
                    Text("A principal é a que o ESP tenta primeiro; a reserva entra se a principal sumir por 30 s.")
                }
            }
            .navigationTitle("Wi-Fi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { redeEscolhida = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mandar") {
                        nobreak.mandaWifi(nome: r.nome, senha: senhaWifi, reserva: reserva)
                        redeEscolhida = nil
                    }
                    .disabled(!r.aberta && senhaWifi.count < 8)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: internet

    private var internet: some View {
        Section {
            TextField(Pref.enderecoPadrao, text: $endereco)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            if endereco != Pref.enderecoPadrao {
                Button("Voltar ao padrão") { endereco = Pref.enderecoPadrao }
            }
            if let r = nobreak.workerRecebido {
                LabeledContent("Último envio do ESP", value: Fmt.faz(r))
            }
            if let e = nobreak.internetErro {
                Text(e).font(.footnote).foregroundStyle(Tema.laranja)
            }
        } header: {
            Text("Internet (Worker)")
        } footer: {
            Text("O app lê daqui quando o Bluetooth não alcança. É o Worker que manda os avisos: os urgentes pelo Bark, os outros por este app.")
        }
    }

    // MARK: limites

    /// Os valores do nobreak entram na tela na primeira vez e quando mudam lá (depois de mandar, ou ao reconectar).
    private func carregaLimites(forcar: Bool) {
        guard let a = nobreak.ajustes, forcar || !limitesCarregados else { return }
        limites = a
        limitesCarregados = true
    }

    private var limitesSecao: some View {
        Section {
            Stepper("Fator da entrada: \(Fmt.n(limites.fator, 3))", value: $limites.fator, in: 0.5...1.5, step: 0.001)
            Stepper("100% do nobreak = \(Fmt.inteiro(limites.w100)) W", value: $limites.w100, in: 300...6000, step: 5)
            Stepper("Consumo que ele não vê: \(Fmt.inteiro(limites.cargaBase)) W", value: $limites.cargaBase, in: 0...500, step: 10)
            if limites.temBateria {
                Stepper("Baterias de \(limites.ahBateria) Ah", value: $limites.ahBateria, in: 1...200)
                Stepper("Avisar com a bateria em \(limites.avisoBat)%", value: $limites.avisoBat, in: 5...60, step: 5)
            }
            Stepper("Bateria crítica: \(Fmt.n(limites.batBaixa)) V por bateria", value: $limites.batBaixa, in: 9.5...12.8, step: 0.1)
            Stepper("Sobrecarga a partir de \(limites.sobrecarga)%", value: $limites.sobrecarga, in: 30...110, step: 5)
            Stepper("Rede baixa: abaixo de \(limites.redeMin) V", value: $limites.redeMin, in: 120...215)
            Stepper("Rede alta: acima de \(limites.redeMax) V", value: $limites.redeMax, in: 225...270)
            Stepper("Consulta a cada \(limites.intervalo) s", value: $limites.intervalo, in: 1...10)
            if limites.intervalo < 2 {
                Text("1 s não foi testado no KP-594. Antes de deixar assim, faça o teste de quedas (LEVANTAMENTO, seção 3.10).")
                    .font(.footnote)
                    .foregroundStyle(Tema.laranja)
            }
            Button("Mandar ao nobreak") { nobreak.mandaAjustes(limites) }
                .disabled(nobreak.ajustes == nil || limites == nobreak.ajustes || !nobreak.temChave)
            Button("Voltar aos padrões") {
                var p = Ajustes()
                p.temBateria = limites.temBateria
                limites = p
            }
        } header: {
            Text("Limites e calibração")
        } footer: {
            Text(nobreak.ajustes == nil
                 ? "Os valores aparecem quando o app conecta no nobreak pelo Bluetooth."
                 : "Consumo em W = o que ele não vê + % × (100% ÷ 100). O KP-594 marca 1 a 3% até uns 200 W; acima disso, ~17,65 W por 1% (ferro e aspirador, 19/12). A porcentagem da bateria é estimada pelo ESP (energia gasta e queda da tensão); trocar os Ah zera a capacidade aprendida. Padrões: fator 0,821 (display, 19/12), 100% = 1765 W, 150 W que ele não vê, baterias de 7 Ah, aviso em 20%, bateria crítica 11,0 V, sobrecarga 80%, rede de 191 a 233 V (faixa crítica da ANEEL), 2 s.")
        }
    }

    // MARK: avisos

    private var avisos: some View {
        Section {
            ForEach(GrupoPush.allCases) { g in TogglePush(grupo: g) }
            LabeledContent("Situação") {
                Text(AvisosPush.shared.situacao)
                    .multilineTextAlignment(.trailing)
            }
            Button("Testar o aviso do app") {
                Task { nobreak.aviso = await AvisosPush.shared.testarApp() }
            }
            .disabled(!nobreak.temChave)
            Button("Testar os urgentes (toca pelo Bark)") {
                Task { nobreak.aviso = await AvisosPush.shared.testarUrgentes() }
            }
            .disabled(!nobreak.temChave)
            Button("Aviso de teste pelo nobreak (o caminho todo)") { nobreak.testarNoNobreak() }
                .disabled(!nobreak.temChave)
        } header: {
            Text("Avisos do app")
        } footer: {
            Text("Estes chegam pelo próprio Nobreak, com o app fechado e de qualquer lugar. Os urgentes (queda, volta, bateria no limite e crítica, sobrecarga, falha interna e nobreak sem resposta) tocam pelo Bark, mesmo no silencioso. Para os do Nobreak passarem no Não Perturbe, libere o app em Ajustes do iPhone › Foco. Se o push não puder sair, o aviso vai pelo Bark; se a internet cair, perto do nobreak ele vem pelo Bluetooth.")
        }
    }

    // MARK: Atividade ao Vivo (1.3)

    private var la: AtividadeAoVivo { AtividadeAoVivo.shared }

    private var atividadeSecao: some View {
        Section {
            Toggle("Começar sozinha na queda", isOn: Binding(get: { la.ligada }, set: { la.mudaLigada($0) }))
            Picker("Some depois que a energia volta", selection: Binding(get: { la.someMin }, set: { la.mudaSome($0) })) {
                ForEach([1, 5, 15, 30, 60], id: \.self) { m in
                    Text(m == 60 ? "1 h" : "\(m) min").tag(m)
                }
            }
            LabeledContent("Situação") {
                Text(la.situacao)
                    .multilineTextAlignment(.trailing)
            }
            if let w = la.statusWorker {
                LabeledContent("No Worker") {
                    Text(textoWorker(w))
                        .multilineTextAlignment(.trailing)
                }
            }
            Button("Testar agora (some sozinha em 1 min)") {
                Task { nobreak.aviso = await la.testar() }
            }
            .disabled(!nobreak.temChave)
            if la.rodando {
                Button("Tirar da tela agora", role: .destructive) { la.encerrarAgora() }
            }
        } header: {
            Text("Atividade ao Vivo")
        } footer: {
            Text("Na queda de energia, o Worker começa a atividade pelo push da Apple, com o app fechado e de qualquer lugar, e atualiza bateria, autonomia e consumo até a energia voltar. Precisa do app instalado pelo link assinado (o da AltStore não recebe push). Ela aparece sem som: quem toca é o Bark, que avisa a queda mesmo com o iPhone no silencioso.")
        }
    }

    /// "1 aparelho pronto · Apple: ok às 09:45"
    private func textoWorker(_ w: [String: Any]) -> String {
        if (w["configurado"] as? Bool) == false { return "falta o push no Worker (segredos APNS_)" }
        let n = (w["prontos"] as? NSNumber)?.intValue ?? 0
        var t = n == 1 ? "1 aparelho pronto" : "\(n) aparelhos prontos"
        if let a = w["apns"] as? [String: Any], let cod = (a["cod"] as? NSNumber)?.intValue, cod != 0 || a["motivo"] != nil {
            let m = (a["motivo"] as? String) ?? ""
            var r = cod == 200 ? "Apple: ok" : "Apple: \(cod)\(m.isEmpty ? "" : " " + m)"
            if let h = (a["hora"] as? NSNumber)?.doubleValue, h > 0 {
                let f = DateFormatter()
                f.locale = Locale(identifier: "pt_BR")
                f.dateFormat = "dd/MM HH:mm"
                r += " em " + f.string(from: Date(timeIntervalSince1970: h))
            }
            t += " · " + r
        }
        return t
    }

    // MARK: manutenção

    private var manutencao: some View {
        Section {
            Button("Abrir a janela de manutenção (5 min)") { nobreak.abrirJanela() }
                .disabled(!perto || !nobreak.temChave)
            Button("Reiniciar o ESP32", role: .destructive) {
                confirmar = Confirmacao(titulo: "Reiniciar o ESP32?",
                                        mensagem: "A leitura para por uns 5 s e chega um aviso de monitor iniciado.",
                                        botao: "Reiniciar") { nobreak.reiniciarESP() }
            }
            .disabled(!nobreak.temChave)
        } header: {
            Text("Manutenção")
        } footer: {
            Text("A janela libera a atualização do firmware pela rede (atualizar-pela-rede.bat no PC) e a troca da chave.")
        }
    }

    // MARK: sobre

    private var sobre: some View {
        Section {
            LabeledContent("App", value: versaoApp)
            LabeledContent("Build", value: "\(BuildInfo.run) · \(BuildInfo.commit) · \(BuildInfo.date)")
            LinhaAtualizacao()
            if let e = nobreak.estado {
                LabeledContent("Firmware", value: e.versaoFirmware)
                LabeledContent("Leituras", value: "\(Fmt.inteiro(e.validas)) ok, \(Fmt.inteiro(e.falhas)) sem valor")
            }
            if let b = nobreak.info["boots"] { LabeledContent("Boots do ESP", value: b) }
            if let m = nobreak.info["mac"] { LabeledContent("MAC", value: macLegivel(m)) }
        } header: {
            Text("Sobre")
        }
    }

    /// O ESP manda o MAC como número (byte 0 no fim): AC:EB:E6:D9:BD:D8.
    private func macLegivel(_ h: String) -> String {
        guard let v = UInt64(h, radix: 16) else { return h }
        return (0..<6).map { i -> String in
            let t = String(UInt8(truncatingIfNeeded: v >> (8 * UInt64(i))), radix: 16, uppercase: true)
            return t.count < 2 ? "0" + t : t
        }.joined(separator: ":")
    }

    private var versaoApp: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// Liga e desliga um grupo de avisos do app. Fica guardado no iPhone, e o app conta ao Worker, que é quem manda.
struct TogglePush: View {
    let grupo: GrupoPush
    @AppStorage private var ligado: Bool

    init(grupo: GrupoPush) {
        self.grupo = grupo
        _ligado = AppStorage(wrappedValue: true, grupo.chave)
    }

    var body: some View {
        Toggle(grupo.nome, isOn: $ligado)
            .onChange(of: ligado) { _, _ in AvisosPush.shared.confere() }
    }
}
