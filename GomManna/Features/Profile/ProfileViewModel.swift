import Foundation
import Observation

/// 현재 사용자의 프로필. 다른 멤버의 캐릭터는 이 상태를 사용하지 않습니다.
@Observable final class ProfileViewModel {
    static let shared = ProfileViewModel()
    private(set) var character: AnimalCharacter
    var color: TravelColor = .honey { didSet { defaults.set(color.rawValue, forKey: "GomManna.profile.color") } }
    var saving = false
    var error: String?
    private let defaults: UserDefaults
    private static let storageKey = "GomManna.profile.character"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        color = defaults.string(forKey: "GomManna.profile.color").flatMap(TravelColor.init(rawValue:)) ?? .honey
        if let saved = defaults.string(forKey: Self.storageKey), let animal = AnimalCharacter(rawValue: saved) {
            character = animal
        } else {
            let animal = AnimalCharacter.random()
            character = animal
            defaults.set(animal.rawValue, forKey: Self.storageKey)
        }
    }

    func reset() {
        defaults.removeObject(forKey: Self.storageKey)
        character = .bear
        color = .honey
    }
    func save(_ animal: AnimalCharacter, session: AppSession) async {
        guard !saving, let shared = session.repositories.shared else { return }
        saving = true
        let revision = session.dataRevision
        defer { saving = false }
        do {
            let token = try await session.repositories.auth.accessToken()
            let user = try await shared.profile(animal, token: token)
            guard session.dataRevision == revision, !session.recoveryNeeded else { return }
            select(AnimalCharacter(rawValue: user.animalIcon) ?? .bear)
            if session.current != nil { try await session.refresh() }
            error = nil
        } catch { if !error.isRequestCancellation { self.error = session.describe(error) } }
    }
    func select(_ animal: AnimalCharacter) {
        character = animal
        defaults.set(animal.rawValue, forKey: Self.storageKey)
    }
}
