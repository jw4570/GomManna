import SwiftUI

struct JoinRoomView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pendingRoom: Room?
    @State private var model: JoinRoomViewModel
    let onJoin: (Room) -> Void
    init(session: AppSession? = nil, onJoin: @escaping (Room) -> Void) {
        _model = State(initialValue: JoinRoomViewModel(session: session ?? .shared))
        self.onJoin = onJoin
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    FormHeading(title: "모임 참여")
                    Picker("참여 방법", selection: $model.method) {
                        ForEach(JoinRoomViewModel.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if model.method == .qr {
                        QRScannerView(onScan: model.scanned)
                            .frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 24))
                    }
                    InputField(title: "초대 코드", placeholder: "6자리 코드", text: $model.code)
                        .textInputAutocapitalization(.characters)
                    InputField(title: "내 이름", placeholder: "", text: $model.name)
                    if let error = model.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                }.padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: model.isLoading ? "입장 중…" : "모임 입장", disabled: !model.canEnter) {
                    Task { if let room = await model.join() { pendingRoom = room } }
                }.padding(24).background(AppStyle.background)
            }
            .background(AppStyle.background)
            .navigationTitle("방 참여하기").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() }.disabled(model.isLoading) } }
            .interactiveDismissDisabled(model.isLoading)
        }        .fullScreenCover(item: $pendingRoom) { room in
            RoomEntryView(room: room, session: model.session) {
                pendingRoom = nil
                onJoin(room)
            }
        }

    }
}
#Preview { JoinRoomView(session: .preview()) { _ in } }
