import SwiftUI
import MapKit

struct RoomView: View {
    let room: Room
    let onRemove: () -> Void
    let session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var showingMapMenu = false
    @State private var showingMembers = false
    @State private var showingInvite = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: RoomViewModel
    @State private var profile = ProfileViewModel.shared
    @State private var placeSearch = PlaceSearchViewModel()
    @State private var placeDetails: PlaceDetailsViewModel?
    init(room: Room, session: AppSession? = nil, model: RoomViewModel? = nil, onRemove: @escaping () -> Void) {
        self.room = room
        self.session = session ?? .shared
        self.onRemove = onRemove
        _model = State(initialValue: model ?? RoomViewModel(members: room.members, session: session ?? .shared))
    }

    private var currentRoom: Room {
        var current = room
        current.members = session.current?.room.id == room.id ? (session.current?.room.members ?? []) : []
        current.members = session.contentSafety.visibleContent(current.members)
        return current
    }

    var body: some View {
        GeometryReader { geometry in
            let bottomInset = geometry.safeAreaInsets.bottom
            let fullHeight = geometry.size.height + bottomInset
            ZStack(alignment: .bottom) {
                roomMap
                VStack(spacing: 12) {
                    HStack {
                        Spacer()
                        Button { model.resetEntryCamera() } label: { Image(systemName: "location").frame(width: 44, height: 44).background(AppStyle.field, in: Circle()) }.accessibilityLabel("내 위치로")
                    }
                    VStack {
                        HStack(spacing: 12) {
                            PrimaryButton(title: "메모") { model.showingNotes = true }
                            PrimaryButton(title: model.isMarking ? "마커 취소" : "마커") { model.toggleMarking() }
                            Button { showingMembers = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 36, height: 44) }.accessibilityLabel("공유 설정")
                            Button { showingInvite = true } label: { Image(systemName: "square.and.arrow.up").frame(width: 36, height: 44) }.accessibilityLabel("일행 초대")
                        }
                    }.padding(18).background(AppStyle.field, in: RoundedRectangle(cornerRadius: 26))
                }.padding(.horizontal, 16).padding(.bottom, bottomInset + 12)
            }
            .frame(width: geometry.size.width, height: fullHeight)
            .overlay(alignment: .top) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button { showingMapMenu = true } label: {
                            Image("MenuPaw").resizable().scaledToFit().frame(width: 32, height: 30).frame(width: 54, height: 54).background(AppStyle.accent, in: Circle())
                        }.accessibilityLabel("여행 메뉴")
                        Spacer(minLength: 0)
                        Text(room.title).font(.caption).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 6).background(AppStyle.field, in: Capsule())
                        Spacer(minLength: 0)
                        Button { showingMembers = true } label: {
                            HStack(spacing: -8) {
                                ForEach(Array(currentRoom.members.prefix(2))) { member in
                                    MemberAvatar(character: .bear, size: 34, color: bearColor(member))
                                }
                                Text(currentRoom.members.count > 2 ? "+\(currentRoom.members.count - 2)" : "\(currentRoom.members.count)명").font(.caption).padding(.leading, 14)
                            }.padding(8).background(AppStyle.field, in: Capsule())
                        }.accessibilityLabel("참여자 목록 열기")
                    }
                }.padding(.horizontal, 18).padding(.top, 12)
                .opacity(placeSearch.isOpen ? 0 : 1).allowsHitTesting(!placeSearch.isOpen)
            }
            .overlay(alignment: .topLeading) {
                PlaceSearchView(model: placeSearch, width: max(48, geometry.size.width - 32)) {
                    model.clearMapSelection()
                } onSelect: { place in
                    model.searchedPlace = place
                    withAnimation(.easeOut(duration: 0.3)) {
                        model.camera = .region(MKCoordinateRegion(
                            center: place.placemark.coordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)))
                    }
                } onMapResults: { places in
                    model.searchedPlaces = places
                }
                .padding(16).opacity(placeSearch.isOpen ? 1 : 0).allowsHitTesting(placeSearch.isOpen)
            }
            .overlay(alignment: .top) {
                if !placeSearch.isOpen, let error = model.errorMessage ?? (model.meetingPoint.isEnabled ? model.meetingPoint.error : nil) {
                    Text(error).font(.caption).foregroundStyle(.red)
                        .padding(12).frame(maxWidth: .infinity)
                        .background(AppStyle.background, in: RoundedRectangle(cornerRadius: 16))
                        .padding(.horizontal, 16).padding(.top, 78)
                }
            }
            .coordinateSpace(name: "roomPanelContainer")
            .clipped()
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            model.updateMembers(currentRoom.members)
            model.resetEntryCamera()
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.run(room: room) }
        }
        .onChange(of: session.dataRevision) { _, _ in model.invalidateData() }
        .onChange(of: session.current?.room.members) { _, members in
            model.updateMembers(session.contentSafety.visibleContent(session.current?.room.id == room.id ? (members ?? []) : []))
        }
        .toolbar(.hidden, for: .navigationBar)
        .foregroundStyle(AppStyle.ink)
        .confirmationDialog("여행 메뉴", isPresented: $showingMapMenu, titleVisibility: .visible) {
            Button("홈으로") { dismiss() }
            Button("장소 검색") { placeSearch.isOpen = true }
            Button("중간 지점 계산") { model.showingMeetingPoint = true }
            Button("이동 경로 보기") { model.showingRoutes = true }
            Button("방 설정") { model.showingSettings = true }
        }
        .sheet(isPresented: $showingMembers) {
            membersSheet
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingInvite) { NavigationStack { InviteCodeView(room: currentRoom, session: session).toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { showingInvite = false } } } } }
        .alert("마킹 이름", isPresented: $model.showingMarkName) {
            TextField("예: 여기서 만나요", text: $model.markName)
            Button("취소", role: .cancel) { model.cancelMark() }
            Button("저장") { Task { await model.saveMark() } }.disabled(!model.canSaveMark)
            if model.canDeleteMark {
                Button("마킹 삭제", role: .destructive) { Task { await model.deletePendingMark() } }
            }
        } message: {
            Text("장소 이름을 입력해 주세요.")
        }
        .sheet(isPresented: $model.showingMeetingPoint) {
            MeetingPointView(roomModel: model)
        }
        .sheet(isPresented: $model.showingNotes) { MemberNotesView(room: currentRoom, session: session) }
        .sheet(isPresented: $model.showingRoutes) { RoutesView(roomID: room.id, title: room.title, session: session) }
        .sheet(isPresented: $model.showingSettings) { RoomSettingsView(room: currentRoom, onRemove: onRemove, session: session) }
        .sheet(item: $placeDetails) { PlaceDetailsView(model: $0) }
    }
    private func bearColor(_ member: RoomMember) -> TravelColor {
        if member.id == room.myMemberID { return profile.color }
        return TravelColor.forUser(member.userID)
    }
    private var roomMap: some View {
        MapReader { proxy in
            Map(position: $model.camera) {
                ForEach(Array(model.searchedPlaces.enumerated()), id: \.offset) { _, place in
                    Annotation(place.name ?? "검색한 장소", coordinate: place.placemark.coordinate, anchor: .center) {
                        Button {
                            if model.isMarking { model.pinSearchedPlace(place) }
                            else {
                                placeSearch.close()
                                placeDetails = PlaceDetailsViewModel(place: place)
                            }
                        } label: {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(AppStyle.accent.opacity(0.7), AppStyle.background)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .top) {
                            Text(place.name ?? "검색한 장소")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(AppStyle.background, in: RoundedRectangle(cornerRadius: 10))
                                .fixedSize().offset(y: 46).allowsHitTesting(false)
                        }
                        .accessibilityLabel(place.name ?? "검색한 장소")
                        .accessibilityHint(model.isMarking ? "고정 마커 만들기" : "장소 상세 정보 보기")
                    }.annotationTitles(.hidden)
                }
                ForEach(currentRoom.members) { member in
                    if let coordinate = model.coordinate(for: member) {
                        Annotation(member.name, coordinate: coordinate, anchor: .center) {
                            MapMemberAnnotationView(roomID: room.id, member: member,
                                character: member.id == room.myMemberID ? profile.character : member.character,
                                color: bearColor(member),
                                model: model,
                                onNoteTap: { model.tapMapNote(member) },
                                session: session, onTap: { model.tapMapProfile(member) })
                        }.annotationTitles(.hidden)
                    }
                }
                if let coordinate = model.meetingPoint.coordinate {
                    Annotation("실시간 중간 지점", coordinate: coordinate, anchor: .center) {
                        MeetingPointAnnotationView(model: model)
                    }.annotationTitles(.hidden)
                }
                ForEach(model.displayedMarks) { mark in
                    Annotation(mark.name, coordinate: mark.coordinate, anchor: .center) {
                        MapMarkAnnotationView(markID: mark.id, model: model)
                    }.annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .onMapCameraChange(frequency: .continuous) { context in
                model.updateMapZoom(distance: context.camera.distance)
                placeSearch.region = context.region
            }
            .background {
                MapBackgroundTapObserver(isMarking: model.isMarking) { coordinate in
                    if model.isMarking { model.placeMark(at: coordinate) }
                    else { model.clearMapSelection() }
                }
            }
            .overlay(alignment: .top) {
                if model.isMarking {
                    Text("지도에서 위치 선택")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(AppStyle.background, in: Capsule())
                        .padding(.top, 80)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var membersSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 6) {
                    Toggle("내 위치 공유", isOn: Binding(get: { model.isSharing }, set: { value in
                        Task { await model.setSharing(value, room: room) }
                    })).tint(AppStyle.accent).disabled(model.changingSharing)
                    if let message = model.locationMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                        Button("위치 권한 설정") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                    }
                    if let errorMessage = model.errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                    ForEach(currentRoom.members) { member in
                        HStack(spacing: 14) {
                            if member.id == room.myMemberID {
                                Button { model.showingProfile = true } label: {
                                    MemberAvatar(character: profile.character, color: profile.color)
                                        .overlay(alignment: .bottomTrailing) {
                                            Image(systemName: "pencil.circle.fill")
                                                .font(.system(size: 17))
                                                .foregroundStyle(AppStyle.onAccent, AppStyle.accent)
                                        }
                                }.buttonStyle(.plain).accessibilityLabel("내 프로필 변경")
                            } else {
                                Button { model.focus(member) } label: {
                                    MemberAvatar(character: .bear, color: bearColor(member))
                                }
                                .buttonStyle(.plain)
                                .disabled(model.coordinate(for: member) == nil)
                                .accessibilityLabel("\(member.name) 위치와 메모 보기")
                            }
                            Button { model.focus(member) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(member.name).font(.body.weight(.medium))
                                        Text(model.distanceLabel(to: member)).font(.caption).foregroundStyle(.secondary)
                                        if let device = member.deviceStatus, member.isSharing {
                                            Text(device.label).font(.caption2).foregroundStyle(.secondary)
                                            if device.isStale, (device.batteryPercent ?? 100) <= 5 {
                                                Text("위치 갱신 중단")
                                                    .font(.caption2).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    if member.id == room.myMemberID {
                                        Text("나").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if member.isHost {
                                        Text("방장").font(.caption2.bold()).padding(6)
                                            .background(AppStyle.accentSoft, in: Capsule())
                                            .foregroundStyle(AppStyle.accent)
                                    }
                                    Spacer()
                                    if model.coordinate(for: member) != nil {
                                        Image(systemName: "location").foregroundStyle(AppStyle.accent)
                                    } else {
                                        Text(member.isSharing ? "위치 확인 중" : "위치 공유 꺼짐")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .disabled(model.coordinate(for: member) == nil)
                        }.padding(.vertical, 8)
                    }
                }.padding(24)
            }
            .background(AppStyle.background)
            .navigationTitle("참여자").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { showingMembers = false } } }
            .sheet(isPresented: $model.showingProfile) { ProfileView(session: session) }
        }
    }
}
#Preview { NavigationStack { RoomView(room: .sample) {} } }
