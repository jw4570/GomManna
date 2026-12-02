import Foundation
import Observation

@MainActor
@Observable final class AppSession {
    static let shared = AppSession()
    let repositories: AppRepositories
    private let defaults: UserDefaults
    private let storageKey: String
    let contentSafety: ContentSafetyViewModel
    let locationSharing: LocationSharingService
    private(set) var current: RoomSession? {
        didSet { locationSharing.synchronize(current) }
    }
    private(set) var ready = false
    private(set) var preparing = false
    var errorMessage: String?
    var inviteCode: String?
    private(set) var recoveryNeeded = false
    private(set) var user: UserDTO?
    private(set) var savedRooms: [SavedRoomRecord] = []
    var endedRoom: Room?
    var dataRevision = 0
    private var refreshing = false
    private var stateRevision = 0
    private struct Membership: Codable { let roomID: UUID; let userID: UUID }

    init(repositories: AppRepositories? = nil, defaults: UserDefaults = .standard, storageKey: String? = nil, locationProvider: (any LocationProviding)? = nil, minimumLocationInterval: TimeInterval = 5) {
        // Configuration uses a valid default HTTPS URL and does not require manual access tokens.
        let resolved = repositories ?? AppEnvironment.makeRepositories()
        self.repositories = resolved
        self.locationSharing = LocationSharingService(repositories: resolved, device: locationProvider, minimumInterval: minimumLocationInterval)
        self.contentSafety = ContentSafetyViewModel(defaults: defaults, key: (storageKey ?? AppEnvironment.persistenceKey) + ".blockedContent")
        self.defaults = defaults
        self.storageKey = storageKey ?? AppEnvironment.persistenceKey
        if let data = defaults.data(forKey: self.storageKey + ".history") {
            savedRooms = (try? JSONDecoder().decode([SavedRoomRecord].self, from: data)) ?? []
        }
        locationSharing.onServerStateChange = { [weak self] error in
            await self?.reconcileLocationError(error)
        }
    }

    static func preview() -> AppSession {
        let value = AppSession(repositories: .mock(service: MockAPIService()), storageKey: "GomManna.preview")
        return value
    }

    func prepare() async {
        guard !preparing, !ready else { return }
        preparing = true
        defer { preparing = false }
        do {
            let initialToken = try await repositories.auth.accessToken()
            if let shared = repositories.shared {
                user = try await shared.user(token: initialToken)
                if let owner = defaults.string(forKey: storageKey + ".owner"), owner != user?.userID.uuidString {
                    savedRooms = []; persistHistory(); defaults.removeObject(forKey: storageKey)
                }
                if let animal = user.flatMap({ AnimalCharacter(rawValue: $0.animalIcon) }) { ProfileViewModel.shared.select(animal) }
            }
            if let data = defaults.data(forKey: storageKey),
               let saved = try? JSONDecoder().decode(Membership.self, from: data) {
                do {
                    let token = try await repositories.auth.accessToken()
                    current = try await repositories.rooms.fetchRoom(roomID: saved.roomID, currentUserID: saved.userID, token: token)
                    if let room = current?.room { remember(room) }
                } catch {
                    if isMissingRoom(error) { clearRoom() } else { throw error }
                }
            }
            ready = true
            errorMessage = nil
        } catch {
            guard !Task.isCancelled, !error.isRequestCancellation else { return }
            errorMessage = describe(error)
        }
    }

    func describe(_ error: Error) -> String {
        if let api = error as? APIRequestError, api.statusCode == 401 {
            recoveryNeeded = true
            locationSharing.suspend()
            return "인증이 만료되었습니다. 새 계정으로 시작하면 기존 모임에 초대 코드로 다시 참여해야 합니다."
        }
        return error.localizedDescription
    }

    func recoverIdentity() async {
        guard !preparing else { return }
        preparing = true
        defer { preparing = false }
        do {
            try await repositories.auth.createNewIdentity()
            contentSafety.clear()
            clearRoom()
            savedRooms = []; persistHistory()
            user = nil
            ProfileViewModel.shared.reset()
            if let shared = repositories.shared {
                let token = try await repositories.auth.accessToken()
                user = try await shared.user(token: token)
            }
            recoveryNeeded = false
            ready = true
            errorMessage = nil
        } catch {
            guard !Task.isCancelled, !error.isRequestCancellation else { return }
            errorMessage = describe(error)
        }
    }

