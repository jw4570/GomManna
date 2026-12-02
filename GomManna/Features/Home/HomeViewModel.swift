import Foundation
import Observation

@MainActor
@Observable final class HomeViewModel {
    let session: AppSession
    var openingRoom = false
    var activeRooms: [SavedRoomRecord] { session.savedRooms.filter { !$0.inactive } }
    var currentRoom: Room? { session.current?.room }
    var path: [UUID] = []
    var showingCreate = false
    var showingJoin = false
    var showingProfile = false
    var showingSettings = false
    var showingInvite = false
    var showingTrips = false
    var selectedTrip: TripSummary?
    let tripHistory: TripHistoryViewModel
    init(session: AppSession? = nil) {
        let resolved = session ?? .shared
        self.session = resolved
        self.tripHistory = TripHistoryViewModel(session: resolved)
    }
    func enter(_ room: Room) { showingCreate = false; showingJoin = false; openCurrentRoom() }
    func openCurrentRoom() {
        guard let room = currentRoom else { return }
        path = [room.id]
    }
    func remove(_ room: Room) { showingInvite = false; path.removeAll() }
    func refresh() async {
        do { try await session.refresh() }
        catch {
            guard !Task.isCancelled, !error.isRequestCancellation else { return }
            session.errorMessage = session.describe(error)
        }
        await tripHistory.load()
    }
    func selectRoom(_ id: UUID) async -> Room? {
        guard !openingRoom else { return nil }
        openingRoom = true
        defer { openingRoom = false }
        do { return try await session.openSavedRoom(id) }
        catch {
            if !error.isRequestCancellation { session.errorMessage = session.describe(error) }
            return nil
        }
    }
    func acceptInvite() {
        guard session.inviteCode != nil else { return }
        showingJoin = true
    }
}
