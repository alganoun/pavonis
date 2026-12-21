import AppKit
import CoreText
import SwiftUI
import Testing

@testable import HerdrCore
@testable import Pavonis

@MainActor
@Suite struct TypefaceTests {
    @Test func theTextIsInGeistInTheThreeWeightsOfTheBoards() {
        #expect(Typeface.nsText(13).fontName == "Geist-Regular")
        for (weight, name) in [
            (Font.Weight.regular, "Geist-Regular"), (.medium, "Geist-Medium"), (.semibold, "Geist-SemiBold"),
        ] {
            #expect(Typeface.textName(weight) == name)
            #expect(NSFont(name: name, size: 13)?.fontName == name, "\(name) is found")
        }
    }

    @Test func theTerminalIsInJetBrainsMonoWithItsBoldAndItalic() {
        let font = Typeface.nsCode(13)
        #expect(font.fontName == "JetBrainsMonoNL-Regular" && font.pointSize == 13)
        let manager = NSFontManager.shared
        #expect(manager.convert(font, toHaveTrait: .boldFontMask).fontName == "JetBrainsMonoNL-Bold")
        #expect(manager.convert(font, toHaveTrait: .italicFontMask).fontName == "JetBrainsMonoNL-Italic")
        let both = manager.convert(manager.convert(font, toHaveTrait: .boldFontMask), toHaveTrait: .italicFontMask)
        #expect(both.fontName == "JetBrainsMonoNL-BoldItalic")
    }

    /// A program draws its text on a grid: a letter that is wider than a cell, or from another font, breaks it.
    @Test func everyCharacterOfTheTerminalTakesOneCell() {
        let font = Typeface.nsCode(Theme.TextSize.terminal)
        func advance(_ character: Character) -> CGFloat? {
            var glyph = CGGlyph()
            let units = Array(String(character).utf16)
            guard CTFontGetGlyphsForCharacters(font, units, &glyph, units.count) else { return nil }
            var size = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &size, 1)
            return size.width
        }
        let cell = advance("M")
        #expect(cell != nil && cell! > 0)
        let characters =
            (0x20...0x7E).compactMap(UnicodeScalar.init).map(Character.init)
            + Array("éèêàçùœ€«»─│┌┘├┼")
        for character in characters {
            #expect(advance(character) == cell, "\(character)")
        }
    }
}

@Suite struct CoreLineTests {
    @Test func theOwnCoreIsNamedByItsVersion() {
        #expect(About.coreLine(link: .online(version: "0.1.23"), session: "pavonis") == "Herdr Core 0.1.23")
    }

    @Test func anotherCoreIsNamedByItsSessionToo() {
        #expect(About.coreLine(link: .online(version: "0.1.23"), session: "essai") == "Herdr Core 0.1.23 · essai")
    }

    @Test func theOtherStatesSayWhatHappens() {
        #expect(About.coreLine(link: .connecting, session: "pavonis") == "Connexion à Herdr Core…")
        #expect(About.coreLine(link: .starting, session: "pavonis") == "Démarrage de Herdr Core…")
        let cannot = About.coreLine(link: .cannotStart("no binary"), session: "pavonis")
        #expect(cannot == "Herdr Core ne démarre pas, nouvel essai… no binary")
        let offline = About.coreLine(link: .offline("refused"), session: "pavonis")
        #expect(offline == "Hors ligne, nouvel essai… refused")
    }
}
