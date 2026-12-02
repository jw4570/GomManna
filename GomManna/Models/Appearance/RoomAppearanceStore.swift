import Foundation

/// 서버 색상 필드가 없는 버전의 로컬 표시 설정. 생성 후에는 덮어쓰지 않습니다.
@MainActor enum RoomAppearanceStore {
    static func color(for roomID: UUID, defaults: UserDefaults = .standard) -> TravelColor {
        defaults.string(forKey: "GomManna.roomColor.\(roomID)").flatMap(TravelColor.init(rawValue:)) ?? .sage
    }
    @discardableResult static func recordAtCreation(_ color: TravelColor, roomID: UUID, defaults: UserDefaults = .standard) -> Bool {
        let key = "GomManna.roomColor.\(roomID)"
        guard defaults.string(forKey: key) == nil else { return false }
        defaults.set(color.rawValue, forKey: key)
        return true
    }
}
