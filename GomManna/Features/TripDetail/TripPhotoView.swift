import SwiftUI

struct TripPhotoView: View {
    let note: TripNote
    let model: TripDetailViewModel
    @State private var image: UIImage?
    @State private var error: String?
    @Environment(\.scenePhase) private var phase
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit().padding() }
            else if let error { ContentUnavailableView("사진을 볼 수 없습니다", systemImage: "photo", description: Text(error)) }
            else { ProgressView() }
        }
        .navigationTitle("여행 사진").navigationBarTitleDisplayMode(.inline)
        .task(id: "\(phase)-\(model.snapshot?.signature ?? "")") {
            image = nil
            guard phase == .active, !model.trip.hasExpired,
                  model.visibleNotes.contains(where: { $0.id == note.id }),
                  let repo = model.session.repositories.trips else { return }
            do {
                if let data = model.snapshot?.photos[note.id], let photo = UIImage(data: data) { image = photo; return }
                let token = try await model.session.repositories.auth.accessToken()
                let data = try await repo.service.photo(id: model.trip.id, recordID: note.id, token: token)
                let decoded = try await MemberPhotoDecoder.shared.decode(data, maximumPixelSize: 2048)
                try Task.checkCancellation()
                guard !model.trip.hasExpired, model.visibleNotes.contains(where: { $0.id == note.id }) else { return }
                image = UIImage(cgImage: decoded)
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(15))
                    let fresh = try await model.readSnapshot()
                    guard fresh.notes.contains(where: { $0.id == note.id && $0.note.photoUploadedAtMs == note.note.photoUploadedAtMs }) else {
                        throw URLError(.resourceUnavailable)
                    }
                }
            } catch { image = nil; if !error.isRequestCancellation { self.error = model.session.describe(error) } }
        }
        .task {
            while !Task.isCancelled {
                if model.trip.hasExpired { image = nil; error = "보관 기한이 지났습니다."; return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .onChange(of: model.session.contentSafety.blocked) { _, _ in image = nil }
        .onDisappear { image = nil }
    }
}
