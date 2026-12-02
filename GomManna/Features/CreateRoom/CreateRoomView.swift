import SwiftUI

struct CreateRoomView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pendingRoom: Room?
    @State private var model: CreateRoomViewModel
    let onCreate: (Room) -> Void
    init(session: AppSession? = nil, onCreate: @escaping (Room) -> Void) {
        self.onCreate = onCreate
        _model = State(initialValue: CreateRoomViewModel(session: session ?? .shared))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    FormHeading(title: "모임 만들기")
                    Image("RoomBear").resizable().scaledToFit().frame(width: 102, height: 102).frame(maxWidth: .infinity)
                    InputField(title: "방 이름", placeholder: "", text: $model.title)
                    InputField(title: "내 이름", placeholder: "", text: $model.name)
                    TravelColorPicker(title: "우리 방의 색", selection: $model.roomColor)
                    if let error = model.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                }.padding(24)
            }.scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    PrimaryButton(title: model.isLoading ? "생성 중…" : "모임 만들기", disabled: !model.canCreate) {
                        Task { if let room = await model.create() { pendingRoom = room } }
                    }.padding(24).background(AppStyle.background)
                }
                .background(AppStyle.background)
                .toolbarBackground(AppStyle.background, for: .navigationBar)
                .navigationTitle("새 방 만들기").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() }.disabled(model.isLoading) } }
        }.interactiveDismissDisabled(model.isLoading)
        .fullScreenCover(item: $pendingRoom) { room in
            RoomEntryView(room: room, session: model.session) {
                pendingRoom = nil
                onCreate(room)
            }
        }

    }
}
#Preview { CreateRoomView(session: .preview()) { _ in } }
