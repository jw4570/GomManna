import Foundation
import Observation

@MainActor @Observable final class TripExportViewModel {
    var duration = 15
    var progress = 0.0
    var exporting = false
    var error: String?
    var output: URL?
    var showingShare = false
    private var outputSignature: String?
    private var outputBlocked: [String: String] = [:]
    private var outputRevision = 0
    private var task: Task<Void, Never>?
    func start(model: TripDetailViewModel) {
        guard !exporting else { return }
        clearFile(); error = nil; progress = 0; exporting = true
        task = Task {
            defer { exporting = false; task = nil }
            do {
                let snapshot = try await model.readSnapshot()
                let blocked = model.session.contentSafety.blocked
                let revision = model.session.dataRevision
                let file = try await TripVideoService().render(snapshot, duration: duration) { self.progress = $0 }
                do {
                    let latest = try await model.readSnapshot()
                    guard latest.signature == snapshot.signature,
                          blocked == model.session.contentSafety.blocked,
                          revision == model.session.dataRevision else { throw URLError(.resourceUnavailable) }
                    try Task.checkCancellation()
                    output = file
                    outputSignature = snapshot.signature
                    outputBlocked = blocked
                    outputRevision = revision
                } catch { try? FileManager.default.removeItem(at: file); throw error }
            } catch {
                clearFile()
                if !error.isRequestCancellation { self.error = "영상 생성에 실패했습니다. 기록을 새로고침한 뒤 다시 시도해 주세요." }
            }
        }
    }
    func share(model: TripDetailViewModel) async {
        guard output != nil else { return }
        do {
            // Exported files are temporary; validate again when opening the share sheet.
            let fresh = try await model.readSnapshot()
            guard !fresh.detail.trip.hasExpired, fresh.signature == outputSignature,
                  model.session.contentSafety.blocked == outputBlocked,
                  model.session.dataRevision == outputRevision else { throw URLError(.resourceUnavailable) }
            showingShare = true
        } catch { clearFile(); self.error = "공유 권한을 확인할 수 없습니다. 기록을 새로고침해 주세요." }
    }
    func cancel() { task?.cancel() }
    func clearFile() { if let output { try? FileManager.default.removeItem(at: output) }; output = nil; outputSignature = nil }
    func close() { cancel(); clearFile() }
}