    func enter(_ session: RoomSession) {
        stateRevision += 1
        locationSharing.allowSharing()
        if let previous = current?.room, previous.id != session.room.id { remember(previous) }
        current = session
        endedRoom = nil
        remember(session.room)
        let saved = Membership(roomID: session.room.id, userID: session.myUserID)
        defaults.set(try? JSONEncoder().encode(saved), forKey: storageKey)
    }

    /// A new participation uses automatic trip sharing; returning to an existing room
    /// must preserve any sharing choice previously saved on the server.
    func enterNewMembership(_ value: RoomSession) {
        enter(value)
        defaults.set(true, forKey: storageKey + ".defaultTripSharing." + value.room.id.uuidString)
    }
    func initializeTripSharingIfNeeded(roomID: UUID) async throws {
        let key = storageKey + ".defaultTripSharing." + roomID.uuidString
        guard defaults.bool(forKey: key) else { return }
        guard current?.room.id == roomID, let service = repositories.trips?.service else {
            throw RoomRepository.RepositoryError.unsupportedOperation
        }
        let revision = stateRevision
        let token = try await repositories.auth.accessToken()
        try await service.setSharing(id: roomID, enabled: true, token: token)
        guard current?.room.id == roomID, revision == stateRevision else { throw CancellationError() }
        defaults.removeObject(forKey: key)
        dataRevision += 1
    }

    /// Switch the displayed room only after its membership has been validated.
    func openSavedRoom(_ id: UUID) async throws -> Room {
        guard let userID = user?.userID ?? current?.myUserID,
              savedRooms.contains(where: { $0.id == id && !$0.inactive }) else {
            throw RoomRepository.RepositoryError.currentMemberNotFound
        }
        let revision = stateRevision
        let token = try await repositories.auth.accessToken()
        do {
            let value = try await repositories.rooms.fetchRoom(roomID: id, currentUserID: userID, token: token)
            try Task.checkCancellation()
            guard stateRevision == revision else { throw CancellationError() }
            guard value.status == "active" else {
                throw RoomRepository.RepositoryError.currentMemberNotFound
            }
            enter(value)
            return value.room
        } catch {
            if stateRevision == revision && isMissingRoom(error) {
                if current?.room.id == id { clearRoom() }
                if let index = savedRooms.firstIndex(where: { $0.id == id }) { savedRooms[index].inactive = true; persistHistory() }
            }
            throw error
        }
    }

    func refresh() async throws {
        try Task.checkCancellation()
        while refreshing { try await Task.sleep(for: .milliseconds(50)) }
        guard let snapshot = current else { return }
        let revision = stateRevision
        refreshing = true
        defer { refreshing = false }
        do {
            let token = try await repositories.auth.accessToken()
            let updated = try await repositories.rooms.fetchRoom(roomID: snapshot.room.id, currentUserID: snapshot.myUserID, token: token)
            try Task.checkCancellation()
            guard current?.room.id == snapshot.room.id, stateRevision == revision else { return }
            current = updated
        } catch {
            guard current?.room.id == snapshot.room.id, stateRevision == revision else { return }
            if isMissingRoom(error) {
                clearRoom()
                errorMessage = "종료되었거나 나간 모임입니다."
            }
            throw error
        }
    }

    func clearRoom() {
        if let room = current?.room { remember(room, inactive: true) }
        stateRevision += 1
        current = nil
        locationSharing.allowSharing()
        defaults.removeObject(forKey: storageKey)
    }

