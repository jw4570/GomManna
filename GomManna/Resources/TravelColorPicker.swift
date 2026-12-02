import SwiftUI

extension TravelColor {
    var color: Color {
        Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
struct TravelColorPicker: View {
    let title: String
    @Binding var selection: TravelColor
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.subheadline.weight(.medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
                ForEach(TravelColor.allCases) { option in
                    Button { selection = option } label: {
                        Circle().fill(option.color).frame(width: 44, height: 44)
                            .overlay { if selection == option { Image(systemName: "checkmark").foregroundStyle(.black).font(.headline) } }
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.plain).accessibilityLabel(option.name)
                        .accessibilityAddTraits(selection == option ? .isSelected : [])
                }
            }
        }
    }
}
