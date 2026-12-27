import Files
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
    @MainActor static var accent: Color { accent(Appearance.shared.accent) }
    static func accent(_ accent: Appearance.Accent) -> Color { color(accentHex(accent)) }
    static func accentHex(_ accent: Appearance.Accent) -> UInt32 {
        switch accent {
        case .pierre: 0xC4C8CE
        case .iris: 0xA99FD1
        case .sauge: 0x8FB996
        }
    }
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
        /// One of the two lines of a row.
        static let line: CGFloat = 20
        /// The symbols of the cloud statuses that have no icon of their own.
        static let cloudSymbol: CGFloat = 12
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

    /// The cloud agents: their rows and their page, in points, measured on boards 04 and 17.
    enum Cloud {
        /// What a row holds, from its edges. Its height and the centres of its lines are those of an agent row.
        static let leading: CGFloat = 10
        static let trailing: CGFloat = 10.5
        static let numberGap: CGFloat = 6
        static let chip = CGSize(width: 61, height: 18)
        static let chipRadius: CGFloat = 5
        static let chipText: CGFloat = 11
        static let chipIcon: CGFloat = 12
        static let chipIconLine: CGFloat = 1.2
        static let chipSymbol: CGFloat = 10
        static let chipIconGap: CGFloat = 4
        static let projectGap: CGFloat = 8
        /// A row that waits for an answer, and the card of its comment on the page.
        static let waitingRow = waiting.opacity(0.12)
        static let waitingRowEdge = waiting.opacity(0.5)
        static let waitingBar: CGFloat = 3
        static let waitingCard = waiting.opacity(0.08)
        static let waitingCardEdge = waiting.opacity(0.4)

        /// Around the column of the page. Under the line of the header, the centres of the status, of the title and of
        /// the number are 35.5, 71 and 105.5, and the card starts at 133.
        static let margin: CGFloat = 29
        static let top: CGFloat = 24.5
        static let line: CGFloat = 20
        static let iconGap: CGFloat = 7
        static let title: CGFloat = 21
        static let titleTracking: CGFloat = -0.6
        static let titleTop: CGFloat = 12
        static let numberTop: CGFloat = 11
        static let cardTop: CGFloat = 17.5
        static let cardInset: CGFloat = 17
        static let cardHeaderTop: CGFloat = 15
        static let cardTextTop: CGFloat = 15

        /// The panel beside the page, with the line at its left. Its rows: an icon, then words.
        static let panel: CGFloat = 290
        static let panelInset: CGFloat = 20
        static let panelTop: CGFloat = 21
        static let icon: CGFloat = 15
        static let textX: CGFloat = 23.5
        static let link: CGFloat = 28
        static let linksTop: CGFloat = 6.5
        /// Above and under a line.
        static let lineTop: CGFloat = 12
        static let lineBottom: CGFloat = 17.5
        static let captionTop: CGFloat = 12
        static let caption: CGFloat = 18
        static let stepsTop: CGFloat = 6
        static let step: CGFloat = 32
        static let stepLine: CGFloat = 14
        static let labelsTop: CGFloat = 11.5
        static let label: CGFloat = 23
        static let labelGap: CGFloat = 5

        /// An advice: beside its symbol, between its sentences, and above its button.
        static let adviceIconGap: CGFloat = 9
        static let adviceTextGap: CGFloat = 4
        static let adviceButtonTop: CGFloat = 10

        /// « Répondre sur GitLab »: the room above it, the field, and the two steps under it.
        static let replyTop: CGFloat = 24
        static let answerTop: CGFloat = 11.5
        static let answer: CGFloat = 129.5
        static let answerInset: CGFloat = 13
        static let answerTextTop: CGFloat = 18
        static let stepsTextTop: CGFloat = 12

        /// What « Ticket lié », the gear and the full screen button take of the title bar, and the room a title needs to show the
        /// forge too.
        static let besideTitle: CGFloat = 256 + 2 * Changes.itemGap
        static let chippedTitle: CGFloat = 230
    }

    /// The settings of the cloud agents, in points, measured on board 18.
    enum CloudSettings {
        /// Around the page, whose first centre is 40 under the line of the header.
        static let margin: CGFloat = 28
        static let top: CGFloat = 25
        static let bottom: CGFloat = 28
        /// Between two columns, and between two cards of one column.
        static let columnGap: CGFloat = 16
        static let cardGap: CGFloat = 12
        /// Between the title and what follows it.
        static let titleBottom: CGFloat = 12

        static let label: CGFloat = 19
        static let labelGap: CGFloat = 4
        static let field: CGFloat = 33
        static let statusField: CGFloat = 29
        static let fieldInset: CGFloat = 10
        static let fieldFill = color(0x141518)
        static let fieldEdge = color(0x4F5359)
        static let fieldsBottom: CGFloat = 12

        static let cardFill = LinearGradient(
            colors: [color(0x2B2C2F), color(0x1C1D1F)], startPoint: .topLeading, endPoint: .bottomTrailing)
        static let cardEdge = color(0x393D42)
        static let cardInset: CGFloat = 17
        static let cardTitle: CGFloat = 20
        /// Between the title of a card, its fields and the text under them.
        static let sectionGap: CGFloat = 12
        static let captionTop: CGFloat = 13
        static let caption: CGFloat = 16
        static let rowGap: CGFloat = 8
        /// The field of a status takes the rest.
        static let status: CGFloat = 150
        static let arrow: CGFloat = 28
        static let lineSpacing: CGFloat = 3

        /// A secret: its lock, then its name and where it is.
        static let secret: CGFloat = 38
        static let secretGap: CGFloat = 11
        static let lock: CGFloat = 13
        static let lockGap: CGFloat = 9

        /// In the sidebar.
        static let listTop: CGFloat = 18
        static let lineTop: CGFloat = 10
        static let noteTop: CGFloat = 14

        /// What « Fermer » and the full screen button take of the title bar.
        static let besideTitle: CGFloat = 190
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
        /// What the buttons of the window and the three of the sidebar take of it when the sidebar is hidden.
        static let windowButtons: CGFloat = 198
        static let buttonIcon: CGFloat = 12
        /// Between the edges of the footer and its line, its branch and its program.
        static let inset: CGFloat = 21
        static let footer: CGFloat = 44
        /// Its text is in the middle of this, under the line: a bit above the middle of the footer.
        static let footerText: CGFloat = 38
        static let branchIcon: CGFloat = 14
        static let branchGap: CGFloat = 9
    }

    /// The activity page, its title bar and its button at the bottom of the sidebar, in points, measured on board 06.
    enum Activity {
        static let symbol = "square.3.layers.3d"

        /// Around the column. Under the line of the header, the centre of the title is at 40 and the first card at 73.5.
        static let margin: CGFloat = 30
        static let top: CGFloat = 28
        static let titleLine: CGFloat = 24
        static let cardTop: CGFloat = 21.5
        static let cardGap: CGFloat = 12

        /// The card of an agent that waits: from its top, the centres of its lines are 32.5, 72 and 97.
        static let card = waiting.opacity(0.05)
        static let cardInset: CGFloat = 21
        static let cardHeaderTop: CGFloat = 20.5
        static let cardHeader: CGFloat = 24
        static let pillGap: CGFloat = 10
        static let factGap: CGFloat = 11
        static let programGap: CGFloat = 9
        static let cardTitleTop: CGFloat = 17.5
        static let cardTitle: CGFloat = 20
        static let questionTop: CGFloat = 6
        static let questionLine: CGFloat = 18
        static let questionLines = 4

        /// The title of a group is 33.5 under what is before it, and its rows start 15 under that.
        static let groupTop: CGFloat = 23.5
        static let groupHeader: CGFloat = 20
        static let groupBottom: CGFloat = 5
        /// Where the board has a dot: its icon is centred in this.
        static let dot: CGFloat = 7
        static let groupTextX: CGFloat = 16.5
        static let countGap: CGFloat = 10

        /// A row, with its line: the centres of its two lines are 17 and 36 from its top.
        static let row: CGFloat = 52
        static let rowTextTop: CGFloat = 8
        static let rowTextGap: CGFloat = 1
        static let rowLine: CGFloat = 18
        static let rowTextX: CGFloat = 28
        static let buttonGap: CGFloat = 30

        /// In the title bar, the dot before « En direct ».
        static let liveDot: CGFloat = 7
        static let liveGap: CGFloat = 11
        /// What the state of the connection and the full screen button take of the title bar.
        static let besideTitle: CGFloat = 200
        static let besideOutage: CGFloat = 320

        /// The bar at the bottom of the sidebar, under its line, and what its button holds.
        static let bar: CGFloat = 43
        static let barButton: CGFloat = 28
        static let barTrailing: CGFloat = 19
        static let barGap: CGFloat = 7
        static let barIcon: CGFloat = 12
    }

    /// The settings of the look, in points, measured on board 15.
    enum Settings {
        /// The column, centred, and around it. Under the line of the header, the centre of the title is at 40.
        static let column: CGFloat = 700
        static let margin: CGFloat = 30
        static let top: CGFloat = 28
        static let titleLine: CGFloat = 24
        static let cardsTop: CGFloat = 21.5

        /// The card of an accent, a small window, and its name under it.
        static let card: CGFloat = 126
        static let cardGap: CGFloat = 15
        static let name: CGFloat = 20
        static let nameTop: CGFloat = 10
        static let inset: CGFloat = 7
        static let railShare: CGFloat = 0.31
        static let railRadius: CGFloat = 4
        static let barRadius: CGFloat = 1.5
        /// The rows of its sidebar, from the top of the card, then the lines beside it.
        static let rowsTop: CGFloat = 22
        static let rowStep: CGFloat = 14
        static let rowHeight: CGFloat = 6
        static let rowWidth: CGFloat = 0.72
        static let chosenWidth: CGFloat = 0.92
        static let linesTop: CGFloat = 21
        static let linesLeading: CGFloat = 14
        static let lineStep: CGFloat = 11
        static let lineHeight: CGFloat = 4
        static let lineWidths: [CGFloat] = [0.57, 0.66, 0.85, 0.77, 0.58, 0.85, 0.42]
        static let chosen = 2

        /// A setting, with its line.
        static let rowsGap: CGFloat = 15
        static let row: CGFloat = 57
        static let dot: CGFloat = 7
        static let dotGap: CGFloat = 9.5
        static let chevronGap: CGFloat = 7
        static let toggle = CGSize(width: 29, height: 17)
        static let knob: CGFloat = 11
        static let toggleOff = color(0x25292F)

        /// The gear at the bottom of the sidebar.
        static let gearCentre: CGFloat = 29.5
        /// What « Agents cloud », the cross and the full screen button take of the title bar.
        static let besideTitle: CGFloat = 270
    }

    /// The quota of the agent programs, at the bottom of the sidebar, in points, measured on board 06.
    enum Quota {
        /// From the edges of the sidebar to what a block holds.
        static let leading: CGFloat = 18
        static let trailing: CGFloat = 19
        /// From the edge of the sidebar, the name and the bar. The bar takes the room that is left.
        static let nameX: CGFloat = 46
        static let barX: CGFloat = 118
        static let bar: CGFloat = 4
        static let percent: CGFloat = 42
        /// Under the line, the centres of the title and of the first window are 22.5 and 49.
        static let titleTop: CGFloat = 12.5
        static let title: CGFloat = 20
        static let titleGap: CGFloat = 8.5
        static let window: CGFloat = 16
        static let windowGap: CGFloat = 9.5
        static let bottom: CGFloat = 15.5
        /// The hour of the reset, under the label, which the board does not have.
        static let resetText: CGFloat = 10.5
        static let reset: CGFloat = 14
        /// One line per agent when the sidebar is lower than this, plus so much for each agent shown.
        static let tall: CGFloat = 360
        static let tallPerAgent: CGFloat = 120
        static let short: CGFloat = 34
        /// A window that is nearly used up. Not `waiting`, which is for an agent that waits.
        static let close = color(0xF1CD83)
    }

    /// The inbox, in points, measured on board 11. The margins of its detail are those of `Page`.
    enum Inbox {
        static let symbol = "tray"
        /// The count of unread beside its view, in the sidebar.
        static let badge: CGFloat = 22

        /// The list, or half of a narrower area.
        static let list: CGFloat = 304.5
        /// Between a row and the sides of the list, and between two rows.
        static let margin: CGFloat = 10
        static let rowGap: CGFloat = 4
        static let rowInset: CGFloat = 12
        /// The three lines of a row, 94 high with its insets.
        static let authorLine: CGFloat = 21
        static let avatarGap: CGFloat = 9
        static let titleTop: CGFloat = 6
        static let titleLine: CGFloat = 20
        static let referenceTop: CGFloat = 5.5
        static let referenceLine: CGFloat = 17.5
        static let dot: CGFloat = 7

        /// Of the detail, above the line of the ticket and between its parts.
        static let top: CGFloat = 29
        static let headerGap: CGFloat = 13
        static let title: CGFloat = 18
        static let subjectTop: CGFloat = 19
        static let lineTop: CGFloat = 16
        static let authorTop: CGFloat = 18
        static let textTop: CGFloat = 10
        static let cardTop: CGFloat = 14
        static let cardGap: CGFloat = 8
        static let cardInset: CGFloat = 17
        static let cardSpacing: CGFloat = 12
        static let programGap: CGFloat = 10
        static let buttonTop: CGFloat = 16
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

    /// The tickets, in points, measured on board 07. Places across the list are from the edges of its area.
    enum Tickets {
        /// The switch of the pages and the one of the stages: a track with its chosen part.
        static let switchHeight: CGFloat = 37
        static let switchChosen: CGFloat = 30
        static let switchRadius: CGFloat = 12
        static let switchChosenRadius: CGFloat = 9
        static let switchFill = color(0x151618)
        static let switchChosenFill = [color(0x383C42), color(0x2C3034)]
        static let switchIconGap: CGFloat = 7
        /// In the sidebar: above the switch, under it, above the first view and around the title "Vues".
        static let switchTop: CGFloat = 4
        static let lineTop: CGFloat = 12.5
        static let viewsTop: CGFloat = 9.5
        /// Puts the title "Agents" 33 under the line, as on board 04.
        static let listTop: CGFloat = 22
        static let viewsTitle: CGFloat = 32
        static let viewsTitleBottom: CGFloat = 4
        /// Puts "Vues" 20 from the edge of the sidebar, as the titles of the sections.
        static let viewsTitleX: CGFloat = 10
        static let viewIcon: CGFloat = 13

        /// The bar above the list.
        static let barTop: CGFloat = 4.5
        static let barBottom: CGFloat = 10.5
        static let stagesWidth: CGFloat = 304
        static let stagesHeight: CGFloat = 31
        static let stageChosen: CGFloat = 24
        static let totalGap: CGFloat = 14
        /// The round buttons of the bar: those of the filters, the columns and the layout, and the ones that scroll the
        /// board.
        static let filter: CGFloat = 29
        static let filterFill = color(0x1B1C20)
        static let scroll: CGFloat = 24
        static let scrollGap: CGFloat = 4
        static let buttonGap: CGFloat = 8

        static let margin: CGFloat = 12
        /// Between a cell of the list and the edges of its area, which the list decides.
        static let cellLeading: CGFloat = 8
        static let cellTrailing: CGFloat = 9
        static let header: CGFloat = 36
        static let headerRadius: CGFloat = 8
        static let headerTint = 0.08
        /// Above a header that follows a row, and under every header.
        static let headerTop: CGFloat = 6.5
        static let headerBottom: CGFloat = 3.5
        static let chevronCentre: CGFloat = 32
        static let headerIconCentre: CGFloat = 56
        static let headerTextX: CGFloat = 74.5
        static let countGap: CGFloat = 11

        static let row: CGFloat = 44
        static let priorityCentre: CGFloat = 56
        static let numberX: CGFloat = 76
        static let statusCentre: CGFloat = 144
        static let titleX: CGFloat = 166
        /// The right side of the date, of the avatar and of the project, from the right.
        static let dateRight: CGFloat = 25
        static let dateWidth: CGFloat = 56
        static let avatarRight: CGFloat = 89.5
        static let avatar: CGFloat = 21
        static let avatarText: CGFloat = 9
        static let projectRight: CGFloat = 122
        static let projectWidth: CGFloat = 112
        static let typeWidth: CGFloat = 68
        static let chipGap: CGFloat = 8
        static let chipHeight: CGFloat = 22
        static let chipRadius: CGFloat = 6
        static let chipInset: CGFloat = 8
        static let chipIcon: CGFloat = 14
        static let chipIconGap: CGFloat = 4
        /// A narrower list keeps only the icons of the chips, so that the titles can still be read.
        static let compactWidth: CGFloat = 720

        /// The hexagon of a status.
        static let statusWidth: CGFloat = 14
        static let statusHeight: CGFloat = 15.5
        static let statusLine: CGFloat = 1.4
        /// The room of the priority of a ticket, and of the chevron of a header.
        static let symbolWidth: CGFloat = 20

        /// By the id of the person, modulo their number: 11 to 14 have the colors of the board.
        static let people = [
            color(0x98D5BD), marks[0], marks[5], marks[6], color(0xA3C6EC), color(0xF2B69A),
            color(0xBDAFE9),
        ]
    }

    /// The board of the tickets, in points, measured on board 08.
    enum Board {
        /// A column, and the space around it: at the sides, between two and under them.
        static let column: CGFloat = 282.5
        static let gap: CGFloat = 12
        static let margin: CGFloat = 12
        static let columnFill = color(0x0E0F11)
        static let columnRadius: CGFloat = 13

        /// The header of a column. Its content is a bit above its middle. Places are from the sides of the column.
        static let header: CGFloat = 45.5
        static let headerContent: CGFloat = 45
        static let chevronCentre: CGFloat = 20.5
        static let headerIconCentre: CGFloat = 44
        static let headerTextX: CGFloat = 62
        static let hideCentre: CGFloat = 20

        /// A folded column, and the room of its title, which reads downward.
        static let folded: CGFloat = 44
        static let foldedTitle: CGFloat = 180

        static let cardInset: CGFloat = 8
        static let cardGap: CGFloat = 8.5
        static let cardEdge = color(0x222529)
        /// From the top left corner to the middle of the card.
        static let cardFill = [color(0x252729), color(0x161719)]
        /// The three lines of a card. With a title of one line, their centres are 23.5, 56 and 89 from its top.
        static let cardTop: CGFloat = 12.5
        static let numberLine: CGFloat = 22
        static let titleTop: CGFloat = 11.5
        static let titleLine: CGFloat = 20
        /// Puts the first line of the title in the middle of `titleLine`, when there are two.
        static let titleInset: CGFloat = 1.5
        static let chipsTop: CGFloat = 12
        static let cardBottom: CGFloat = 12.5
        /// From the sides of a card: its number and its avatar, the hexagon and the priority, the title and the chips.
        static let cardPadding: CGFloat = 13
        static let symbolCentre: CGFloat = 21
        static let textX: CGFloat = 37
        static let lineGap: CGFloat = 8
        static let chipGap: CGFloat = 6
    }

    /// The page of a ticket, in points, measured on board 09.
    enum Page {
        /// A narrower page puts the properties in the column, under the title.
        static let narrow: CGFloat = 620
        /// The panel of the properties, with the line at its left, and the space around what it holds.
        static let panel: CGFloat = 239
        static let panelInset: CGFloat = 17
        static let panelTop: CGFloat = 23
        static let panelTitleBottom: CGFloat = 17
        static let panelLabel: CGFloat = 85
        static let panelRow: CGFloat = 34
        static let panelGap: CGFloat = 16
        static let valueGap: CGFloat = 8

        /// Around the column, and above what follows the line of the epic, the title and a section.
        static let margin: CGFloat = 30
        static let top: CGFloat = 28
        static let bottom: CGFloat = 40
        static let titleTop: CGFloat = 17
        /// The letters of the title are closer than in Geist.
        static let titleTracking: CGFloat = -1
        static let textTop: CGFloat = 16
        static let sectionTop: CGFloat = 24
        static let sectionGap: CGFloat = 10
        static let lineTop: CGFloat = 16
        static let activityTop: CGFloat = 25
        static let headerGap: CGFloat = 16
        static let headerIconGap: CGFloat = 10

        /// Of descriptions and comments. Their lines are 23.5 apart, which is 5.5 more than Geist takes.
        static let text: CGFloat = 14
        static let lineSpacing: CGFloat = 5.5
        static let code: CGFloat = 12.5
        static let heading: CGFloat = 18
        static let blockGap: CGFloat = 12
        static let headingTop: CGFloat = 12
        static let itemGap: CGFloat = 8
        static let box: CGFloat = 15
        static let boxRadius: CGFloat = 4
        static let boxLine: CGFloat = 1.4
        static let markerGap: CGFloat = 9
        static let quoteBar: CGFloat = 3
        static let quoteGap: CGFloat = 12
        static let codeInset: CGFloat = 12
        static let cellInset: CGFloat = 10
        static let cellHeight: CGFloat = 5
        /// A longer cell takes several lines.
        static let cellWidth: CGFloat = 320
        /// Where an image will be, or could not be.
        static let placeholder = CGSize(width: 240, height: 120)

        /// The card of a merge request.
        static let cardInset: CGFloat = 14
        static let cardPadding: CGFloat = 15
        static let cardIcon: CGFloat = 14
        static let cardIconGap: CGFloat = 11
        static let cardLines: CGFloat = 8
        static let stateHeight: CGFloat = 24
        static let stateInset: CGFloat = 8
        /// The card of an agent that is on the ticket.
        static let agentHeight: CGFloat = 36.5
        static let agentInset: CGFloat = 9
        static let agentGap: CGFloat = 6
        /// Between the last agent and « Ticket + terminal ».
        static let besideTop: CGFloat = 12

        /// Under the avatar of a comment, its text.
        static let commentInset: CGFloat = 30
        static let commentGap: CGFloat = 9
        static let commentTop: CGFloat = 20
        static let firstCommentTop: CGFloat = 11

        /// In the title bar.
        static let backHeight: CGFloat = 28
        static let backInset: CGFloat = 12
        static let backRadius: CGFloat = 8
        static let backGap: CGFloat = 7
        static let actionWidth: CGFloat = 38
        /// What the full screen button and the space around the items take beside the buttons of a ticket.
        static let besideTitle: CGFloat = 112

        /// What an arrow key scrolls.
        static let arrowStep: CGFloat = 40

        /// A menu that changes a property, measured on board 09.
        static let menuWidth: CGFloat = 96
        static let menuHeight: CGFloat = 26
        static let menuInset: CGFloat = 11
        static let menuTrailing: CGFloat = 5

        /// Where a comment is written. No board shows it.
        static let commentField: CGFloat = 76
        static let fieldInset: CGFloat = 8
        /// What a text view puts at the left of its text.
        static let editorInset: CGFloat = 5
    }

    /// What makes a new ticket: its sheet, which no board shows, and its buttons, measured on boards 07, 08 and 10.
    enum NewTicket {
        static let width: CGFloat = 520
        static let description: CGFloat = 140
        /// In the title bar: « Nouveau ticket » of the tickets, « Ajouter un ticket » of a goal, and the `+` alone.
        static let button: CGFloat = 141
        static let goalButton: CGFloat = 138
        static let shortButton: CGFloat = 40
        static let icon: CGFloat = 11
        static let iconGap: CGFloat = 8
        /// What the title keeps beside the button, else the button is only its `+`.
        static let title: CGFloat = 200
        /// From the centre of the `+` of a group of the list to the end of its header.
        static let headerCentre: CGFloat = 23
        static let columnGap: CGFloat = 4
    }

    /// The sheet that merges. No board shows it.
    enum Merge {
        static let width: CGFloat = 520
        /// Above the buttons. With them, it holds in the smallest window.
        static let content: CGFloat = 340
        static let message: CGFloat = 96
        static let squashMessage: CGFloat = 52
        /// The words of each button, without what is around them.
        static let button: CGFloat = 76
    }

    /// The bar of a change, at the bottom of the tickets page. No board shows it.
    enum Change {
        static let inset: CGFloat = 16
        static let padding: CGFloat = 10
        /// More differences than this are only counted.
        static let lines = 6
    }

    /// The ticket beside its terminal, in points, measured on board 16. What it does not say is in `Page`.
    enum Panel {
        /// Of what shows it, wherever its button is.
        static let symbol = "rectangle.split.2x1"
        /// With the line at its left. In a small window, the panel shares the room with the terminal.
        static let width: CGFloat = 347.5
        static let minWidth: CGFloat = 200
        /// What « Masquer le ticket » takes of the header.
        static let hideButton: CGFloat = 174
        /// Between the status and that button.
        static let hideGap: CGFloat = 8
        static let inset: CGFloat = 20
        static let top: CGFloat = 19
        static let titleTop: CGFloat = 11
        static let factsTop: CGFloat = 11
        static let labelsTop: CGFloat = 11.5
        static let textTop: CGFloat = 11
        /// Above and under a line.
        static let lineTop: CGFloat = 17
        static let lineBottom: CGFloat = 22.5
        static let sectionGap: CGFloat = 16
        static let bottom: CGFloat = 24
        /// Lines of its text are 20.7 apart.
        static let lineSpacing: CGFloat = 3.8
    }

    /// What starts an agent on a ticket: the sheet, and the buttons of boards 09 and 16.
    enum LaunchAgent {
        static let width: CGFloat = 520
        static let message: CGFloat = 150
        /// The choice between this Mac and the cloud.
        static let places: CGFloat = 260
        /// With GitLab and Cursor.
        static let allPlaces: CGFloat = 390
        static let fieldRadius: CGFloat = 5
        static let icon: CGFloat = 14
        static let iconGap: CGFloat = 7
        /// From the top of the message to the bottom of its first line, where its label is.
        static let firstLine: CGFloat = 17
        /// Between the buttons of the ticket and this one.
        static let gap: CGFloat = 8
        /// What the button takes of the title bar, with its words and with its robot alone.
        static let button: CGFloat = 164
        static let shortButton: CGFloat = 48
        /// A narrower title of a ticket keeps the room of the words.
        static let title: CGFloat = 240
        /// The button beside the terminal.
        static let panelButton: CGFloat = 30
    }

    /// The sheet that chooses the ticket of a session.
    enum Picker {
        static let width: CGFloat = 460
        static let list: CGFloat = 260
        static let row: CGFloat = 30
        /// Holds `#` and seven digits.
        static let number: CGFloat = 62
        static let field: CGFloat = 32
    }

    /// The search over the window, in points. No board shows it open: it follows the panel of the spaces.
    enum Search {
        static let width: CGFloat = 560
        /// Between the top of the window's content and the panel, and left under it.
        static let top: CGFloat = 56
        static let margin: CGFloat = 20
        /// The row of the field, also in the panel of the spaces.
        static let field: CGFloat = 46
        static let header: CGFloat = 30
        static let row: CGFloat = 32
        static let inset: CGFloat = 6
        static let rowInset: CGFloat = 10
        /// The column of the icons, whose widths differ.
        static let icon: CGFloat = 20
        static let list: CGFloat = 420
        static let message: CGFloat = 78
    }

    /// The page of an epic or a milestone, in points, measured on board 10. What it does not say is in `Page`.
    enum Goal {
        static let top: CGFloat = 42
        /// Between the title, the line under it, the description, the card and the tickets.
        static let factsTop: CGFloat = 19
        static let textTop: CGFloat = 19
        static let cardTop: CGFloat = 22
        static let ticketsTop: CGFloat = 23
        static let ticketsBottom: CGFloat = 15
        static let textWidth: CGFloat = 680
        static let factGap: CGFloat = 22
        static let flagGap: CGFloat = 10

        /// The card of the progress: its title, its bar and what the colors mean.
        static let cardInset: CGFloat = 17
        static let cardPadding: CGFloat = 18
        static let cardTitle: CGFloat = 18
        static let bar: CGFloat = 6
        static let barGap: CGFloat = 3
        static let barTop: CGFloat = 13
        static let legendTop: CGFloat = 13
        static let legendGap: CGFloat = 10

        /// A ticket. Places are from the sides of the column.
        static let row: CGFloat = 43
        static let rowLine = color(0x24262B)
        static let priorityCentre: CGFloat = 24
        static let numberX: CGFloat = 44
        static let number: CGFloat = 11
        static let statusCentre: CGFloat = 110
        static let titleX: CGFloat = 130
        static let endGap: CGFloat = 12
        static let dateRight: CGFloat = 16.5
    }

    /// The merge requests, in points, measured on board 14. What it does not say is in `Page` and `Tickets`.
    enum Request {
        /// The bar above the page: its switch, and the number after it.
        static let bar: CGFloat = 44.5
        static let barInset: CGFloat = 16
        static let barGap: CGFloat = 14
        static let switchWidth: CGFloat = 149

        /// Above the state, and between the parts of the column.
        static let top: CGFloat = 26
        static let stateGap: CGFloat = 9
        static let branchTop: CGFloat = 12
        static let summaryTop: CGFloat = 26
        static let cardTop: CGFloat = 20
        static let checksTop: CGFloat = 19
        static let checkGap: CGFloat = 9
        static let filesTop: CGFloat = 26
        static let filesBottom: CGFloat = 8.5
        static let file: CGFloat = 40

        /// The card of the pipeline. Places are from its sides.
        static let cardHeader: CGFloat = 40.5
        static let cardFooter: CGFloat = 40.5
        static let cardTrailing: CGFloat = 18
        static let job: CGFloat = 32.5
        static let icon: CGFloat = 14
        static let jobIconCentre: CGFloat = 21.5
        static let jobNameX: CGFloat = 38.5
        static let stageWidth: CGFloat = 40
        static let durationWidth: CGFloat = 61
        static let jobTrailing: CGFloat = 14.5
        static let countLeading: CGFloat = 22
        static let countColumns = 3
        /// How many jobs show before the others are asked for.
        static let jobsShown = 3

        /// What is still missing: a ring, then its words.
        static let dot: CGFloat = 7
        static let dotLine: CGFloat = 1.5
        static let checkTextX: CGFloat = 16.5

        /// The least width of the title bar's text that shows the count of lines too.
        static let countedTitle: CGFloat = 320

        /// The ticket, beside the text.
        static let ticketTop: CGFloat = 20
        static let ticketGap: CGFloat = 8
        static let resumeTop: CGFloat = 16

        /// In the list, which no board shows.
        static let listIconCentre: CGFloat = 32
    }

    /// The conversation of a session, in points, measured on board 05.
    enum Conversation {
        /// Around the column. The first bubble starts 26.5 under the line of the header.
        static let margin: CGFloat = 54
        static let top: CGFloat = 26.5

        /// A message of the user, at the right, as wide as its text up to this share of the column.
        static let bubble = color(0x25292F)
        static let bubbleShare: CGFloat = 0.8
        static let bubbleSides: CGFloat = 17
        static let bubbleEnds: CGFloat = 16
        static let bubbleRadius: CGFloat = 12
        static let bubbleCorner: CGFloat = 3
        static let imagesTop: CGFloat = 4

        /// Between two blocks, above the line of the agent, and under it.
        static let blockGap: CGFloat = 19
        static let agentTop: CGFloat = 16.5
        static let textTop: CGFloat = 10
        static let agentLine: CGFloat = 19
        static let nameGap: CGFloat = 9
        static let timeGap: CGFloat = 9

        /// The card of some tools: its rows, the centre of their mark and the left side of their title.
        static let cardRadius: CGFloat = 10
        static let cardEnds: CGFloat = 5.5
        static let row: CGFloat = 34
        static let rowText: CGFloat = 13.5
        static let markCentre: CGFloat = 21.5
        static let mark: CGFloat = 14
        static let titleX: CGFloat = 38
        static let sideTrailing: CGFloat = 15
        static let spinner: CGFloat = 11
        static let spinnerLine: CGFloat = 1.6
        static let stopped: CGFloat = 8
        static let stoppedRadius: CGFloat = 2

        /// What a row opens: at most these many lines, then it scrolls.
        static let detailLines = 20
        static let detailLine: CGFloat = 16
        static let detailInset: CGFloat = 10
        static let detailBottom: CGFloat = 8

        static let buttonGap: CGFloat = 9
        /// The card of what waits for an answer.
        static let requestInset: CGFloat = 15
        static let requestGap: CGFloat = 10
        static let optionGap: CGFloat = 4
        static let optionMark: CGFloat = 14

        /// The field of the message: its bottom is 20 above the one of the window. It grows with its text up to these lines.
        static let field: CGFloat = 96
        static let fieldBottom: CGFloat = 20
        static let fieldInset: CGFloat = 15
        static let fieldTextTop: CGFloat = 16
        static let fieldLines = 8
        static let stopIcon: CGFloat = 9
        static let stopRadius: CGFloat = 2

        /// How many blocks are drawn, and how many more each time.
        static let blocks = 60
        /// What the button of the header takes of it.
        static let headerButton: CGFloat = 38
    }

    /// The files page, in points, measured on board 12. Places across the page are from the sides of its parts.
    enum Files {
        static let icon: CGFloat = 13
        static let branchBar: CGFloat = 52
        static let branchCentre: CGFloat = 26.5
        static let branchX: CGFloat = 43
        static let chipHeight: CGFloat = 24
        static let chipRadius: CGFloat = 5
        static let chipInset: CGFloat = 8
        static let chipTrailing: CGFloat = 20.5
        static let pathBar: CGFloat = 38
        static let pathCentre: CGFloat = 25
        static let pathX: CGFloat = 41.5
        static let copyCentre: CGFloat = 26

        /// The text: the middle of its first line is 28.5 under the bar of the path.
        static let line: CGFloat = 24.7
        static let codeTop: CGFloat = 28.5 - line / 2
        static let codeX: CGFloat = 62
        static let numberSize: CGFloat = 11
        /// Between the right side of a number and the text.
        static let numberGap: CGFloat = 18
        static let number = color(0x7E838C)
        static func ink(_ kind: TokenKind) -> Color {
            switch kind {
            case .keyword: color(0xC3A5F8)
            case .type: color(0x81D1C4)
            case .function: color(0x93BDF5)
            case .string: color(0xE1C192)
            case .number: color(0xF2B589)
            case .comment: number
            }
        }

        static let footer: CGFloat = 49
        static let checkCentre: CGFloat = 22
        static let footerX: CGFloat = 38
        static let footerGap: CGFloat = 20
        static let footerTrailing: CGFloat = 16

        /// The explorer, without the line at its left. Its title is in the middle of `headerContent`, and the middle
        /// of its first row is 62 from its top.
        static let explorer: CGFloat = 220
        static let headerContent: CGFloat = 55
        static let header: CGFloat = 62 - row / 2
        static let titleSize: CGFloat = 14
        static let titleX: CGFloat = 19
        static let magnifierCentre: CGFloat = 26
        static let row: CGFloat = 30
        static let rowGap: CGFloat = 4
        static let rowMargin: CGFloat = 9
        static let iconX: CGFloat = 10
        static let nameX: CGFloat = 32
        static let indent: CGFloat = 13
        static let markTrailing: CGFloat = 10
        static let dot: CGFloat = 6
        static let ignoredOpacity = 0.5
        static let selected = color(0x25292F)

        /// What the title keeps free in the title bar, for the full screen button.
        static let besideTitle: CGFloat = 110
    }

    /// The page of the changes, in points, measured on board 13. Places across the diff are from its left side.
    enum Changes {
        /// The list, or this share of a narrower page, never under its smallest width.
        static let list: CGFloat = 402
        static let listShare: CGFloat = 0.3466
        static let listMin: CGFloat = 220
        static let listFill = color(0x161719)
        /// Above the list and above the diff.
        static let bar: CGFloat = 46
        static let listBarFill = color(0x121315)
        static let switchInset: CGFloat = 11
        /// A row of the commits, with its two lines.
        static let commit: CGFloat = 46

        static let icon: CGFloat = 13
        static let iconCentre: CGFloat = 28.5
        static let pathX: CGFloat = 43.5
        static let countsGap: CGFloat = 17
        static let countGap: CGFloat = 9
        static let actionGap: CGFloat = 18
        static let separator: CGFloat = 16
        static let expandCentre: CGFloat = 27.5

        /// The rows of the diff.
        static let hunk: CGFloat = 30
        static let code: CGFloat = 25
        static let file: CGFloat = 46
        static let note: CGFloat = 30
        static let hunkFill = color(0x141B21)
        static let hunkInk = color(0x85ABD1)
        static let dotsCentre: CGFloat = 74
        static let headingX: CGFloat = 106
        /// The right sides of the two numbers, the middle of the sign, and where the code starts.
        static let oldRight: CGFloat = 57
        static let newRight: CGFloat = 90
        static let signCentre: CGFloat = 108
        static let codeX: CGFloat = 126.5
        /// Longer numbers push everything to the right.
        static let digits = 4
        static let changeBar: CGFloat = 2
        /// How much of the color of a selection is over the rows.
        static let selection: CGFloat = 0.6
        static let addedFill = color(0x152D20)
        static let addedBar = color(0x2C6F45)
        static let addedNumber = color(0x70AB75)
        static let removedFill = color(0x2E1C1F)
        static let removedBar = color(0x854650)
        static let removedNumber = color(0xC97C82)

        /// The guide, in place of the list.
        static let guideInset: CGFloat = 21
        static let guideTop: CGFloat = 17
        static let guideTitle: CGFloat = 18
        static let guideHeading: CGFloat = 13.5
        static let guideLogo: CGFloat = 16
        /// Between two lines of a text, and between a text and the heading after it.
        static let guideLeading: CGFloat = 2.5
        static let guideSection: CGFloat = 20
        /// What the guide points at, there and at the end of its line in the diff.
        static let point = color(0xEAB579)
        static let pointFill = color(0x292522)
        static let pointWidth: CGFloat = 40
        static let pointHeight: CGFloat = 21
        static let pointRadius: CGFloat = 5
        static let pointTextGap: CGFloat = 11
        static let pointDot: CGFloat = 6
        static let pointGap: CGFloat = 6
        static let pointTrailing: CGFloat = 19
        /// The notes: what opens one, left of the numbers of its line, and how far a click there counts.
        static let plusCentre: CGFloat = 14.5
        static let plus: CGFloat = 11
        static let plusInk = muted.opacity(0.6)
        static let noteZone: CGFloat = 29
        static let noteIcon: CGFloat = 12
        /// The card where a note is written, over the diff, and the list of all the notes.
        static let noteCard = CGSize(width: 440, height: 146)
        static let noteGap: CGFloat = 4
        static let notesList: CGFloat = 380
        static let notesListHeight: CGFloat = 420
        /// Under the diff: what gives the notes to the agent.
        static let continueBar: CGFloat = 38
        static let continueTrailing: CGFloat = 21
        /// The calculation of an example.
        static let exampleInset: CGFloat = 15
        static let exampleHeight: CGFloat = 54.5

        /// « Modifications » in the header of a session, with its words and with its icon alone, and what the title
        /// keeps beside the words.
        static let button: CGFloat = 132 + itemGap
        static let shortButton: CGFloat = 48 + itemGap
        static let title: CGFloat = 200
        /// Between an item of the title bar and the next one.
        static let itemGap: CGFloat = 8
        /// « Voir le diff » in the title bar of the files page.
        static let diffButton: CGFloat = 122

        /// The title bar of the page: what the full screen button and the space around the items take.
        static let besideTitle: CGFloat = 110 + itemGap
        static let branchGap: CGFloat = 9

        /// Whether a file was read, at the end of its row.
        static let markSlot: CGFloat = 16
        static let markIcon: CGFloat = 10

        /// The bar of the review, under the whole page and its line. It is lighter at the left.
        static let reviewBar: CGFloat = 56
        static let reviewFill = LinearGradient(
            colors: [color(0x252628), rail], startPoint: .leading, endPoint: UnitPoint(x: 0.57, y: 0.5))
        static let reviewLeading: CGFloat = 24
        static let reviewTrailing: CGFloat = 20
        /// One segment of the progress for each file, and the most that all of them take.
        static let segment: CGFloat = 42
        static let segments: CGFloat = 177
        static let segmentHeight: CGFloat = 5
        static let segmentFill = color(0x3D4046)
        static let progressGap: CGFloat = 12.5
        static let progressSize: CGFloat = 12.5
        /// Around « 1 / 2 », and the arrows beside their words.
        static let counterGap: CGFloat = 19
        static let arrow: CGFloat = 11.5
        static let arrowGap: CGFloat = 11
        /// Before the separator of the main button, and after it.
        static let beforeRead: CGFloat = 23
        static let afterRead: CGFloat = 13
        /// « Relu et suivant », which keeps its width when it only says « Relu ».
        static let readHeight: CGFloat = 31
        static let readWidth: CGFloat = 160
        static let readInset: CGFloat = 13
        static let checkGap: CGFloat = 9
        /// The letter of a key, in its box.
        static let keyWidth: CGFloat = 17.5
        static let keyHeight: CGFloat = 18.5
        static let keyRadius: CGFloat = 4
        static let keySize: CGFloat = 10.5
        static let keyGap: CGFloat = 8
        /// The border of the box on the main button, over its light color.
        static let keyEdgeOnMain = surface.opacity(0.2)
    }

    /// The color of a label, as GitLab writes it: `#RRGGBB`.
    static func label(_ text: String) -> Color { UInt32(text.dropFirst(), radix: 16).map(color) ?? muted }

    /// Between the terminal and the edges of its area, measured on board 04: the text starts 21 from the edge, and
    /// 20 under the line.
    static let terminalInsets = NSEdgeInsets(top: 20, left: 21, bottom: 10, right: 21)

    static let sidebarWidth: CGFloat = 264
    /// The ones that the settings offer. The edge of the sidebar stops at the first and at the last.
    static let sidebarWidths: [CGFloat] = [200, 232, sidebarWidth, 300, 340, 380]
    static let iconSize: CGFloat = 14
    /// Puts the title of a sidebar section 20 from the edge of the window.
    static let sectionInset: CGFloat = 6

    private static func color(_ hex: UInt32) -> Color {
        func part(_ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) / 255 }
        return Color(.sRGB, red: part(16), green: part(8), blue: part(0))
    }
}