    private func persistHistory() {
        defaults.set(try? JSONEncoder().encode(savedRooms), forKey: storageKey + ".history")
        if let owner = user?.userID ?? current?.myUserID { defaults.set(owner.uuidString, forKey: storageKey + ".owner") }
        else if savedRooms.isEmpty { defaults.removeObject(forKey: storageKey + ".owner") }
    }
    func remember(_ room: Room, inactive: Bool = false) {
        savedRooms.removeAll { $0.id == room.id }
        savedRooms.insert(SavedRoomRecord(id: room.id, title: room.title, lastVisited: Date(), inactive: inactive), at: 0)
        persistHistory()
    }
    func forgetRoom(_ id: UUID) { savedRooms.removeAll { $0.id == id }; persistHistory() }
    func deleteOwnData(roomID: UUID, routeOnly: Bool) async throws {
        guard let shared = repositories.shared else { throw RoomRepository.RepositoryError.unsupportedOperation }
        let active = current?.room.id == roomID
        if active && !routeOnly { locationSharing.suspend() }
        let token = try await repositories.auth.accessToken()
        do { try await shared.deleteData(roomID: roomID, routeOnly: routeOnly, token: token) }
        catch {
            // 404 means server retention already removed the room, not a failed account deletion.
            if let api = error as? APIRequestError, api.statusCode == 404 { forgetRoom(roomID) }
            throw error
        }
        dataRevision += 1
        if active && !routeOnly {
            locationSharing.allowSharing()
            do { try await refresh() }
            catch { locationSharing.suspend(); throw error }
        }
    }
    func deleteAccount() async throws {
        guard let shared = repositories.shared else { throw RoomRepository.RepositoryError.unsupportedOperation }
        locationSharing.suspend()
        let token = try await repositories.auth.accessToken()
        do { try await shared.deleteAccount(token: token) }
        catch { locationSharing.allowSharing(); locationSharing.synchronize(current); throw error }
        clearRoom()
        contentSafety.clear()
        user = nil; savedRooms = []; persistHistory()
        ProfileViewModel.shared.reset()
        dataRevision += 1
        recoveryNeeded = true
        errorMessage = "계정 삭제 완료. 다시 이용하려면 새 계정으로 시작해 주세요."
        try repositories.auth.clearIdentity()
    }

    func resumeLocationSharingIfNeeded() { locationSharing.synchronize(current) }

    @discardableResult
    func setSharing(_ enabled: Bool, roomID: UUID) async throws -> SharingState {
        guard let snapshot = current, snapshot.room.id == roomID else { throw CancellationError() }
        stateRevision += 1
        if !enabled { locationSharing.suspend() }
        let token = try await repositories.auth.accessToken()
        let state = try await repositories.sharing.updateSharing(roomID: roomID, enabled: enabled, token: token)
        guard let latest = current, latest.room.id == roomID else { throw CancellationError() }
        stateRevision += 1
        var room = latest.room
        room.members = room.members.map { member in
            guard member.id == state.memberID else { return member }
            var updated = member
            if !state.isSharing || member.sharingEpoch != state.epoch {
                updated.latitude = nil; updated.longitude = nil; updated.note = nil
                updated.capturedAtMs = nil; updated.locationSequence = nil
            }
            updated.isSharing = state.isSharing
            updated.sharingEpoch = state.epoch
            updated.locationStatus = state.isSharing ? (updated.latitude == nil ? .noData : member.locationStatus) : .off
            return updated
        }
        if enabled { locationSharing.allowSharing() }
        current = RoomSession(room: room, hostUserID: latest.hostUserID, myUserID: latest.myUserID,
            sharingEpoch: state.epoch, status: latest.status, createdAtMs: latest.createdAtMs, endedAtMs: latest.endedAtMs)
        return state
    }

    private func reconcileLocationError(_ error: Error) async {
        if let api = error as? APIRequestError, api.statusCode == 401 {
            errorMessage = describe(error)
        } else if isMissingRoom(error) {
            clearRoom()
            errorMessage = "종료되었거나 나간 모임입니다."
        } else {
            do { try await refresh() }
            catch {
                if !Task.isCancelled && !error.isRequestCancellation { errorMessage = describe(error) }
            }
        }
    }

    func receiveInvite(_ text: String) -> Bool {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let code: String
        if let parts = URLComponents(string: raw), parts.scheme?.lowercased() == "gommanna", parts.host == "join" {
            code = parts.queryItems?.first(where: { $0.name == "code" })?.value ?? ""
        } else { code = raw }
        let normalized = code.uppercased()
        let alphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        guard normalized.count == 6, normalized.allSatisfy({ alphabet.contains($0) }) else { return false }
        inviteCode = normalized
        return true
    }

    private func isMissingRoom(_ error: Error) -> Bool {
        if let api = error as? APIRequestError { return [403, 404, 410].contains(api.statusCode) }
        if let repo = error as? RoomRepository.RepositoryError,
           case .currentMemberNotFound = repo { return true }
        return false
    }
}
