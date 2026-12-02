import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("GomManna.appearance") private var appearance = "system"
    @State private var showingProfile = false
    @State private var managingRoom = false
    @State private var model: SettingsViewModel
    init(session: AppSession) { _model = State(initialValue: SettingsViewModel(session: session)) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showingProfile = true } label: { Label("내 프로필", systemImage: "person.crop.circle") }
                    Picker(selection: $appearance) {
                        Text("기기 설정").tag("system")
                        Text("라이트").tag("light")
                        Text("다크").tag("dark")
                    } label: { Label("화면 모드", systemImage: "circle.lefthalf.filled") }
                } header: { Text("일반") }
                Section {
                    LabeledContent("위치", value: model.locationPermission)
                    LabeledContent("카메라", value: model.cameraPermission)
                    Button { openSystemSettings() } label: { Label("권한 설정", systemImage: "gearshape") }
                    AppDisclosure(title: "권한 안내", text: "위치 공유를 켜면 백그라운드에서도 위치를 전송합니다. 공유 중단은 내 데이터 관리에서 가능합니다. 카메라는 초대 QR 스캔에, 사진 권한은 여행 사진 선택과 저장에 사용합니다.")
                } header: { Text("앱 권한") }
                Section {
                    NavigationLink { DataManagementView(model: model) } label: { Label("내 데이터 관리", systemImage: "hand.raised") }
                    if model.room != nil {
                        Button { managingRoom = true } label: { Label("모임 관리", systemImage: "person.2") }
                    }
                    NavigationLink { BlockedContentView(session: model.session) } label: {
                        Label("차단한 사용자", systemImage: "person.crop.circle.badge.xmark")
                    }
                } header: { Text("개인정보") }
                Section {
                    if let url = LegalConfiguration.privacyPolicyURL {
                        Link(destination: url) { Label("개인정보처리방침", systemImage: "arrow.up.right.square") }
                    } else {
                        NavigationLink { LegalDocumentView(document: .privacy) } label: { Text("개인정보처리방침") }
                    }
                    if let url = LegalConfiguration.termsURL {
                        Link(destination: url) { Label("이용약관", systemImage: "arrow.up.right.square") }
                    } else {
                        NavigationLink { LegalDocumentView(document: .terms) } label: { Text("이용약관") }
                    }
                    NavigationLink { LegalDocumentView(document: .location) } label: { Text("위치 공유 안내") }
                    NavigationLink { LegalDocumentView(document: .licenses) } label: { Text("오픈소스 라이선스") }
                } header: { Text("약관 및 정책") }
                Section {
                    if let url = model.supportURL {
                        Button { openURL(url) { accepted in if !accepted { model.error = "메일 앱을 열 수 없습니다. 아래 이메일로 문의해 주세요." } } }
                            label: { Label("문의하기", systemImage: "envelope") }
                        Text(LegalConfiguration.supportEmail ?? "").font(.subheadline).textSelection(.enabled)
                    } else {
                        LabeledContent("문의 이메일", value: "등록 준비 중")
                    }
                    NavigationLink { AboutAppView(version: model.version) } label: { Label("앱 정보", systemImage: "info.circle") }
                } header: { Text("도움말") }
            }
            .appScreenBackground()
            .navigationTitle("설정").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
            .sheet(isPresented: $showingProfile) { ProfileView(session: model.session) }
            .sheet(isPresented: $managingRoom) {
                if let room = model.room {
                    RoomSettingsView(room: room, onRemove: { managingRoom = false }, session: model.session)
                }
            }
            .task { model.readPermissions() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { model.readPermissions() } }
            .alert("안내", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("확인") { model.error = nil }
            } message: { Text(model.error ?? "") }
        }.tint(AppStyle.ink)
    }
    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

private struct AboutAppView: View {
    let version: String
    var body: some View {
        List {
            Section {
                VStack(spacing: 18) {
                    BrandMark(size: 90)
                    Text("곰만나").font(.title.bold())
                    Text("우리 곧, 만나요").foregroundStyle(.secondary)
                    Text(version).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            Section {
                if let name = LegalConfiguration.operatorName { LabeledContent("운영자", value: name) }
            }
        }.navigationTitle("앱 정보").navigationBarTitleDisplayMode(.inline)
    }
}

#Preview { SettingsView(session: .preview()) }
