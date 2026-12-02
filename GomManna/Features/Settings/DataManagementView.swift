import SwiftUI

struct DataManagementView: View {
    @Bindable var model: SettingsViewModel
    @State private var confirmingNoteDeletion = false
    @State private var deletingRoom: SavedRoomRecord?
    @State private var routeOnly = false
    @State private var confirmingAccount = false
    @State private var viewingRoom: SavedRoomRecord?
    var body: some View {
        List {
            Section {
                if let room = model.room {
                    LabeledContent("참여 중인 모임", value: room.title)
                    LabeledContent("내 위치 공유", value: model.me?.isSharing == true ? "켜짐" : "꺼짐")
                    Button("위치 공유 끄기") { Task { await model.stopSharing() } }
                        .disabled(model.me?.isSharing != true || model.busy)
                    Button("메모와 사진 삭제", role: .destructive) { confirmingNoteDeletion = true }
                        .disabled(model.busy)
                } else { Text("참여 중인 모임 없음").foregroundStyle(.secondary) }
                AppDisclosure(title: "공유 중단과 삭제", text: "위치 공유를 꺼도 저장된 기록은 남습니다. 여행 기록 공개 여부는 모임의 기록 공유 설정에서 변경할 수 있습니다. 다른 사람이 저장한 파일은 회수할 수 없습니다.")
            } header: { Text("현재 모임") }
            Section {
                ForEach(model.session.savedRooms) { room in
                    DisclosureGroup(room.title) {
                        if room.inactive { Text("이전 모임").font(.caption).foregroundStyle(.secondary) }
                        Button("내 경로 보기") { viewingRoom = room }
                        Button("내 경로만 삭제", role: .destructive) { routeOnly = true; deletingRoom = room }
                        Button("내 데이터 모두 삭제", role: .destructive) { routeOnly = false; deletingRoom = room }
                    }
                }
                if model.session.savedRooms.isEmpty { Text("저장된 모임 없음").foregroundStyle(.secondary) }
                AppDisclosure(title: "삭제 범위", text: "전체 삭제는 이 모임의 내 위치, 메모, 사진, 경로, 마커, 배터리 정보를 지우고 위치 공유를 끕니다. 경로만 삭제하면 위치 공유 중 이후 경로는 다시 기록됩니다. 이미 삭제된 모임은 조회할 수 없습니다.")
            } header: { Text("모임별 기록") }
            Section {
                Button("계정 삭제", role: .destructive) { confirmingAccount = true }
                    .disabled(model.busy || model.session.recoveryNeeded)
            }
            Section {
                AppDisclosure(title: "보관 및 삭제 기준", text: "모임 종료 48시간 후 중간에 나간 사람을 포함한 모임 데이터를 삭제합니다. 모든 현재 참가자가 위치 공유를 끈 상태가 48시간 유지되거나, 위치와 기기 상태 갱신이 10분간 없는 시점부터 48시간이 지나면 현재 참가자 데이터를 정리합니다. 공유나 갱신이 재개되면 해당 기한을 다시 계산하며, 먼저 시작된 삭제 기한은 모임 종료로 연장되지 않습니다. 실제 삭제는 서버 작업과 사진 정리 상황에 따라 지연될 수 있습니다.")
                NavigationLink("개인정보처리방침") { LegalDocumentView(document: .privacy) }
            }
            if model.busy { ProgressView() }
            AppFeedback(message: model.message, error: model.error)
        }
        .appScreenBackground()
        .navigationTitle("내 데이터").navigationBarTitleDisplayMode(.inline)
        .disabled(model.busy)
        .confirmationDialog("메모와 첨부 사진을 삭제할까요?", isPresented: $confirmingNoteDeletion, titleVisibility: .visible) {
            Button("메모와 사진 삭제", role: .destructive) { Task { await model.deleteNote() } }
        } message: { Text("현재 모임의 내 메모와 사진이 삭제됩니다. 복구할 수 없습니다.") }
        .confirmationDialog(routeOnly ? "이 모임의 내 경로를 삭제할까요?" : "이 모임의 내 데이터를 모두 삭제할까요?",
            isPresented: Binding(get: { deletingRoom != nil }, set: { if !$0 { deletingRoom = nil } }), titleVisibility: .visible) {
                if let room = deletingRoom {
                    Button(routeOnly ? "내 경로 삭제" : "내 데이터 모두 삭제", role: .destructive) {
                        let onlyRoute = routeOnly
                        Task { await model.deleteRoomData(room.id, routeOnly: onlyRoute) }
                    }
                }
            } message: { Text("삭제한 기록은 복구할 수 없습니다. 다른 참가자의 기록은 유지됩니다.") }
        .confirmationDialog("계정을 삭제할까요?", isPresented: $confirmingAccount, titleVisibility: .visible) {
            Button("계정 삭제", role: .destructive) { Task { await model.deleteAccount() } }
        } message: { Text("모든 모임의 내 기록과 계정이 삭제됩니다. 방장은 다른 참가자에게 이전되거나 모임이 종료됩니다. 복구할 수 없습니다. 사진 파일 정리는 순차적으로 진행됩니다.") }
        .sheet(item: $viewingRoom) { room in RoutesView(roomID: room.id, title: room.title, session: model.session) }
    }
}
