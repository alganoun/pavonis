import SwiftUI

/// The settings of the look. Each one applies at once: there is nothing to save.
struct AppearancePage: View {
    let model: AppModel
    let sidebar: SidebarState

    var body: some View {
        @Bindable var appearance = model.appearance
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(AppearanceTexts.title)
                    .font(Typeface.text(Theme.TextSize.section, .semibold))
                    .frame(height: Theme.Settings.titleLine)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Theme.Settings.cardGap) {
                    ForEach(Appearance.Accent.allCases, id: \.self) { accent in
                        AccentCard(accent: accent, isChosen: appearance.accent == accent) { appearance.accent = accent }
                    }
                }
                .padding(.top, Theme.Settings.cardsTop)
                .padding(.bottom, Theme.Settings.rowsGap)
                SettingRow(AppearanceTexts.accent) {
                    HStack(spacing: Theme.Settings.dotGap) {
                        Circle().fill(Theme.accent(appearance.accent))
                            .frame(width: Theme.Settings.dot, height: Theme.Settings.dot)
                            .accessibilityHidden(true)
                        Text(verbatim: "#" + String(Theme.accentHex(appearance.accent), radix: 16))
                            .font(Typeface.code(Theme.TextSize.label))
                            .foregroundStyle(Theme.muted)
                    }
                }
                SettingRow(AppearanceTexts.interfaceFont) {
                    SettingMenu(name: AppearanceTexts.interfaceFont, value: appearance.textFont.words) {
                        Picker(AppearanceTexts.font, selection: $appearance.textFont) {
                            ForEach(Appearance.TextFont.allCases, id: \.self) { Text($0.words) }
                        }
                    }
                }
                SettingRow(AppearanceTexts.terminalFont) {
                    SettingMenu(
                        name: AppearanceTexts.terminalFont,
                        value:
                            "\(appearance.terminalFont.face.words) · \(AppearanceTexts.pixels(Int(appearance.terminalFont.size)))",
                        isCode: true
                    ) {
                        Picker(AppearanceTexts.font, selection: $appearance.terminalFont.face) {
                            ForEach(TerminalFont.Face.allCases, id: \.self) { Text($0.words) }
                        }
                        Picker(AppearanceTexts.size, selection: $appearance.terminalFont.size) {
                            ForEach(TerminalFont.sizes, id: \.self) { Text(AppearanceTexts.pixels(Int($0))) }
                        }
                    }
                }
                SettingRow(AppearanceTexts.sidebarWidth) {
                    let width = sidebar.width.rounded()
                    SettingMenu(name: AppearanceTexts.sidebarWidth, value: AppearanceTexts.pixels(Int(width))) {
                        Picker(AppearanceTexts.width, selection: Binding(get: { width }, set: { sidebar.setWidth($0) }))
                        {
                            ForEach(Theme.sidebarWidths, id: \.self) { Text(AppearanceTexts.pixels(Int($0))) }
                        }
                    }
                }
                SettingToggle(name: AppearanceTexts.showsProgram, isOn: $appearance.showsProgram)
                SettingToggle(name: AppearanceTexts.showsIdleSubagents, isOn: $appearance.showsIdleSubagents)
                if let updates = model.updates {
                    @Bindable var updates = updates
                    SettingToggle(name: AppearanceTexts.checksForUpdatesEachDay, isOn: $updates.checksEachDay)
                }
            }
            .font(Typeface.text(Theme.TextSize.body))
            .frame(maxWidth: Theme.Settings.column)
            .padding(.horizontal, Theme.Settings.margin)
            .padding(.top, Theme.Settings.top)
            .padding(.bottom, Theme.Page.bottom)
            .frame(maxWidth: .infinity)
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .background { PageKeys(takesOnlyBack: true) { _ in model.closeSettings() } }
    }
}

extension Appearance.Accent {
    var words: String {
        switch self {
        case .pierre: AppearanceTexts.stone
        case .iris: AppearanceTexts.iris
        case .sauge: AppearanceTexts.sage
        }
    }
}

extension Appearance.TextFont {
    var words: String {
        switch self {
        case .geist: "Geist"
        case .system: "San Francisco"
        }
    }
}

extension TerminalFont.Face {
    var words: String {
        switch self {
        case .jetBrainsMono: "JetBrains Mono"
        case .sfMono: "SF Mono"
        case .menlo: "Menlo"
        }
    }
}

