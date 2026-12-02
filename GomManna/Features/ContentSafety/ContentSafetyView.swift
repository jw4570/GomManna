import SwiftUI

struct ContentSafetyMenu: View {
    let roomID: UUID
    let member: RoomMember
    let session: AppSession
    @Environment(\.openURL) private var openURL
    @State private var confirmingBlock = false
    @State private var reportReason: String?
    @State private var mailFailed = false
    var body: some View {
        Menu {
            Menu("메모와 사진 신고", systemImage: "flag") {
                ForEach(["욕설과 괴롭힘", "성적 또는 폭력적 콘텐츠", "개인정보 침해", "스팸 및 기타"], id: \.self) { reason in
                    Button(reason) { reportReason = reason }
                }
            }
            Button("사용자 콘텐츠 차단", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                confirmingBlock = true
            }
        } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44) }
        .accessibilityLabel("\(member.name) 메모와 사진 신고 및 차단")
        .alert("이 사용자의 콘텐츠를 차단할까요?", isPresented: $confirmingBlock) {
            Button("차단", role: .destructive) { session.contentSafety.block(member) }
            Button("취소", role: .cancel) { }
        } message: {
            Text("이 기기에서 상대의 메모와 사진을 숨깁니다. 상대가 내 정보를 보는 것은 막지 않습니다.")
        }
        .alert("신고 메일 작성", isPresented: Binding(get: { reportReason != nil }, set: { if !$0 { reportReason = nil } })) {
            Button("메일 작성") {
                guard let reason = reportReason,
                      let url = session.contentSafety.reportURL(roomID: roomID, member: member, reason: reason) else { mailFailed = true; return }
                openURL(url) { accepted in if !accepted { mailFailed = true } }
                reportReason = nil
            }
            Button("취소", role: .cancel) { reportReason = nil }
        } message: {
            Text("모임과 사용자 ID, 신고 사유를 담은 메일을 엽니다. 메일을 보내야 신고가 접수됩니다. 사진과 위치는 첨부하지 않습니다.")
        }
        .alert("메일 앱을 열 수 없습니다", isPresented: $mailFailed) {
            Button("확인", role: .cancel) { }
        } message: { Text("신고가 전송되지 않았습니다. gommanna.support@gmail.com으로 문의해 주세요.") }
    }
}

struct BlockedContentView: View {
    let session: AppSession
    var body: some View {
        List {
            Section {
                if session.contentSafety.blocked.isEmpty { Text("차단한 사용자 없음").foregroundStyle(.secondary) }
                ForEach(session.contentSafety.blocked.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(session.contentSafety.blocked[id] ?? "사용자")
                        Spacer()
                        Button("차단 해제") { session.contentSafety.unblock(id) }
                    }
                }
                AppDisclosure(title: "차단 범위", text: "이 기기에서 상대의 메모와 사진만 숨깁니다. 위치와 모임 참여 상태는 유지되며 다른 기기에 동기화되지 않습니다. 상대가 내 정보를 보는 것은 막지 않습니다.")
            }
        }.navigationTitle("차단한 사용자").navigationBarTitleDisplayMode(.inline)
    }
}
