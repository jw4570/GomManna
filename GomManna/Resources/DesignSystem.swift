import SwiftUI
import UIKit

enum AppStyle {
    static let accent = Color("GMHoney")
    static let onAccent = Color(red: 0.16, green: 0.15, blue: 0.12)
    static let ink = adaptive(light: UIColor(red: 0.094, green: 0.216, blue: 0.282, alpha: 1), dark: .init(white: 0.93, alpha: 1))
    static let apricot = adaptive(light: UIColor(red: 0.957, green: 0.839, blue: 0.722, alpha: 1), dark: UIColor(red: 0.20, green: 0.19, blue: 0.17, alpha: 1))
    static let accentSoft = adaptive(light: UIColor(red: 1, green: 0.941, blue: 0.655, alpha: 1), dark: UIColor(red: 0.28, green: 0.25, blue: 0.15, alpha: 1))
    static let background = Color("GMCream")
    static let field = adaptive(light: .white, dark: UIColor(red: 0.17, green: 0.18, blue: 0.18, alpha: 1))
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }
}
