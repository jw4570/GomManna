import Foundation

@MainActor enum AutomaticTripSharingChecks {
    static func run() async throws {
        let suite = "GomManna.automatic-trip.\(UUID())", source = MockAPIService()
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let repos = AppRepositories.mock(service: source)
        let session = AppSession(repositories: repos, defaults: defaults, storageKey: "host")
        await session.prepare()
        let creator = CreateRoomViewModel(session: session)
        creator.title = "기본 기록 공유 검증"; creator.name = "방장"
        guard let room = await creator.create() else { fatalError(creator.error ?? "Create failed") }
        let entry = RoomEntryViewModel()
        let entered = await entry.enter(sharing: false, room: room, session: session)
        precondition(entered && session.current?.room.members.first?.isSharing == false)
        let token = try await repos.auth.accessToken(), trips = repos.trips!.service
        let automatic = try await trips.sharing(id: room.id, token: token)
        precondition(automatic, "Trip sharing must default ON even if GPS is OFF")
        try await trips.setSharing(id: room.id, enabled: false, token: token)
        let returned = await entry.enter(sharing: false, room: room, session: session)
        precondition(returned)
        let preserved = try await trips.sharing(id: room.id, token: token)
        precondition(!preserved, "Re-entry must preserve an explicit OFF")
        let guestRepos = AppRepositories.mock(service: source)
        try await guestRepos.auth.createNewIdentity()
        let guest = AppSession(repositories: guestRepos, defaults: defaults, storageKey: "guest")
        await guest.prepare()
        let join = JoinRoomViewModel(session: guest); join.code = room.code; join.name = "참가자"
        guard let joined = await join.join() else { fatalError(join.error ?? "Join failed") }
        let guestEntry = RoomEntryViewModel()
        let guestEntered = await guestEntry.enter(sharing: false, room: joined, session: guest)
        precondition(guestEntered)
        let guestToken = try await guestRepos.auth.accessToken()
        let guestAutomatic = try await guestRepos.trips!.service.sharing(id: room.id, token: guestToken)
        precondition(guestAutomatic)
        let hostStillOff = try await trips.sharing(id: room.id, token: token)
        precondition(!hostStillOff, "Other members must not change the host's choice")
        try await repos.rooms.endRoom(roomID: room.id, token: token)
        print("PASS: create/join automatic trip sharing, GPS independence, explicit OFF preserved, per-user isolation")
    }
}
