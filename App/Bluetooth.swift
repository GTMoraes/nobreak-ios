import CoreBluetooth
import Foundation

/// Conexão Bluetooth com o ESP do nobreak, no jeito do Adaptador: procura pelo serviço, conecta, e
/// depois de qualquer queda deixa um pedido de conexão pendente (o iOS reconecta sozinho quando o ESP
/// reaparece, também com o app em segundo plano, pelo modo bluetooth-central).
///
/// Em segundo plano o app fica assinado só no "evento" (o iPhone acorda só quando acontece alguma
/// coisa); o "estado", que chega a cada 2 s, só com a tela aberta ou com a Atividade ao Vivo na tela.
///
/// 1.3: com a restauração do Bluetooth, se o iOS encerrar o app para liberar memória, ele relança o app
/// em segundo plano quando o ESP manda um evento (a queda, por exemplo), em vez de perder a conexão.
final class Bluetooth: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum Situacao: Equatable {
        case desligado, semPermissao, procurando, conectando, conectado

        var texto: String {
            switch self {
            case .desligado: return "Bluetooth desligado"
            case .semPermissao: return "Sem permissão de Bluetooth"
            case .procurando: return "Procurando o nobreak"
            case .conectando: return "Conectando"
            case .conectado: return "Bluetooth"
            }
        }
    }

    weak var dono: Nobreak?
    private var central: CBCentralManager!
    private var periferico: CBPeripheral?
    private var chEstado: CBCharacteristic?
    private var chEvento: CBCharacteristic?
    private var chComando: CBCharacteristic?
    private var chResposta: CBCharacteristic?
    private(set) var situacao: Situacao = .desligado
    private var estadoAssinado = false   // a tela aberta (Nobreak.fase) liga
    private let chaveId = "nobreak.periferico"

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "nobreak.central"])
    }

    var pronto: Bool { periferico?.state == .connected && chComando != nil && situacao == .conectado }

    @discardableResult
    func escreve(_ d: Data) -> Bool {
        guard let p = periferico, let ch = chComando, p.state == .connected else { return false }
        p.writeValue(d, for: ch, type: .withResponse)
        return true
    }

    /// Tela aberta: assina o estado. Em segundo plano: só o evento.
    func assinaEstado(_ sim: Bool) {
        estadoAssinado = sim
        guard let p = periferico, let ch = chEstado, p.state == .connected else { return }
        p.setNotifyValue(sim, for: ch)
        if sim { p.readValue(for: ch) }
    }

    /// Esquece o ESP guardado e procura de novo (troca de placa, por exemplo).
    func esquecer() {
        UserDefaults.standard.removeObject(forKey: chaveId)
        if let p = periferico { central.cancelPeripheralConnection(p) }
        periferico = nil
        limpa()
        procura()
    }

    private func muda(_ s: Situacao) {
        situacao = s
        MainActor.assumeIsolated { _ = self.dono?.bleMudou(s) }
    }

    private func procura() {
        guard central.state == .poweredOn else { return }
        if let txt = UserDefaults.standard.string(forKey: chaveId), let id = UUID(uuidString: txt),
           let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            conecta(p)
            return
        }
        if let p = central.retrieveConnectedPeripherals(withServices: [UUIDs.servico]).first {
            conecta(p)
            return
        }
        muda(.procurando)
        central.scanForPeripherals(withServices: [UUIDs.servico], options: nil)
    }

    private func conecta(_ p: CBPeripheral) {
        periferico = p
        p.delegate = self
        muda(.conectando)
        if p.state == .connected {
            // restaurado pelo iOS já conectado: só refaz as características (o didConnect não vem)
            p.discoverServices([UUIDs.servico])
        } else {
            central.connect(p, options: nil)
        }
    }

    private func limpa() {
        chEstado = nil
        chEvento = nil
        chComando = nil
        chResposta = nil
    }

    // MARK: central

    /// O iOS relançou o app em segundo plano por causa do Bluetooth: retoma o ESP que estava guardado.
    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = ps.first {
            periferico = p
            p.delegate = self
        }
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            procura()
        case .unauthorized:
            limpa()
            muda(.semPermissao)
        default:
            limpa()
            muda(.desligado)
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        c.stopScan()
        UserDefaults.standard.set(p.identifier.uuidString, forKey: chaveId)
        conecta(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([UUIDs.servico])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        limpa()
        muda(.procurando)
        c.connect(p, options: nil)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        limpa()
        muda(.procurando)
        // pedido pendente: o iOS conecta de novo quando o ESP aparecer (vale em segundo plano)
        c.connect(p, options: nil)
    }

    // MARK: periférico

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where s.uuid == UUIDs.servico {
            // todas as quatro: uma esquecida aqui fica nil para sempre (o workflow confere)
            p.discoverCharacteristics([UUIDs.estado, UUIDs.evento, UUIDs.comando, UUIDs.resposta], for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            if ch.uuid == UUIDs.estado {
                chEstado = ch
                if estadoAssinado { p.setNotifyValue(true, for: ch) }
                p.readValue(for: ch)
            } else if ch.uuid == UUIDs.evento {
                chEvento = ch
                p.setNotifyValue(true, for: ch)
            } else if ch.uuid == UUIDs.comando {
                chComando = ch
            } else if ch.uuid == UUIDs.resposta {
                chResposta = ch
                p.setNotifyValue(true, for: ch)
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        // pronto quando a resposta estiver assinada: antes disso, comando nenhum tem volta
        if ch.uuid == UUIDs.resposta, ch.isNotifying, error == nil, chComando != nil {
            muda(.conectado)
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard error == nil, let d = ch.value else { return }
        let u = ch.uuid
        MainActor.assumeIsolated { _ = self.dono?.bleRecebeu(u, d) }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        guard let e = error else { return }
        let m = e.localizedDescription
        MainActor.assumeIsolated { _ = self.dono?.bleFalhouEscrita(m) }
    }
}
