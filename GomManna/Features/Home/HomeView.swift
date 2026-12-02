import SwiftUI

struct HomeView: View {
    @State private var model: HomeViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var enteringRoom: Room?
    @State private var menuOpen = false
    @State private var profile = ProfileViewModel.shared

    init(session: AppSession? = nil) {
        _model = State(initialValue: HomeViewModel(session: session ?? .shared))
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            ScrollView {
                VStack(spacing: 0) {
                    HomeTravelHero().frame(height: 310)
                        .clipped()
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text("지금 함께하는 여행").font(.headline)
                            Spacer()
                            Text(model.activeRooms.isEmpty ? "여행을 시작해요" : "\(model.activeRooms.count)개의 방").font(.caption).foregroundStyle(.secondary)
                        }
                        if !model.activeRooms.isEmpty {
                            ForEach(model.activeRooms) { record in
                                Button {
                                    Task { if let room = await model.selectRoom(record.id) { enteringRoom = room } }
                                } label: {
                                    HomeRoomCard(title: record.title, subtitle: roomSubtitle(record), color: RoomAppearanceStore.color(for: record.id))
                                }.buttonStyle(.plain).disabled(model.openingRoom)
                            }
                            if model.openingRoom { ProgressView("방을 확인하는 중…").frame(maxWidth: .infinity) }
                            if model.currentRoom != nil {
                                Button { model.showingInvite = true } label: { Label("일행 초대하기", systemImage: "qrcode").font(.subheadline.bold()) }
                            }
                        } else {
                            Button { model.showingCreate = true } label: {
                                HomeRoomCard(title: "다음은 어디로?", subtitle: "새 방을 만들고 일행을 초대해요")
                            }.buttonStyle(.plain)
                            Button("초대받은 방 참여하기") { model.showingJoin = true }.font(.subheadline.bold())
                        }
                        if model.session.recoveryNeeded { IdentityRecoveryButton(session: model.session) }
                    }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 110)
                }
            }
            .background(LinearGradient(colors: [AppStyle.apricot, AppStyle.background, AppStyle.background], startPoint: .top, endPoint: .bottom))
            .safeAreaInset(edge: .top, spacing: 0) { header.padding(.horizontal, 24).padding(.vertical, 10).background(AppStyle.apricot) }
            .overlay(alignment: .bottom) { pawMenu }
            .task(id: scenePhase) {
                if scenePhase == .active { await model.refresh(); model.acceptInvite() }
            }
            .refreshable { await model.refresh() }
            .onChange(of: model.session.inviteCode) { _, _ in model.acceptInvite() }
            .onChange(of: model.currentRoom?.id) { _, id in if id == nil && model.session.endedRoom == nil { model.path.removeAll() }; Task { await model.tripHistory.load() } }
            .onChange(of: model.session.endedRoom) { _, value in if value == nil && model.currentRoom == nil { model.path.removeAll() } }
            .alert("안내", isPresented: Binding(get: { model.session.errorMessage != nil }, set: { if !$0 { model.session.errorMessage = nil } })) {
                Button("확인") { model.session.errorMessage = nil }
            } message: { Text(model.session.errorMessage ?? "") }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                if let room = model.currentRoom, room.id == id {
                    RoomView(room: room, session: model.session) { model.remove(room) }
                } else if let room = model.session.endedRoom, room.id == id {
                    EndedTripView(room: room, session: model.session)
                }
            }
            .sheet(item: $model.selectedTrip, onDismiss: { Task { await model.tripHistory.load() } }) { trip in
                NavigationStack {
                    TripDetailView(trip: trip, session: model.session)
                        .toolbar { ToolbarItem(placement: .topBarLeading) { Button("닫기") { model.selectedTrip = nil } } }
                }.tint(AppStyle.ink)
            }
            .fullScreenCover(item: $enteringRoom) { room in
                RoomEntryView(room: room, session: model.session) {
                    enteringRoom = nil
                    model.openCurrentRoom()
                }
            }
            .sheet(isPresented: $model.showingTrips) { TripHistoryView(session: model.session) }
            .sheet(isPresented: $model.showingSettings) { SettingsView(session: model.session) }
            .sheet(isPresented: $model.showingProfile) { ProfileView(session: model.session) }
            .sheet(isPresented: $model.showingCreate) { CreateRoomView(session: model.session, onCreate: model.enter) }
            .sheet(isPresented: $model.showingJoin, onDismiss: { model.session.inviteCode = nil }) { JoinRoomView(session: model.session, onJoin: model.enter) }
            .sheet(isPresented: $model.showingInvite) {
                if let room = model.currentRoom {
                    NavigationStack {
                        InviteCodeView(room: room, session: model.session)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("완료") { model.showingInvite = false }
                                }
                            }
                    }.tint(AppStyle.ink)
                }
            }
        }.tint(AppStyle.ink)
    }

    private func roomSubtitle(_ record: SavedRoomRecord) -> String {
        guard let room = model.currentRoom, room.id == record.id else { return "참여 중" }
        return "\(room.members.count)명 중 \(room.members.filter(\.isSharing).count)명 위치 공유"
    }

    private var header: some View {
        HStack {
            Text("곰만나").font(.title3.bold())
            Spacer()
            Text("함께하는 여행").font(.caption.bold())
            Button { model.showingSettings = true } label: { Image(systemName: "gearshape").frame(width: 34, height: 44) }.accessibilityLabel("앱 설정")
            Button { model.showingProfile = true } label: { MemberAvatar(character: profile.character, size: 32, color: profile.color) }.accessibilityLabel("내 프로필")
        }.foregroundStyle(AppStyle.ink)
    }
    private var pawMenu: some View {
        ZStack(alignment: .bottom) {
            if menuOpen {
                LinearGradient(colors: [.clear, Color(red: 0.20, green: 0.32, blue: 0.35).opacity(0.95)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().onTapGesture { withAnimation(.snappy) { menuOpen = false } }
                HStack(alignment: .bottom, spacing: 10) {
                    menuItem("홈", icon: "house", raised: false) { }
                    menuItem("새 방 만들기", icon: "person.2", raised: true) { model.showingCreate = true }
                    menuItem("방 참여", icon: "qrcode", raised: true) { model.showingJoin = true }
                    menuItem("최근 여행", icon: "book", raised: false) { model.showingTrips = true }
                }.padding(.horizontal, 24).padding(.bottom, 88).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { menuOpen.toggle() } } label: {
                Image("MenuPaw").resizable().scaledToFit().frame(width: 38, height: 34)
                    .frame(width: 64, height: 64).background(AppStyle.accent, in: Circle())
                    .rotationEffect(.degrees(menuOpen ? 15 : 0)).shadow(color: .black.opacity(0.12), radius: 10, y: 6)
            }.buttonStyle(.plain).accessibilityLabel(menuOpen ? "메뉴 닫기" : "여행 메뉴 열기").padding(.bottom, 6)
        }.frame(maxHeight: menuOpen ? .infinity : 80)
    }
    private func menuItem(_ title: String, icon: String, raised: Bool, action: @escaping () -> Void) -> some View {
        Button { menuOpen = false; action() } label: {
            VStack(spacing: 12) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.black.opacity(0.8))
                    .frame(width: 64, height: 70).background { Image("MenuToe").resizable().scaledToFit() }
                Text(title).font(.caption2.bold()).foregroundStyle(.white)
            }.frame(maxWidth: .infinity).padding(.bottom, raised ? 60 : 0)
        }.buttonStyle(.plain)
    }

}

#Preview { HomeView(session: .preview()) }
