import SwiftUI

struct TripSharingView: View {
    let roomID: UUID
    let session: AppSession
    @State private var model = TripSharingViewModel()
    var body: some View {
        Section {
            Toggle("여행 기록 공유", isOn: Binding(get: { model.enabled }, set: { value in
                if value { model.confirming = true } else { Task { await model.set(false, id: roomID, session: session) } }
            })).disabled(!model.loaded || model.loading)
            if model.loading { ProgressView() }
            if let error = model.error {
                Text(error).font(.caption).foregroundStyle(.red)
                Button("다시 시도") { Task { await model.load(id: roomID, session: session) } }
            }
            Text("모임 종료 후에도 일행에게 기록이 공개됩니다.").font(.footnote).foregroundStyle(.secondary)
            AppDisclosure(title: "공유 범위", text: "모임 종료 시 남아 있던 참가자는 보관 기한까지 내 경로, 메모, 사진과 마커를 보고 영상에 담을 수 있습니다. 위치 공유와 별개로 적용되며 언제든 끌 수 있습니다. 이미 저장한 파일은 회수할 수 없습니다.")
        } header: { Text("기록 공유") }
        .task { await model.load(id: roomID, session: session) }
        .confirmationDialog("여행 기록을 공유할까요?", isPresented: $model.confirming, titleVisibility: .visible) {
            Button("동의하고 공유") { Task { await model.set(true, id: roomID, session: session) } }
            Button("취소", role: .cancel) { }
        } message: { Text("보관 기한까지 일행이 내 기록을 보고 영상에 담을 수 있습니다. 위치 공유를 꺼도 이 설정은 유지됩니다.") }
    }
}
