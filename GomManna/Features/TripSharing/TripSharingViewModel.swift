import Foundation
import Observation

@MainActor @Observable final class TripSharingViewModel {
    var enabled = false
    var loading = false
    var loaded = false
    var confirming = false
    var error: String?
    func load(id: UUID, session: AppSession) async {
        guard let service = session.repositories.trips?.service else { return }
        loading = true; defer { loading = false }
        do {
            let token = try await session.repositories.auth.accessToken()
            enabled = try await service.sharing(id: id, token: token)
            loaded = true; error = nil
        } catch { if !error.isRequestCancellation { self.error = session.describe(error) } }
    }
    func set(_ value: Bool, id: UUID, session: AppSession) async {
        guard !loading, let service = session.repositories.trips?.service else { return }
        loading = true; defer { loading = false }
        do {
            let token = try await session.repositories.auth.accessToken()
            try await service.setSharing(id: id, enabled: value, token: token)
            enabled = value; error = nil; session.dataRevision += 1
        } catch { if !error.isRequestCancellation { self.error = session.describe(error) } }
    }
}
