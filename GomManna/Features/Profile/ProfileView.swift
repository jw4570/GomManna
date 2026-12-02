import SwiftUI

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    var session: AppSession = .shared
    @State private var model = ProfileViewModel.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    MemberAvatar(character: model.character, size: 88, color: model.color).padding(.top, 16)
                    TravelColorPicker(title: "곰 색상", selection: $model.color)
                    if model.saving { ProgressView() }
                    if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }

                }.padding(24)
            }
            .background(AppStyle.background)
            .navigationTitle("내 프로필").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }.tint(AppStyle.accent)
    }
}
#Preview { ProfileView() }
