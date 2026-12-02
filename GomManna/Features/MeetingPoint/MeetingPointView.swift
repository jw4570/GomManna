import SwiftUI

struct MeetingPointView: View {
    let roomModel: RoomViewModel
    private var model: MeetingPointViewModel { roomModel.meetingPoint }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("중간 지점 계산", isOn: Binding(
                        get: { model.isEnabled },
                        set: { roomModel.setMeetingPointEnabled($0) }
                    ))
                    AppDisclosure(title: "계산 안내", text: "마지막 공유 위치를 기준으로 자동 갱신합니다. 직선거리 기준으로, 도로나 대중교통 이동 시간은 반영하지 않습니다. 지도에서 마커로 고정할 수 있습니다.")
                }
                Section {
                    ForEach(roomModel.members) { member in
                        let available = MeetingPointViewModel.coordinate(for: member) != nil
                        Button { model.toggle(member) } label: {
                            HStack(spacing: 12) {
                                MemberAvatar(character: .bear, size: 36, color: TravelColor.forUser(member.userID))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(member.name).foregroundStyle(.primary)
                                    if !available {
                                        Text(member.isSharing ? "위치 확인 중" : "위치 공유 꺼짐")
                                            .font(.caption).foregroundStyle(.secondary)
                                    } else if member.locationStatus == .stale || member.locationStatus == .delayed {
                                        Text("이전 위치 기준").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: model.selectedIDs.contains(member.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(available ? AppStyle.accent : .secondary)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!available)
                        .accessibilityAddTraits(model.selectedIDs.contains(member.id) ? .isSelected : [])
                    }
                } header: {
                    Text("참여자 \(model.selectedIDs.count)명 선택")
                }
                Section("계산 방식") {
                    ForEach(MeetingPointViewModel.Method.allCases) { method in
                        Button { model.method = method; model.error = nil } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(method.title).foregroundStyle(.primary)
                                    Text(method.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.method == method { Image(systemName: "checkmark").foregroundStyle(AppStyle.accent) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if let error = model.error { Section { AppFeedback(error: error) } }
            }
            .appScreenBackground()
            .tint(AppStyle.ink)
            .navigationTitle("중간 지점 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("완료") { dismiss() } }
            }
            .onChange(of: roomModel.members) { _, members in model.refresh(members: members) }
            .onChange(of: model.selectedIDs) { _, _ in model.refresh(members: roomModel.members) }
            .onChange(of: model.method) { _, _ in model.refresh(members: roomModel.members) }
        }
    }
}
