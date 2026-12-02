import SwiftUI

struct EndedTripView: View {
    let room: Room
    let session: AppSession
    @State private var model = EndedTripViewModel()
    var body: some View {
        Group {
            if let trip = model.trip {
                TripDetailView(trip: trip, session: session)
            } else if let error = model.error {
                VStack(spacing: 16) {
                    AppFeedback(error: error)
                    Button("다시 시도") { Task { await model.load(roomID: room.id, session: session) } }
                }.padding()
            } else { ProgressView() }
        }
        .task { await model.load(roomID: room.id, session: session) }
        .navigationTitle("여행 종료")
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button("홈") { session.endedRoom = nil } }
        }
        .navigationBarBackButtonHidden()
    }
}

struct TripReplayNote: View {
    let note: TripNote
    let snapshot: TripSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(snapshot.detail.members.first(where: { $0.id == note.memberID })?.nickname ?? "멤버").font(.caption.bold())
            Text(note.note.text).font(.subheadline)
            if note.isVideo { Label("동영상", systemImage: "video").font(.caption) }
            if let bytes = snapshot.photos[note.id], let photo = UIImage(data: bytes) {
                Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }.appCard(padding: 16)
    }
}
