import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct TripExportView: View {
    let model: TripDetailViewModel
    @State private var export = TripExportViewModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("영상 길이", selection: $export.duration) {
                        Text("15초").tag(15)
                        Text("30초").tag(30)
                    }.disabled(export.exporting)
                    AppDisclosure(title: "영상 안내", text: "경로, 메모와 첨부 사진을 시간순으로 담습니다. 세로형 MP4로 저장됩니다. 저장하거나 공유한 영상은 기록을 삭제해도 남습니다.")
                }
                Section {
                    if export.exporting {
                        ProgressView(value: export.progress)
                        Text("\(Int(export.progress * 100))%  앱을 열어 둔 채 기다려 주세요.").font(.caption)
                        Button("취소", role: .destructive) { export.cancel() }
                    } else if export.output != nil {
                        Label("생성 완료", systemImage: "checkmark.circle")
                        Button("저장 및 공유") { Task { await export.share(model: model) } }
                        Button("다시 만들기") { export.start(model: model) }
                    } else {
                        Button("영상 만들기") { export.start(model: model) }
                    }
                    AppFeedback(error: export.error)
                }
            }
            .appScreenBackground()
            .navigationTitle("영상 공유").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { export.close(); dismiss() } } }
            .sheet(isPresented: $export.showingShare) {
                if let url = export.output { TripActivityView(url: url) { export.showingShare = false } }
            }
            .onChange(of: phase) { _, phase in if phase != .active && export.exporting { export.cancel() } }
            .onChange(of: model.session.contentSafety.blocked) { _, _ in export.close() }
            .onChange(of: model.session.dataRevision) { _, _ in export.close() }
            .onDisappear { export.close() }
        }.tint(AppStyle.ink)
    }
}
private struct TripActivityView: UIViewControllerRepresentable {
    let url: URL
    let completion: () -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [TripVideoShareItem(url: url)], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in completion() }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}

/// Advertise a local MP4 as video so the system offers video-specific actions.
private final class TripVideoShareItem: NSObject, UIActivityItemSource {
    let url: URL
    init(url: URL) { self.url = url; super.init() }
    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { url }
    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { url }
    func activityViewController(_ activityViewController: UIActivityViewController, dataTypeIdentifierForActivityType activityType: UIActivity.ActivityType?) -> String {
        UTType.mpeg4Movie.identifier
    }
}
