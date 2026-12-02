import Foundation
import Observation

@MainActor @Observable final class RoomEntryViewModel {
    private(set) var saving = false
    var error: String?
    /// Left is explicit sharing consent; partial drags do not submit anything.
    static func choice(translation: Double, travel: Double) -> Bool? {
        guard travel > 0, abs(translation) >= travel * 0.78 else { return nil }
        return translation < 0
    }
    func enter(sharing: Bool, room: Room, session: AppSession) async -> Bool {
        guard !saving else { return false }
        saving = true; error = nil
        defer { saving = false }
        do {
            try await session.initializeTripSharingIfNeeded(roomID: room.id)
            try await session.setSharing(sharing, roomID: room.id)
            return true
        } catch {
            if !error.isRequestCancellation { self.error = session.describe(error) }
            return false
        }
    }
}
