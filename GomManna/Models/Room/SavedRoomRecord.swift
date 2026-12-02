import Foundation

/// 참여했던 방의 로컬 목록. 다시 열 때 서버에서 참여 상태를 검증하며 타인 위치는 저장하지 않습니다.
struct SavedRoomRecord: Codable, Identifiable {
    let id: UUID
    var title: String
    var lastVisited: Date
    var inactive = false
}
