import Foundation

struct TripSegment: Identifiable {
    let id: String
    let memberID: UUID
    let points: [RoutePointDTO]
    func visiblePoints(at time: Int64) -> ArraySlice<RoutePointDTO> {
        var low = 0, high = points.count
        while low < high {
            let mid = (low + high) / 2
            if points[mid].capturedAtMs <= time { low = mid + 1 } else { high = mid }
        }
        return points.prefix(low)
    }
}
struct TripGap: Identifiable {
    let from: RoutePointDTO
    let to: RoutePointDTO
    var id: String { "gap-\(from.memberID)-\(from.pointID)-\(to.pointID)" }
    var memberID: UUID { from.memberID }
    func endpoint(at time: Int64) -> (latitude: Double, longitude: Double) {
        let fraction = min(1, max(0, Double(time - from.capturedAtMs) / Double(to.capturedAtMs - from.capturedAtMs)))
        return (from.latitude + (to.latitude - from.latitude) * fraction,
                from.longitude + (to.longitude - from.longitude) * fraction)
    }
}
enum TripTimeline {
    /// Join missing samples only within the same sharing session.
    static func gaps(_ segments: [TripSegment]) -> [TripGap] {
        var result: [TripGap] = []
        for values in Dictionary(grouping: segments, by: \.memberID).values {
            let sorted = values.sorted { $0.points[0].capturedAtMs < $1.points[0].capturedAtMs }
            for (previous, next) in zip(sorted, sorted.dropFirst()) {
                guard let from = previous.points.last, let to = next.points.first,
                      from.sharingEpoch == to.sharingEpoch,
                      to.capturedAtMs - from.capturedAtMs > maximumGap else { continue }
                result.append(TripGap(from: from, to: to))
            }
        }
        return result.sorted { $0.id < $1.id }
    }
    static let maximumGap: Int64 = 120_000
    static func segments(_ points: [RoutePointDTO]) -> [TripSegment] {
        var result: [TripSegment] = []
        for (memberID, values) in Dictionary(grouping: points, by: \.memberID) {
            let sorted = values.filter { $0.latitude.isFinite && $0.longitude.isFinite && abs($0.latitude) <= 90 && abs($0.longitude) <= 180 }
                .sorted { ($0.capturedAtMs, $0.pointID) < ($1.capturedAtMs, $1.pointID) }
            var group: [RoutePointDTO] = []
            for p in sorted {
                if let last = group.last, last.sharingEpoch != p.sharingEpoch || p.capturedAtMs - last.capturedAtMs > maximumGap {
                    result.append(.init(id: "\(memberID)-\(group[0].pointID)", memberID: memberID, points: group)); group = []
                }
                group.append(p)
            }
            if let first = group.first { result.append(.init(id: "\(memberID)-\(first.pointID)", memberID: memberID, points: group)) }
        }
        return result.sorted { $0.id < $1.id }
    }
    static func isLatest(_ segment: TripSegment, among segments: [TripSegment], at time: Int64) -> Bool {
        guard let first = segment.points.first, first.capturedAtMs <= time else { return false }
        return !segments.contains { other in
            other.memberID == segment.memberID && other.id != segment.id &&
            (other.points.first?.capturedAtMs ?? .max) <= time &&
            (other.points.first?.capturedAtMs ?? .min) > first.capturedAtMs
        }
    }
    static func position(in segment: TripSegment, among segments: [TripSegment], at time: Int64) -> (latitude: Double, longitude: Double)? {
        guard isLatest(segment, among: segments, at: time) else { return nil }
        if let gap = gaps(segments).first(where: { $0.from.pointID == segment.points.last?.pointID && $0.memberID == segment.memberID && time >= $0.from.capturedAtMs && time < $0.to.capturedAtMs }) {
            return gap.endpoint(at: time)
        }
        if let last = segment.points.last, time >= last.capturedAtMs,
           !segments.contains(where: { $0.memberID == segment.memberID && ($0.points.first?.capturedAtMs ?? .min) > last.capturedAtMs }) {
            return (last.latitude, last.longitude)
        }
        return position(in: segment, at: time)
    }
    static func position(in segment: TripSegment, at time: Int64) -> (latitude: Double, longitude: Double)? {
        let prefix = segment.visiblePoints(at: time)
        guard let last = prefix.last, time - last.capturedAtMs <= maximumGap else { return nil }
        if prefix.count < segment.points.count {
            let next = segment.points[prefix.count]
            let duration = next.capturedAtMs - last.capturedAtMs
            if duration > 0 {
                let fraction = min(1, max(0, Double(time - last.capturedAtMs) / Double(duration)))
                return (last.latitude + (next.latitude - last.latitude) * fraction, last.longitude + (next.longitude - last.longitude) * fraction)
            }
        }
        return (last.latitude, last.longitude)
    }
}
