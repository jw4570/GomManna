import Foundation

@MainActor enum TripHistoryChecks {
    static func run() async throws {
        precondition(RoomEntryViewModel.choice(translation: 0, travel: 100) == nil)
        precondition(RoomEntryViewModel.choice(translation: -40, travel: 100) == nil)
        precondition(RoomEntryViewModel.choice(translation: -90, travel: 100) == true)
        precondition(RoomEntryViewModel.choice(translation: 90, travel: 100) == false)
        precondition(TravelColor.allCases.count == 10 && Set(TravelColor.allCases.map(\.hex)).count == 10)
        let paletteDefaults = UserDefaults(suiteName: "GomManna.palette-check")!
        let paletteRoom = UUID()
        precondition(RoomAppearanceStore.recordAtCreation(.coral, roomID: paletteRoom, defaults: paletteDefaults))
        precondition(!RoomAppearanceStore.recordAtCreation(.sky, roomID: paletteRoom, defaults: paletteDefaults))
        precondition(RoomAppearanceStore.color(for: paletteRoom, defaults: paletteDefaults) == .coral)
        paletteDefaults.removePersistentDomain(forName: "GomManna.palette-check")
        let member = UUID()
        func point(_ id: Int64, _ time: Int64, _ epoch: Int64 = 1, _ latitude: Double = 37) -> RoutePointDTO {
            RoutePointDTO(pointID: id, memberID: member, latitude: latitude, longitude: 127,
                          accuracyM: 5, capturedAtMs: time, receivedAtMs: time, sharingEpoch: epoch, sequence: id)
        }
        let segments = TripTimeline.segments([point(5, 400_000), point(2, 60_000, 1, 38),
                                              point(1, 0), point(3, 80_000, 2), point(4, 90_000, 2),
                                              point(6, 410_000, 1, .nan)])
        precondition(segments.count == 3, "Epoch changes and >2 minute gaps must split routes; invalid coordinates must be ignored")
        precondition(TripTimeline.gaps(segments).isEmpty, "Do not bridge separate sharing epochs")
        let missing = TripTimeline.segments([point(1, 0), point(2, 180_000)])
        precondition(TripTimeline.gaps(missing).count == 1)
        precondition(TripTimeline.gaps(missing)[0].from.pointID == 1 && TripTimeline.gaps(missing)[0].to.pointID == 2)
        let interpolation = TripTimeline.segments([point(1, 0, 1, 37), point(2, 180_000, 1, 39)])
        let beginning = interpolation.first { $0.points[0].pointID == 1 }!
        precondition(TripTimeline.position(in: beginning, among: interpolation, at: 90_000)?.latitude == 38)
        precondition(TripTimeline.position(in: beginning, among: interpolation, at: 179_000) != nil)
        precondition(TripTimeline.gaps(interpolation)[0].endpoint(at: 90_000).latitude == 38)
        let final = interpolation.first { $0.points[0].pointID == 2 }!
        precondition(TripTimeline.position(in: final, among: interpolation, at: 900_000)?.latitude == 39)
        let first = segments.first { $0.points.first?.pointID == 1 }!
        let second = segments.first { $0.points.first?.pointID == 3 }!
        precondition(first.visiblePoints(at: 30_000).count == 1)
        precondition(TripTimeline.position(in: first, at: 30_000)?.latitude == 37.5)
        precondition(!TripTimeline.isLatest(first, among: segments, at: 85_000))
        precondition(TripTimeline.isLatest(second, among: segments, at: 85_000))
        precondition(TripTimeline.position(in: second, at: 300_000) == nil)
        let json = Data("""
        {"room_id":"\(UUID())","title":"종료된 여행","created_at_ms":1,"ended_at_ms":2,"expires_at_ms":3}
        """.utf8)
        let summary = try JSONDecoder().decode(TripSummary.self, from: json)
        precondition(summary.hasExpired && summary.endedAtMs == 2)
        let source = MockAPIService()
        let repo = AppRepositories.mock(service: source)
        let token = try await repo.auth.accessToken()
        let trips = try await repo.trips!.service.list(offset: 0, token: token)
        precondition(!trips.isEmpty)
        let trip = trips[0]
        let initiallyShared = try await repo.trips!.service.sharing(id: trip.id, token: token)
        precondition(!initiallyShared)
        try await repo.trips!.service.setSharing(id: trip.id, enabled: true, token: token)
        let enabled = try await repo.trips!.service.sharing(id: trip.id, token: token)
        precondition(enabled)
        let detail = try await repo.trips!.service.detail(id: trip.id, token: token)
        let points = try await repo.trips!.routes(id: trip.id, memberID: detail.members[0].id, token: token)
        precondition(!points.isEmpty)
        let notes = try await repo.trips!.notes(id: trip.id, token: token)
        precondition(!notes.isEmpty)
        print("Trip history checks passed: DTO, timeline gaps/epochs, interpolation, consent, route and note loading")
    }
}