/// An accent, on a small window.
private struct AccentCard: View {
    let accent: Appearance.Accent
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: Theme.Settings.nameTop) {
                Canvas { context, size in draw(in: context, size) }
                    .frame(height: Theme.Settings.card)
                    .overlay { shape.strokeBorder(isChosen ? Theme.accent(accent) : Theme.border) }
                HStack(spacing: 0) {
                    Text(accent.words)
                    Spacer(minLength: 0)
                    if isChosen {
                        Image(systemName: "checkmark").font(.system(size: Theme.TextSize.label, weight: .medium))
                    }
                }
                .frame(height: Theme.Settings.name)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accent.words)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func draw(in context: GraphicsContext, _ size: CGSize) {
        typealias Card = Theme.Settings
        func fill(_ rect: CGRect, _ radius: CGFloat, _ color: Color) {
            context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
        }
        let rail = CGRect(
            x: Card.inset, y: Card.inset, width: (size.width - 2 * Card.inset) * Card.railShare,
            height: size.height - 2 * Card.inset)
        fill(rail, Card.railRadius, Theme.rail)
        let room = rail.width - 2 * Card.inset
        for row in 0..<5 {
            let isChosen = row == Card.chosen
            fill(
                CGRect(
                    x: rail.minX + Card.inset, y: Card.rowsTop + CGFloat(row) * Card.rowStep,
                    width: room * (isChosen ? Card.chosenWidth : Card.rowWidth), height: Card.rowHeight),
                Card.barRadius, isChosen ? Theme.accent(accent) : Theme.border)
        }
        let left = rail.maxX + Card.linesLeading
        for (line, width) in Card.lineWidths.enumerated() {
            fill(
                CGRect(
                    x: left, y: Card.linesTop + CGFloat(line) * Card.lineStep,
                    width: (size.width - Card.inset - left) * width, height: Card.lineHeight),
                Card.barRadius, line == Card.chosen ? Theme.accent(accent) : Theme.border)
        }
    }
}

/// The name of a setting, and its value at the right.
private struct SettingRow<Value: View>: View {
    let name: String
    @ViewBuilder let value: Value

    init(_ name: String, @ViewBuilder value: () -> Value) { (self.name, self.value) = (name, value()) }

    var body: some View {
        HStack(spacing: Theme.Space.x3) {
            Text(name).accessibilityHidden(true)
            Spacer(minLength: 0)
            value
        }
        .lineLimit(1)
        .frame(height: Theme.Settings.row)
        .overlay(alignment: .bottom) { Theme.border.frame(height: Theme.Bar.line) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

private struct SettingToggle: View {
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        SettingRow(name) { Toggle(name, isOn: $isOn).toggleStyle(SettingSwitch()).accessibilityLabel(name) }
    }
}

/// The value of a setting, which opens the others.
private struct SettingMenu<Items: View>: View {
    let name: String
    let value: String
    var isCode = false
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items.pickerStyle(.inline)
        } label: {
            HStack(spacing: Theme.Settings.chevronGap) {
                Text(value).font(isCode ? Typeface.code(Theme.TextSize.label) : Typeface.text(Theme.TextSize.body))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: Theme.TextSize.secondary - 2, weight: .medium))
            }
            .foregroundStyle(Theme.muted)
            .frame(height: Theme.Page.menuHeight)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }
}

/// A switch in the accent: that of macOS has the colors of the system.
private struct SettingSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            let edge = (Theme.Settings.toggle.height - Theme.Settings.knob) / 2
            Capsule()
                .fill(configuration.isOn ? Theme.accent : Theme.Settings.toggleOff)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? Theme.surface : Theme.muted)
                        .frame(width: Theme.Settings.knob, height: Theme.Settings.knob)
                        .padding(.horizontal, edge)
                }
                .frame(width: Theme.Settings.toggle.width, height: Theme.Settings.toggle.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

/// « Réglages / Apparence », in place of the title of the session.
struct AppearanceTitle: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: "gearshape")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text(AppearanceTexts.settings).fixedSize()
            Text(AppearanceTexts.pageAfterSettings).foregroundStyle(Theme.muted)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        .accessibilityElement(children: .combine)
    }
}
