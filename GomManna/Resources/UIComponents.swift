import SwiftUI

struct BrandMark: View {
    var size: CGFloat = 64
    var body: some View {
        Image("BrandMark")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("곰만나 로고")
    }
}

struct PrimaryButton: View {
    let title: String
    var secondary = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 18)
                .foregroundStyle(secondary ? AppStyle.accent : AppStyle.onAccent)
                .background(secondary ? AppStyle.accentSoft : AppStyle.accent, in: RoundedRectangle(cornerRadius: 19))
        }.buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.4 : 1)
    }
}

struct InputField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(placeholder, text: $text)
                .padding(18).background(AppStyle.field, in: RoundedRectangle(cornerRadius: 16))
                .autocorrectionDisabled()
        }
    }
}

struct FormHeading: View {
    let title: String
    var subtitle = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 30, weight: .bold))
            if !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24)
    }
}

struct MemberAvatar: View {
    let character: AnimalCharacter
    var size: CGFloat = 44
    var color: TravelColor = .honey
    var body: some View {
        Image("Bear-" + color.rawValue).resizable().scaledToFit()
            .frame(width: size, height: size)
            .background(AppStyle.field, in: Circle())
            .accessibilityLabel("\(color.name) 곰 캐릭터")
    }
}

/// Secondary explanations stay collapsed until requested.
struct AppDisclosure: View {
    let title: String
    let text: String
    var body: some View {
        DisclosureGroup {
            Text(text).font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        } label: {
            Text(title).font(.subheadline)
        }
    }
}

struct AppFeedback: View {
    var message: String? = nil
    var error: String? = nil
    var body: some View {
        if let error {
            Text(error).font(.footnote).foregroundStyle(.red).accessibilityAddTraits(.updatesFrequently)
        } else if let message {
            Text(message).font(.footnote).foregroundStyle(.secondary).accessibilityAddTraits(.updatesFrequently)
        }
    }
}

extension View {
    func appScreenBackground() -> some View {
        scrollContentBackground(.hidden).background(AppStyle.background).tint(AppStyle.ink)
    }
    func appCard(padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(AppStyle.field, in: RoundedRectangle(cornerRadius: 18))
    }
}
