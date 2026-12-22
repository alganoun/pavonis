import SwiftUI

/// The values of the design, defined here only. Boards and measures: docs/design.
enum Theme {
    // Surfaces, from the back to the front.
    static let surface = color(0x101113)
    static let rail = color(0x191A1C)
    /// Behind the sidebar and its title bar, measured on board 04. It is lighter at the top left corner.
    static let sidebar = LinearGradient(
        stops: ([
            (0.05, 0x212224), (0.13, 0x1F2022), (0.21, 0x1C1D1F), (0.27, 0x1A1B1D), (0.42, 0x17181A),
            (0.58, 0x141517), (0.73, 0x131416), (0.88, 0x111214), (1, 0x101113),
        ] as [(Double, UInt32)]).map { .init(color: color($0.1), location: $0.0) },
        startPoint: .topLeading, endPoint: UnitPoint(x: 1.12, y: 0.8))
    static let raised = color(0x1D1F24)
    static let hover = color(0x22252A)
    /// A selected row of the sidebar: a gradient from its top left corner to the middle, and a border.
    static let rowSelected = [color(0x2E3136), color(0x23262B)]
    static let rowEdge = [color(0x494C50), color(0x3E4146)]
    /// The row of the space selector that Enter takes: the muted color at 12 % over `raised`.
    static let pointed = color(0x2D2F35)
    static let border = color(0x2B2E33)
    /// Around what is selected or open.
    static let edge = text.opacity(0.14)

    static let text = color(0xE8EAED)
    static let muted = color(0xA1A7B2)
    static let accent = color(0xC4C8CE)
    /// The title of a terminal in the sidebar.
    static let rowText = color(0xCCCFD5)

    /// The ink of the logo of each agent program.
    static let claudeInk = color(0xFF9369)
    static let codexInk = color(0x89A6FF)
    static let openCodeInk = color(0xD2D7E1)
    static let copilotInk = color(0xD9C8FF)

    static let waiting = color(0xFF8966)
    /// The border of the hint of an answer that waits out of sight.
    static let waitingEdge = waiting.opacity(0.35)
    static let working = color(0x86C989)
    static let done = color(0x5AB0FF)
    static let idle = color(0x858C98)
    static let error = color(0xED9399)

    /// The marks of the spaces, handed out by position in the list: neighbours never share a color.
    static let marks = ([0xEFB1DC, 0xF0B78C, 0x9ABDFA, 0x85CEB9, 0xBBACF3, 0xF1CD83, 0x89CDD1] as [UInt32]).map {
        color($0)
    }
    /// The mark of "Hors espace", and the ink of the others.
    static let neutralMark = color(0x3A3D44)
    static let markInk = color(0x19191D)
    static let markEdge = Color.white.opacity(0.125)
    /// The edge of the space selector, which floats over the window: the muted color at 24 % over `raised`.
    static let panelEdge = color(0x3D4046)
    static let shadow = Color.black.opacity(0.4)

    enum TextSize {
        static let page: CGFloat = 26
        static let section: CGFloat = 20
        static let card: CGFloat = 15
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
        static let panel: CGFloat = 12
        static let window: CGFloat = 13
    }

    /// The rows of the sidebar, in points, measured on board 04.
    enum Row {
        /// Between the edge of the sidebar and a row.
        static let margin: CGFloat = 10
        /// Between a cell of the list and the edge of the sidebar, which the list decides.
        static let cellInset: CGFloat = 16
        static let spacing: CGFloat = 4
        static let agentHeight: CGFloat = 50.5
        static let terminalHeight: CGFloat = 32
        /// An agent row: the logo, then the title and the line under it.
        static let tileX: CGFloat = 8
        static let tileY: CGFloat = 6
        static let tile: CGFloat = 19
        static let tileRadius: CGFloat = 5
        static let glyph: CGFloat = 16
        static let textX: CGFloat = 36.5
        static let trailing: CGFloat = 8.5
        static let titleCentre: CGFloat = 16
        static let secondCentre: CGFloat = 36.5
        /// A terminal row: the centre of its icon and the left side of its title.
        static let iconCentre: CGFloat = 17.5
        static let terminalIcon: CGFloat = 16
        static let terminalTextX: CGFloat = 36
        static let shortcutTrailing: CGFloat = 10
        /// The title of a section is 9 from the top of its header, which is 13 under the section before: that puts it
        /// 24 below the last row, and 16 above the first row of its own.
        static let header: CGFloat = 23
        static let headerContent: CGFloat = 18
        static let addTrailing: CGFloat = 18
        static let hintHeight: CGFloat = 32
    }

    /// The card of a window without a session, in points, measured on board 03.
    enum Card {
        static let width: CGFloat = 528
        static let padding: CGFloat = 17
        /// Between two lines, and between two buttons.
        static let spacing: CGFloat = 9
        static let title: CGFloat = 23
        static let button: CGFloat = 30
        static let buttonInset: CGFloat = 11
        static let iconGap: CGFloat = 5
        /// Around the logo and the name of an agent.
        static let choiceInset: CGFloat = 8
    }

    /// Above and below the terminal, in points, measured on board 04.
    enum Bar {
        static let line: CGFloat = 1
        /// The title bar already puts 4 before its first item.
        static let titleInset: CGFloat = 10
        static let titleGap: CGFloat = 11
        /// What the longest status, the logo, the button and the space around them take of the header.
        static let besideTitle: CGFloat = 264
        static let windowButtons: CGFloat = 130
        static let buttonIcon: CGFloat = 12
        /// Between the edges of the footer and its line, its branch and its program.
        static let inset: CGFloat = 21
        static let footer: CGFloat = 44
        /// Its text is in the middle of this, under the line: a bit above the middle of the footer.
        static let footerText: CGFloat = 38
        static let branchIcon: CGFloat = 14
        static let branchGap: CGFloat = 9
    }

    /// The line of GitLab at the bottom of the sidebar, in points, measured on board 07.
    enum GitLab {
        static let height: CGFloat = 33
        static let dot: CGFloat = 7
        static let inset: CGFloat = 18
        static let textX: CGFloat = 33
        /// Puts the icon of the button 26 from the edge of the sidebar.
        static let refreshTrailing: CGFloat = 14
        static let labelsHeight: CGFloat = 220
        static let meaningWidth: CGFloat = 140
    }

    /// Between the terminal and the edges of its area, measured on board 04: the text starts 21 from the edge, and
    /// 20 under the line.
    static let terminalInsets = NSEdgeInsets(top: 20, left: 21, bottom: 10, right: 21)

    static let sidebarWidth: CGFloat = 264
    static let iconSize: CGFloat = 14
    /// Puts the title of a sidebar section 20 from the edge of the window.
    static let sectionInset: CGFloat = 6

    private static func color(_ hex: UInt32) -> Color {
        func part(_ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) / 255 }
        return Color(.sRGB, red: part(16), green: part(8), blue: part(0))
    }
}
