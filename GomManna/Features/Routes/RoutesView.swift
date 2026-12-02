import SwiftUI
import MapKit

struct RoutesView: View {
    let title: String
    @State private var model: RoutesViewModel
    @State private var confirmingDeletion = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    init(roomID: UUID, title: String, session: AppSession) {
        self.title = title
        _model = State(initialValue: RoutesViewModel(roomID: roomID, session: session))
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("참가자", selection: $model.selectedMemberID) {
                    Text("내 경로").tag(UUID?.none)
                    ForEach(model.members.filter { $0.id != model.session.current?.room.myMemberID && $0.isSharing }) { member in
                        Text(member.name).tag(Optional(member.id))
                    }
                }.pickerStyle(.menu).padding(8)
                Map(position: $model.camera) {
                    ForEach(model.segments) { segment in
                        if segment.points.count > 1 { MapPolyline(coordinates: segment.coordinates).stroke(AppStyle.accent, lineWidth: 4) }
                        if let last = segment.points.last {
                            Marker("기록 위치", coordinate: .init(latitude: last.latitude, longitude: last.longitude))
                        }
                    }
                }
                .overlay {
                    if model.loading { ProgressView().padding().background(.regularMaterial, in: Capsule()) }
                    else if model.points.isEmpty { Text(model.error ?? "저장된 경로 없음").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).padding() }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Text("위치 기록 \(model.points.count)개").font(.caption).foregroundStyle(.secondary)
                    if model.selectedMemberID == nil {
                        Button("내 경로 삭제", role: .destructive) { confirmingDeletion = true }.disabled(model.loading)
                    }
                }.padding().frame(maxWidth: .infinity, alignment: .leading).background(AppStyle.background)
            }
            .navigationTitle("이동 경로").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("새로고침") { Task { model.clear(); await model.load() } }.disabled(model.loading)
                }
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
            .task(id: "\(model.selectedMemberID?.uuidString ?? "me")-\(model.selectedEpoch)-\(model.session.dataRevision)-\(scenePhase)") {
                guard scenePhase == .active else { return }
                model.clear()
                await model.load()
            }
            .onChange(of: model.session.dataRevision) { _, _ in model.clear() }
            .onChange(of: model.members) { _, _ in
                if let id = model.selectedMemberID, !model.members.contains(where: { $0.id == id && $0.isSharing }) {
                    model.clear(); model.selectedMemberID = nil
                }
            }
            .confirmationDialog("이 모임의 내 경로를 삭제할까요?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
                Button("내 경로 삭제", role: .destructive) { Task { await model.deleteMyRoute() } }
            } message: { Text("삭제한 경로는 복구할 수 없습니다. 위치 공유 중이면 이후 경로는 다시 기록됩니다.") }
        }.tint(AppStyle.accent)
    }
}
