import Foundation
import Observation

/// 차단은 이 기기에만 저장하며 서버에서 상대의 접근을 막는 기능과는 다릅니다.
@MainActor
@Observable final class ContentSafetyViewModel {
    private let defaults: UserDefaults
    private let key: String
    private(set) var blocked: [String: String]
    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults
        self.key = key
        blocked = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }
    func isBlocked(_ userID: UUID) -> Bool { blocked[userID.uuidString] != nil }
    func block(_ member: RoomMember) {
        blocked[member.userID.uuidString] = member.name
        defaults.set(blocked, forKey: key)
    }
    func unblock(_ userID: String) {
        blocked.removeValue(forKey: userID)
        defaults.set(blocked, forKey: key)
    }
    func clear() { blocked = [:]; defaults.removeObject(forKey: key) }
    func visibleContent(_ members: [RoomMember]) -> [RoomMember] {
        members.map { member in
            var value = member
            if isBlocked(member.userID) { value.note = nil }
            return value
        }
    }
    func reportURL(roomID: UUID, member: RoomMember, reason: String) -> URL? {
        guard let email = LegalConfiguration.supportEmail else { return nil }
        var url = URLComponents()
        url.scheme = "mailto"
        url.path = email
        url.queryItems = [
            URLQueryItem(name: "subject", value: "[곰만나 콘텐츠 신고] \(reason)"),
            URLQueryItem(name: "body", value: """
            신고 사유: \(reason)
            모임 ID: \(roomID)
            대상 사용자 ID: \(member.userID)
            대상 멤버 ID: \(member.id)
            메모 ID: \(member.note?.id.uuidString ?? "없음")
            메모 작성 시각(ms): \(member.note.map { String($0.writtenAtMs) } ?? "없음")
            사진 첨부 여부: \(member.note?.photoAvailable == true ? "있음" : "없음")

            상세 설명:

            인증 토큰이나 초대 코드는 보내지 마세요.
            """)
        ]
        return url.url
    }
}
