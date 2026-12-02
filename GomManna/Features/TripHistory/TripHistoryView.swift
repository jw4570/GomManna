import SwiftUI

struct TripHistoryView: View {
    let session: AppSession
    @State private var model: TripHistoryViewModel
    @Environment(\.dismiss) private var dismiss
    init(session: AppSession) {
        self.session = session
        _model = State(initialValue: TripHistoryViewModel(session: session))
    }
    var body: some View {
        NavigationStack {
            List {
                ForEach(model.trips) { trip in
                    NavigationLink { TripDetailView(trip: trip, session: session) } label: { TripHistoryRow(trip: trip) }
                }
                if let error = model.error {
                    Text(error).foregroundStyle(.secondary)
                    Button("다시 시도") { Task { await model.load() } }
                } else if model.trips.isEmpty && !model.loading { Text("최근 여행 없음").foregroundStyle(.secondary) }
                if model.hasMore && !model.trips.isEmpty {
                    Button("더 보기") { Task { await model.load(reset: false) } }.disabled(model.loading)
                }
                if model.loading { ProgressView() }
            }
            .appScreenBackground()
            .navigationTitle("최근 여행").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .task { await model.load() }.refreshable { await model.load() }
        }.tint(AppStyle.ink)
    }
}
struct TripHistoryRow: View {
    let trip: TripSummary
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "map.fill").font(.title2).foregroundStyle(AppStyle.accent)
                .frame(width: 48, height: 48).background(AppStyle.accentSoft, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 5) {
                Text(trip.title).font(.headline).lineLimit(1)
                Text(trip.endedAt, format: .dateTime.month().day()).font(.caption).foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    if trip.hasExpired { Text("보관 기한 만료").font(.caption).foregroundStyle(.secondary) }
                    else { Text("\(trip.expiresAt.formatted(.dateTime.month().day().hour().minute())) 삭제 예정").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.padding(.vertical, 6)
    }
}
