import SwiftUI
import MapKit

struct TripDetailView: View {
    @State private var model: TripDetailViewModel
    @State private var showingExport = false
    @State private var showingMedia = false
    @State private var showingSharing = false
    @State private var deleting: TripNote?
    @Environment(\.scenePhase) private var phase
    init(trip: TripSummary, session: AppSession) { _model = State(initialValue: TripDetailViewModel(trip: trip, session: session)) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                TripHistoryRow(trip: model.trip)
                if model.loading { ProgressView("여행 기록을 불러오는 중…").frame(maxWidth: .infinity) }
                if let error = model.error {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    if !model.expired { Button("다시 시도") { Task { await model.load() } } }
                }
                if let snapshot = model.snapshot {
                    timelineMap(snapshot)
                    playback
                    if let note = snapshot.notes.last(where: { $0.note.writtenAtMs <= model.time }) {
                        TripReplayNote(note: note, snapshot: snapshot)
                    }
                    PrimaryButton(title: "영상 만들기", disabled: snapshot.points.isEmpty) { model.playing = false; showingExport = true }
                    Button { showingMedia = true } label: { Label("여행 앨범", systemImage: "photo.on.rectangle") }
                    memberList(snapshot)
                    notesList(snapshot)
                    if !snapshot.detail.marks.isEmpty {
                        Text("함께 찍은 장소").font(.headline)
                        ForEach(snapshot.detail.marks, id: \.markID) { mark in Label(mark.name, systemImage: "mappin") }
                    }
                }
            }.padding(22)
        }
        .background(AppStyle.background)
        .navigationTitle("여행 기록").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) {
            Button { Task { await model.load() } } label: { Image(systemName: "arrow.clockwise") }.disabled(model.loading)
        } }
        .sheet(isPresented: $showingSharing) {
            NavigationStack {
                Form { TripSharingView(roomID: model.trip.id, session: model.session) }
                    .navigationTitle("기록 공유 설정")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { showingSharing = false } } }
            }
        }
        .sheet(isPresented: $showingMedia) { TripMediaView(trip: model) }
        .sheet(isPresented: $showingExport) { TripExportView(model: model) }
        .confirmationDialog("이 기록을 삭제할까요?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("기록 삭제", role: .destructive) { if let note = deleting { Task { await model.delete(note) } }; deleting = nil }
        } message: { Text("삭제한 기록은 복구할 수 없습니다.") }
        .task(id: phase) {
            guard phase == .active else { model.clear(); return }
            await model.load()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard !showingExport else { continue }
                await model.load()
            }
        }
        .task(id: model.playing) {
            guard model.playing else { return }
            if model.progress >= 1 { model.progress = 0 }
            while model.playing && !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                model.progress = min(1, model.progress + 0.05 / 20)
                if model.progress >= 1 { model.playing = false }
            }
        }
        .task {
            while !Task.isCancelled {
                if model.trip.hasExpired { model.clear(); model.expired = true; model.error = "보관 기한이 지났습니다."; return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .onChange(of: model.session.contentSafety.blocked) { _, _ in model.clear(); Task { await model.load() } }
        .onChange(of: model.session.dataRevision) { _, _ in model.clear(); Task { await model.load() } }
        .onDisappear { model.playing = false }
    }
    private func color(_ id: UUID) -> Color {
        let index = model.snapshot?.detail.members.firstIndex(where: { $0.id == id }) ?? 0
        return [AppStyle.accent, .teal, .orange, .purple, .blue, .pink, .green, .indigo][index % 8]
    }
    private func timelineMap(_ snapshot: TripSnapshot) -> some View {
        Map(position: $model.camera) {
            ForEach(model.segments) { segment in
                let visible = segment.visiblePoints(at: model.time)
                if visible.count > 1 {
                    MapPolyline(coordinates: visible.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                        .stroke(color(segment.memberID), lineWidth: 4)
                }
                if TripTimeline.isLatest(segment, among: model.segments, at: model.time),
                   let point = TripTimeline.position(in: segment, at: model.time),
                   let member = snapshot.detail.members.first(where: { $0.id == segment.memberID }) {
                    Annotation(member.nickname, coordinate: .init(latitude: point.latitude, longitude: point.longitude)) {
                        MemberAvatar(character: .bear, size: 34, color: TravelColor.forUser(member.userID))
                            .overlay(Circle().stroke(color(member.id), lineWidth: 2))
                    }
                }
            }
            ForEach(snapshot.notes) { record in
                if record.note.writtenAtMs <= model.time, let origin = record.note.origin {
                    Annotation("메모", coordinate: .init(latitude: origin.latitude, longitude: origin.longitude)) {
                        TripReplayNote(note: record, snapshot: snapshot).frame(width: 180)
                    }
                }
            }
            ForEach(snapshot.detail.marks, id: \.markID) { mark in
                if mark.createdAtMs <= model.time { Marker(mark.name, coordinate: .init(latitude: mark.latitude, longitude: mark.longitude)).tint(AppStyle.accent) }
            }
        }.frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { if snapshot.points.isEmpty { Text("공유된 경로 없음").padding().background(.regularMaterial, in: Capsule()) } }
    }
    private var playback: some View {
        VStack(spacing: 12) {
            HStack {
                Button { model.playing.toggle() } label: { Image(systemName: model.playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel(model.playing ? "재생 일시정지" : "이동 경로 재생")
                Slider(value: $model.progress, in: 0...1, onEditingChanged: { if $0 { model.playing = false } }).accessibilityLabel("여행 시간")
            }.disabled(model.snapshot?.points.isEmpty ?? true)
            Text(Date(timeIntervalSince1970: Double(model.time) / 1000), format: .dateTime.month().day().hour().minute())
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    private func memberList(_ snapshot: TripSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("함께한 사람들").font(.headline)
            ForEach(snapshot.detail.members) { member in
                HStack {
                    MemberAvatar(character: .bear, size: 36, color: TravelColor.forUser(member.userID))
                    Text(member.nickname)
                    Spacer()
                    Text(member.userID == snapshot.userID ? "나" : (member.historyShared ? "기록 공유" : "기록 비공개"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("기록 공유 설정") { showingSharing = true }
        }
    }
    private func notesList(_ snapshot: TripSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("메모와 사진").font(.headline)
            if model.visibleNotes.isEmpty { Text("메모와 사진 없음").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(model.visibleNotes) { record in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(snapshot.detail.members.first(where: { $0.id == record.memberID })?.nickname ?? "멤버").font(.subheadline.bold())
                        Spacer()
                        Text(Date(timeIntervalSince1970: Double(record.note.writtenAtMs) / 1000), style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(record.note.text)
                    if record.note.photoAvailable {
                        NavigationLink { if record.isVideo { TripSharedVideoView(record: record, trip: model) } else { TripPhotoView(note: record, model: model) } } label: { Label(record.isVideo ? "동영상 보기" : "사진 보기", systemImage: record.isVideo ? "video" : "photo") }
                    }
                    if snapshot.detail.members.contains(where: { $0.id == record.memberID && $0.userID == snapshot.userID }) {
                        Button("기록 삭제", role: .destructive) { deleting = record }.font(.caption)
                    }
                }.appCard()
            }
        }
    }
}
