import Foundation

@MainActor enum MultipleRoomChecks {
    static func run() async throws {
        let suite = "GomManna.multiple-rooms.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let repositories = AppRepositories.mock(service: MockAPIService())
        let session = AppSession(repositories: repositories, defaults: defaults, storageKey: "rooms")
        await session.prepare()
        func create(_ title: String) async -> Room {
            let model = CreateRoomViewModel(session: session)
            model.title = title; model.name = "방장"
            guard let room = await model.create() else { fatalError(model.error ?? "Create failed") }
            return room
        }
        let first = await create("첫 번째 여행")
        let second = await create("두 번째 여행")
        let home = HomeViewModel(session: session)
        precondition(Set(home.activeRooms.map(\.id)) == Set([first.id, second.id]))
        let reopened = await home.selectRoom(first.id)
        precondition(reopened?.id == first.id && session.current?.room.id == first.id)
        precondition(home.activeRooms.count == 2, "Switching must not hide other memberships")
        let restored = AppSession(repositories: repositories, defaults: defaults, storageKey: "rooms")
        await restored.prepare()
        precondition(restored.current?.room.id == first.id)
        precondition(restored.savedRooms.filter { !$0.inactive }.count == 2)
        let end = RoomSettingsViewModel()
        let ended = await end.remove(room: restored.current!.room, session: restored)
        precondition(ended && restored.current == nil)
        precondition(restored.savedRooms.first(where: { $0.id == first.id })?.inactive == true)
        let remaining = try await restored.openSavedRoom(second.id)
        precondition(remaining.id == second.id)
        let token = try await repositories.auth.accessToken()
        try await repositories.rooms.endRoom(roomID: second.id, token: token)
        do { _ = try await restored.openSavedRoom(second.id); preconditionFailure("Ended room must not open") }
        catch { precondition(restored.savedRooms.first(where: { $0.id == second.id })?.inactive == true) }
        print("PASS: multiple rooms retained, switching, relaunch restoration, end only selected room, stale membership validation")
    }
}
