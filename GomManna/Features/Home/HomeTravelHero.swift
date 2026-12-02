import SwiftUI

struct HomeTravelHero: View {
    var illustrationOnly = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !illustrationOnly {
            Text("따로 걷다가,\n곧 만나.").font(.system(size: 32, weight: .bold)).lineSpacing(7)
                .padding(.horizontal, 24)
            Text("우리의 여행은, 함께 이어지니까").font(.system(size: 13, weight: .medium)).padding(.horizontal, 24)
            }
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .topLeading) {
                    asset("HeroStore", w, 0.071, 0.16, 0.20, 0.21)
                    asset("HeroCafe", w, 0.72, 0.16, 0.18, 0.19)
                    asset("HeroTrees", w, 0.035, 0.21, 0.94, 0.44)
                    asset("HeroPaths", w, 0.10, 0.32, 0.80, 0.59)
                    asset("HeroSun", w, 0.42, 0.14, 0.16, 0.26)
                    asset("HeroLeft", w, 0.15, 0.41, 0.165, 0.38)
                    asset("HeroRight", w, 0.67, 0.40, 0.165, 0.38)
                    asset("HeroTiny", w, 0.44, 0.43, 0.145, 0.28)
                    asset("HeroRipples", w, 0.41, 0.86, 0.18, 0.07)
                }
            }.aspectRatio(358 / 220, contentMode: .fit).padding(.horizontal, 16).padding(.top, illustrationOnly ? 0 : -20)
        }.padding(.top, illustrationOnly ? 0 : 18).foregroundStyle(AppStyle.ink)
    }
    private func asset(_ name: String, _ w: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> some View {
        Image(name).resizable().scaledToFit().frame(width: w * width, height: w * 220 / 358 * height)
            .offset(x: w * x, y: w * 220 / 358 * y).accessibilityHidden(true)
    }
}
struct HomeRoomCard: View {
    let title: String
    let subtitle: String
    var color: TravelColor = .sage
    var body: some View {
        HStack(spacing: 16) {
            Image("RoomBear").resizable().scaledToFit().frame(width: 62, height: 62)
                .background(AppStyle.background, in: Circle())
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11, weight: .medium)).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline)
        }.padding(.horizontal, 29).frame(height: 98)
            .frame(maxWidth: .infinity).foregroundStyle(AppStyle.ink)
            .background { HomeRoomHexagon().fill(color.color).overlay { HomeRoomHexagon().stroke(TravelColor.honey.color.opacity(0.7), lineWidth: 1) } }
    }
}

private struct HomeRoomHexagon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let inset: CGFloat = 28
            p.move(to: CGPoint(x: inset, y: 0)); p.addLine(to: CGPoint(x: rect.width - inset, y: 0))
            p.addLine(to: CGPoint(x: rect.width, y: rect.midY)); p.addLine(to: CGPoint(x: rect.width - inset, y: rect.height))
            p.addLine(to: CGPoint(x: inset, y: rect.height)); p.addLine(to: CGPoint(x: 0, y: rect.midY)); p.closeSubpath()
        }
    }
}
