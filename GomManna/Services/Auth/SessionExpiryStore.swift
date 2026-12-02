import Foundation
import CryptoKit

/// 원문 토큰은 저장하지 않고, 서버에서 받은 만료 시각만 기록합니다. 로컬 시각으로 로그아웃하지 않습니다.
@MainActor
final class SessionExpiryStore {
    static let shared = SessionExpiryStore()
    private var deleted: Set<String> = []
    private func key(_ token: String) -> String { "GomManna.expiry." + SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined() }
    func record(token: String, milliseconds: Int64) {
        let k = key(token)
        guard !deleted.contains(k), milliseconds > 0 else { return }
        UserDefaults.standard.set(max(milliseconds, Int64(UserDefaults.standard.double(forKey: k))), forKey: k)
    }
    func expiry(token: String) -> Date? {
        let value = UserDefaults.standard.double(forKey: key(token))
        return value > 0 ? Date(timeIntervalSince1970: value / 1000) : nil
    }
    func remove(token: String) { let k = key(token); deleted.insert(k); UserDefaults.standard.removeObject(forKey: k) }
}
