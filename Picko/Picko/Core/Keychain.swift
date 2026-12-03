import Foundation
import Security

/// 토큰 보관용 최소 Keychain 래퍼
enum Keychain {
    private static let service = "com.flight.picko.auth"

    static func set(_ value: String?, for key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// 비로그인 사용자의 대화·비교를 구분하기 위한 임의 식별자. 광고 식별자(IDFA)가 아니며 기기를 추적하지 않는다.
enum DeviceIdentity {
    static let id: String = {
        if let existing = UserDefaults.standard.string(forKey: "deviceId") { return existing }
        let new = UUID().uuidString.lowercased()
        UserDefaults.standard.set(new, forKey: "deviceId")
        return new
    }()
}
