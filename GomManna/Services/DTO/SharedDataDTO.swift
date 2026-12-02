import Foundation

struct UserDTO: Codable {
    let userID: UUID
    let createdAtMs: Int64
    let animalIcon: String
    enum CodingKeys: String, CodingKey {
        case userID = "user_id", createdAtMs = "created_at_ms", animalIcon = "animal_icon"
    }
}
struct UserData: Decodable { let user: UserDTO }
struct DeletionData: Decodable { let deleted: Bool; let storageCleanup: String?
    enum CodingKeys: String, CodingKey { case deleted; case storageCleanup = "storage_cleanup" }
}
struct DeviceStatusDTO: Codable, Hashable {
    let batteryPercent: Int?
    let isCharging: Bool?
    let updatedAtMs: Int64
    let sharingEpoch: Int64
    let status: String
    enum CodingKeys: String, CodingKey {
        case status
        case batteryPercent = "battery_percent", isCharging = "is_charging"
        case updatedAtMs = "updated_at_ms", sharingEpoch = "sharing_epoch"
    }
    var isStale: Bool { status == "stale" || Date().timeIntervalSince1970 * 1000 - Double(updatedAtMs) >= 120_000 }
    var label: String {
        let value = batteryPercent.map { "배터리 \($0)%" } ?? "배터리 확인 불가"
        return value + (isCharging == true ? " · 충전 중" : "") + (isStale ? " · 이전 정보" : "")
    }
}
struct DeviceStatusRequest: Encodable {
    let batteryPercent: Int?
    let isCharging: Bool?
    let sharingEpoch: Int64
    enum CodingKeys: String, CodingKey { case batteryPercent = "battery_percent", isCharging = "is_charging", sharingEpoch = "sharing_epoch" }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(batteryPercent, forKey: .batteryPercent)
        try c.encode(isCharging, forKey: .isCharging)
        try c.encode(sharingEpoch, forKey: .sharingEpoch)
    }
}
struct DeviceStatusData: Decodable { let deviceStatus: DeviceStatusDTO
    enum CodingKeys: String, CodingKey { case deviceStatus = "device_status" }
}
struct MarkDTO: Codable {
    let markID: UUID
    let roomID: UUID
    let creatorUserID: UUID
    let name: String
    let latitude: Double
    let longitude: Double
    let createdAtMs: Int64
    let updatedAtMs: Int64
    enum CodingKeys: String, CodingKey {
        case name, latitude, longitude
        case markID = "mark_id", roomID = "room_id", creatorUserID = "creator_user_id"
        case createdAtMs = "created_at_ms", updatedAtMs = "updated_at_ms"
    }
}
struct MarksData: Decodable { let marks: [MarkDTO] }
struct MarkData: Decodable { let mark: MarkDTO }
struct RoutePointDTO: Codable, Identifiable {
    let pointID: Int64
    let memberID: UUID
    let latitude: Double
    let longitude: Double
    let accuracyM: Double?
    let capturedAtMs: Int64
    let receivedAtMs: Int64
    let sharingEpoch: Int64
    let sequence: Int64
    var id: Int64 { pointID }
    enum CodingKeys: String, CodingKey {
        case latitude, longitude, sequence
        case pointID = "point_id", memberID = "member_id", accuracyM = "accuracy_m"
        case capturedAtMs = "captured_at_ms", receivedAtMs = "received_at_ms", sharingEpoch = "sharing_epoch"
    }
}
struct RoutePageDTO: Decodable {
    let points: [RoutePointDTO]
    let nextAfterID: Int64?
    enum CodingKeys: String, CodingKey { case points; case nextAfterID = "next_after_id" }
}
