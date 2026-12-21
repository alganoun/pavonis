import SwiftUI

/// The values of the design, defined here only. Boards and measures: docs/design.
enum Theme {
    // Surfaces, from the back to the front.
    static let surface = color(0x101113)
    static let rail = color(0x191A1C)
    static let raised = color(0x1D1F24)
    static let hover = color(0x22252A)
    static let selected = color(0x25292F)
    static let border = color(0x2B2E33)
    /// Around what is selected or open.
    static let edge = text.opacity(0.14)

    static let text = color(0xE8EAED)
    static let muted = color(0xA1A7B2)
    static let accent = color(0xC4C8CE)

    static let waiting = color(0xFF8966)
    static let working = color(0x86C989)
    static let done = color(0x5AB0FF)
    static let idle = color(0x858C98)
    static let error = color(0xED9399)

    enum TextSize {
        static let page: CGFloat = 26
        static let section: CGFloat = 20
        static let body: CGFloat = 13
        static let label: CGFloat = 12
        static let secondary: CGFloat = 11.5
        static let terminal: CGFloat = 13
    }

    /// Multiples of 4 points: `x3` is 12.
    enum Space {
        static let x1: CGFloat = 4
        static let x2: CGFloat = 8
        static let x3: CGFloat = 12
        static let x4: CGFloat = 16
        static let x5: CGFloat = 20
        static let x6: CGFloat = 24
        static let x8: CGFloat = 32
        static let x10: CGFloat = 40
    }

    enum Radius {
        static let button: CGFloat = 7
        static let card: CGFloat = 9
        static let row: CGFloat = 10
        static let window: CGFloat = 13
    }

    static let sidebarWidth: CGFloat = 264
    static let iconSize: CGFloat = 14

    private static func color(_ hex: UInt32) -> Color {
        func part(_ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) / 255 }
        return Color(.sRGB, red: part(16), green: part(8), blue: part(0))
    }
}
