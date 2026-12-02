import Foundation

enum TravelColor: String, CaseIterable, Identifiable, Codable {
    case honey, coral, sage, sky, lavender, peach, mint, rose, sand, ocean
    var id: String { rawValue }
    static func forUser(_ id: UUID) -> TravelColor {
        let index = id.uuidString.utf8.reduce(0) { ($0 + Int($1)) % allCases.count }
        return allCases[index]
    }
    var name: String {
        switch self {
        case .honey: "허니"
        case .coral: "코랄"
        case .sage: "세이지"
        case .sky: "하늘"
        case .lavender: "라벤더"
        case .peach: "피치"
        case .mint: "민트"
        case .rose: "로즈"
        case .sand: "샌드"
        case .ocean: "바다"
        }
    }
    var hex: UInt32 {
        switch self {
        case .honey: 0xFFD447
        case .coral: 0xF88973
        case .sage: 0xB6CEAB
        case .sky: 0xB2DBE5
        case .lavender: 0xD6CCEE
        case .peach: 0xF5C4A1
        case .mint: 0xA9D9C4
        case .rose: 0xE6B5C8
        case .sand: 0xDFCBA4
        case .ocean: 0x87B4C4
        }
    }
}
