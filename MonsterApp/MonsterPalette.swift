import SwiftUI
import UIKit

extension Color {
    /// A colour that follows light and dark mode.
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}

/// The app's colours. The backdrop and tile face match TubeTiles.
enum MonsterPalette {
    /// The backdrop tiles are shown on.
    static let paper = Color(
        light: Color(red: 0.93, green: 0.91, blue: 0.86), dark: Color(red: 0.07, green: 0.07, blue: 0.08)
    )
    /// The blank surface of a tile: the outside of the solid.
    static let face = Color(
        light: Color(red: 0.99, green: 0.98, blue: 0.95), dark: Color(red: 0.15, green: 0.155, blue: 0.17)
    )
    /// The tile's border.
    static let outline = Color(light: Color(white: 0.25), dark: Color(white: 0.72))
    /// The solid's outline where it crosses the rim.
    static let ink = Color(light: Color(white: 0.08), dark: Color(red: 0.93, green: 0.91, blue: 0.87))
    /// The parts of the rim that are inside the solid.
    static let solid = Color(
        light: Color(red: 0.93, green: 0.62, blue: 0.72), dark: Color(red: 0.72, green: 0.36, blue: 0.50)
    )
}
