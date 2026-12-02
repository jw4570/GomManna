import SwiftUI

struct RoomEntryView: View {
    let room: Room
    let session: AppSession
    let onEnter: () -> Void
    @State private var translation: CGFloat = 0
    @State private var model = RoomEntryViewModel()
    private var theme: TravelColor { RoomAppearanceStore.color(for: room.id) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    HomeTravelHero(illustrationOnly: true).frame(width: 358, height: 220).frame(width: 204, height: 204).clipped().clipShape(Circle()).padding(.top, 16).accessibilityHidden(true)
                    Text(room.title).font(.title2.bold()).multilineTextAlignment(.center)
                    HStack(spacing: 4) {
                        ForEach(Array(room.members.prefix(3))) { member in
                            MemberAvatar(character: .bear, size: 54, color: member.id == room.myMemberID ? ProfileViewModel.shared.color : TravelColor.forUser(member.userID))
                        }
                    }
                    Text("일행 \(room.members.count)명").font(.subheadline)
                    Text("내 위치 공유").font(.title3)
                    GeometryReader { geometry in
                        let travel = max(1, (geometry.size.width - 80) / 2)
                        HStack {
                            Text("← 공유").foregroundStyle(.green)
                            Spacer()
                            Text("공유 안 함 →").foregroundStyle(.orange)
                        }.font(.subheadline).padding(.horizontal, 22).frame(height: 88)
                            .background(AppStyle.background, in: Capsule())
                            .overlay {
                                Image("MenuPaw").resizable().scaledToFit().frame(width: 38, height: 34)
                                    .frame(width: 64, height: 64).background(AppStyle.accent, in: Circle())
                                    .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
                                    .offset(x: translation)
                                    .gesture(DragGesture().onChanged { value in
                                        guard !model.saving else { return }
                                        translation = min(travel, max(-travel, value.translation.width))
                                    }.onEnded { _ in
                                        guard !model.saving else { return }
                                        if let enabled = RoomEntryViewModel.choice(translation: Double(translation), travel: Double(travel)) { choose(enabled) }
                                        else { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { translation = 0 } }
                                    })
                                    .accessibilityLabel("위치 공유 선택")
                                    .accessibilityAction(named: "공유하고 입장") { choose(true) }
                                    .accessibilityAction(named: "공유 없이 입장") { choose(false) }
                            }
                    }.frame(height: 88)
                    if model.saving { ProgressView("입장하는 중…") }
                    if let error = model.error { Text(error).font(.caption).foregroundStyle(.red) }
                }.padding(24)
            }
            .background(theme.color.opacity(0.28).ignoresSafeArea())
            .navigationTitle("우리 여행").navigationBarTitleDisplayMode(.inline)
        }.interactiveDismissDisabled().foregroundStyle(AppStyle.ink)
    }
    private func choose(_ enabled: Bool) {
        guard !model.saving else { return }
        Task {
            if await model.enter(sharing: enabled, room: room, session: session) { onEnter() }
            else { translation = 0 }
        }
    }
}
