import Foundation

struct TripSnapshot {
    let detail: TripDetailData
    let userID: UUID
    let points: [RoutePointDTO]
    let notes: [TripNote]
    var photos: [Int64: Data] = [:]
    var videos: [Int64: URL] = [:]
    var segments: [TripSegment] { TripTimeline.segments(points) }
    var start: Int64 { detail.trip.createdAtMs }
    var end: Int64 { max(start + 1, detail.trip.endedAtMs) }
    /// Used only for detecting deletion/revocation during an export, never sent to the server.
    var signature: String {
        let members = detail.members.map { "\($0.id):\($0.historyShared):\($0.leftAtMs ?? 0)" }.sorted().joined(separator: ",")
        let routes = points.map { String($0.pointID) }.sorted().joined(separator: ",")
        let records = notes.map { "\($0.id):\($0.note.photoUploadedAtMs ?? 0):\($0.mediaType)" }.sorted().joined(separator: ",")
        let marks = detail.marks.map { "\($0.markID):\($0.updatedAtMs)" }.sorted().joined(separator: ",")
        return "\(members)|\(routes)|\(records)|\(marks)"
    }
}
