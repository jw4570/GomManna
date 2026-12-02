import Foundation

struct TripSummary: Decodable, Identifiable, Hashable {
    let roomID: UUID
    let title: String
    let createdAtMs: Int64
    let endedAtMs: Int64
    let expiresAtMs: Int64
    var id: UUID { roomID }
    var expiresAt: Date { Date(timeIntervalSince1970: Double(expiresAtMs) / 1000) }
    var endedAt: Date { Date(timeIntervalSince1970: Double(endedAtMs) / 1000) }
    func containsCaptureDate(_ date: Date?) -> Bool {
        guard let date else { return false }
        let value = date.timeIntervalSince1970 * 1000
        return value >= Double(createdAtMs) && value <= Double(endedAtMs)
    }
    var hasExpired: Bool { expiresAt <= Date() }
    enum CodingKeys: String, CodingKey {
        case title
        case roomID = "room_id", createdAtMs = "created_at_ms", endedAtMs = "ended_at_ms", expiresAtMs = "expires_at_ms"
    }
}
struct TripsPage: Decodable { let trips: [TripSummary] }
struct TripMember: Decodable, Identifiable {
    let memberID: UUID
    let userID: UUID
    let nickname: String
    let animalIcon: String
    let joinedAtMs: Int64
    let leftAtMs: Int64?
    let historyShared: Bool
    var id: UUID { memberID }
    var character: AnimalCharacter { AnimalCharacter(rawValue: animalIcon) ?? .bear }
    enum CodingKeys: String, CodingKey {
        case nickname
        case memberID = "member_id", userID = "user_id", animalIcon = "animal_icon"
        case joinedAtMs = "joined_at_ms", leftAtMs = "left_at_ms", historyShared = "history_shared"
    }
}
struct TripDetailData: Decodable {
    let trip: TripSummary
    let members: [TripMember]
    let marks: [MarkDTO]
}
struct TripNote: Decodable, Identifiable {
    let recordID: Int64
    let memberID: UUID
    let note: NoteDTO
    var mediaType = "photo"
    var mediaExtension: String?
    var fileSuffix: String {
        let allowed = ["jpg", "png", "heic", "heif", "mov", "mp4"]
        return "." + (mediaExtension.flatMap { allowed.contains($0) ? $0 : nil } ?? (isVideo ? "mp4" : "jpg"))
    }
    var isVideo: Bool { mediaType == "video" }
    var id: Int64 { recordID }
    enum CodingKeys: String, CodingKey { case recordID = "record_id", memberID = "member_id", mediaType = "media_type", mediaExtension = "media_extension" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recordID = try c.decode(Int64.self, forKey: .recordID)
        memberID = try c.decode(UUID.self, forKey: .memberID)
        note = try NoteDTO(from: decoder)
        mediaExtension = try c.decodeIfPresent(String.self, forKey: .mediaExtension)
        mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType) ?? "photo"
    }
    init(recordID: Int64, memberID: UUID, note: NoteDTO) {
        self.recordID = recordID; self.memberID = memberID; self.note = note
    }
}
struct TripNotesPage: Decodable {
    let notes: [TripNote]
    let nextAfterID: Int64?
    enum CodingKeys: String, CodingKey { case notes; case nextAfterID = "next_after_id" }
}
struct TripSharingData: Decodable {
    let historyShared: Bool
    enum CodingKeys: String, CodingKey { case historyShared = "history_shared" }
}

struct TripUploadedMedia: Decodable { let record: TripNote }
