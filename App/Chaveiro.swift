import Foundation
import Security

/// A chave do nobreak (32 bytes, mostrada em 64 caracteres hexadecimais) fica no Keychain do iPhone,
/// nunca no UserDefaults nem no repositório. É a mesma do ESP e do segredo CHAVE do Worker.
enum Chaveiro {
    private static let servico = "frx9.nobreak"
    private static let conta = "chave"

    static var chaveHex: String? {
        guard let h = le(), h.count == 64, h.allSatisfy(\.isHexDigit) else { return nil }
        return h.lowercased()
    }

    static var chave: Data? { chaveHex.flatMap { Data(hex: $0) } }

    static func guarda(_ hex: String?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: servico,
                                kSecAttrAccount as String: conta]
        SecItemDelete(q as CFDictionary)
        guard let h = hex, !h.isEmpty else { return }
        var novo = q
        novo[kSecValueData as String] = Data(h.lowercased().utf8)
        novo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock  // lida em segundo plano também
        SecItemAdd(novo as CFDictionary, nil)
    }

    static func sorteia() -> String {
        var b = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, b.count, &b) != errSecSuccess {
            b = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
        return b.map { String(format: "%02x", $0) }.joined()
    }

    private static func le() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: servico,
                                kSecAttrAccount as String: conta,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

/// Preferências simples do app (UserDefaults).
enum Pref {
    static let enderecoPadrao = "https://nobreak.frx9.com"

    static var endereco: String {
        get { UserDefaults.standard.string(forKey: "endereco") ?? enderecoPadrao }
        set { UserDefaults.standard.set(newValue, forKey: "endereco") }
    }

    static var enderecoURL: URL? {
        var t = endereco.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        return URL(string: t)
    }

    /// Último seq usado nos comandos assinados (o ESP só aceita crescente).
    static var ultimoSeq: UInt64 {
        get { UInt64(UserDefaults.standard.string(forKey: "ultimoSeq") ?? "0") ?? 0 }
        set { UserDefaults.standard.set(String(newValue), forKey: "ultimoSeq") }
    }

    static func proximoSeq() -> UInt64 {
        let agora = UInt64(Date().timeIntervalSince1970 * 1000)
        let s = max(agora, ultimoSeq + 1)
        ultimoSeq = s
        return s
    }
}
