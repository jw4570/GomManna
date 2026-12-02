import SwiftUI
import Photos
import AVKit

struct TripMediaView: View {
    let trip: TripDetailViewModel
    @State private var model = TripMediaViewModel()
    @State private var confirmOriginal = false
    @Environment(\.dismiss) private var dismiss
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Button("모두 저장") { Task { await model.downloadAll(model: trip) } }
                        .disabled(model.busy || (trip.snapshot?.notes.filter { $0.note.photoAvailable }.isEmpty ?? true))
                    if let snapshot = trip.snapshot {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(snapshot.notes.filter { $0.note.photoAvailable }) { record in
                                NavigationLink {
                                    if record.isVideo { TripSharedVideoView(record: record, trip: trip) }
                                    else { TripPhotoView(note: record, model: trip) }
                                } label: {
                                    VStack(spacing: 5) {
                                        if let bytes = snapshot.photos[record.id], let image = UIImage(data: bytes) {
                                            Image(uiImage: image).resizable().scaledToFill().frame(height: 96).clipped()
                                        } else { Image(systemName: record.isVideo ? "play.rectangle.fill" : "photo").font(.largeTitle).frame(height: 96) }
                                        Text(snapshot.detail.members.first(where: { $0.id == record.memberID })?.nickname ?? "멤버").font(.caption).lineLimit(1)
                                    }.frame(maxWidth: .infinity).background(AppStyle.field, in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Divider()
                    Text("사진과 동영상 추가").font(.headline)
                    Text("여행 기간에 촬영한 항목만 선택할 수 있습니다.").font(.footnote).foregroundStyle(.secondary)
                    Button("사진 선택") { Task { await model.load(trip: trip.trip) } }.disabled(model.busy)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(model.assets, id: \.localIdentifier) { asset in
                            Button {
                                if model.selected.contains(asset.localIdentifier) { model.selected.remove(asset.localIdentifier) }
                                else if model.selected.count < 20 { model.selected.insert(asset.localIdentifier) }
                            } label: {
                                TripAssetThumbnail(asset: asset)
                                    .overlay(alignment: .topTrailing) { if model.selected.contains(asset.localIdentifier) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.black, AppStyle.accent).padding(6) } }
                            }.buttonStyle(.plain).disabled(model.busy)
                        }
                    }
                    if !model.assets.isEmpty {
                        PrimaryButton(title: "\(model.selected.count)개 공유", disabled: model.busy || model.selected.isEmpty) { confirmOriginal = true }
                    }
                    AppDisclosure(title: "공유 안내", text: "선택한 원본만 공유합니다. 사진 50MB, 동영상 200MB까지 한 번에 20개를 올릴 수 있습니다. Live Photo는 원본 사진만 공유합니다. 여행 기록 공유를 끄면 다른 일행에게 숨겨지지만, 이미 저장한 파일은 회수할 수 없습니다.")
                    if model.busy { ProgressView(model.progress.isEmpty ? "불러오는 중…" : model.progress) }
                    AppFeedback(message: model.message, error: model.error)
                }.padding(24)
            }.background(AppStyle.background)
                .navigationTitle("여행 앨범").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() }.disabled(model.busy) } }
                .interactiveDismissDisabled(model.busy)
        }.tint(AppStyle.ink)
            .confirmationDialog("원본을 공유할까요?", isPresented: $confirmOriginal, titleVisibility: .visible) {
                Button("원본 그대로 공유") { Task { await model.upload(model: trip) } }
                Button("취소", role: .cancel) { }
            } message: { Text("촬영 위치와 기기 정보도 함께 전달됩니다. 일행이 저장한 파일은 공유를 철회해도 남습니다.") }
    }
}
private struct TripAssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group { if let image { Image(uiImage: image).resizable().scaledToFill() } else { Color.secondary.opacity(0.15) } }
                .frame(height: 110).clipped()
            if asset.mediaType == .video { Image(systemName: "video.fill").padding(5).background(.regularMaterial, in: Capsule()).padding(5) }
        }.clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: asset.localIdentifier) {
            request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 220, height: 220), contentMode: .aspectFill, options: nil) { value, _ in
                Task { @MainActor in image = value }
            }
        }.onDisappear { if let request { PHImageManager.default().cancelImageRequest(request) } }
    }
}
struct TripSharedVideoView: View {
    let record: TripNote
    let trip: TripDetailViewModel
    @State private var player: AVPlayer?
    @State private var url: URL?
    @State private var error: String?
    @Environment(\.scenePhase) private var phase
    var body: some View {
        Group {
            if let player { VideoPlayer(player: player) }
            else if let error { Text(error).padding() }
            else { ProgressView() }
        }.navigationTitle("여행 동영상")
        .task(id: phase) {
            cleanup()
            guard phase == .active, let repo = trip.session.repositories.trips else { return }
            do {
                let token = try await trip.session.repositories.auth.accessToken()
                let bytes = try await repo.service.photo(id: trip.trip.id, recordID: record.id, token: token)
                let records = try await repo.notes(id: trip.trip.id, token: token)
                guard !trip.trip.hasExpired, records.contains(where: { $0.id == record.id && $0.note.photoUploadedAtMs == record.note.photoUploadedAtMs }) else { throw URLError(.resourceUnavailable) }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + record.fileSuffix)
                try bytes.write(to: file, options: .atomic); url = file; player = AVPlayer(url: file)
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(15))
                    let fresh = try await repo.notes(id: trip.trip.id, token: token)
                    guard !trip.trip.hasExpired, fresh.contains(where: { $0.id == record.id && $0.note.photoUploadedAtMs == record.note.photoUploadedAtMs }) else { throw URLError(.resourceUnavailable) }
                }
            } catch { cleanup(); if !error.isRequestCancellation { self.error = trip.session.describe(error) } }
        }.task {
            while !Task.isCancelled {
                if trip.trip.hasExpired { cleanup(); error = "보관 기한이 지났습니다."; return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }.onChange(of: trip.session.contentSafety.blocked) { _, _ in cleanup(); error = "공유 상태가 변경되었습니다. 화면을 다시 열어 주세요." }
        .onDisappear { cleanup() }
    }
    private func cleanup() { player?.pause(); player = nil; if let url { try? FileManager.default.removeItem(at: url) }; url = nil }
}
