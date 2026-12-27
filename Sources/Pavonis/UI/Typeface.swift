import AppKit
import CoreText
import SwiftUI

/// The fonts of Pavonis: Geist for the text unless the user prefers the one of macOS, JetBrains Mono for what is code, and
/// the one that the user chose for the terminal. The only place that names them.
/// Sizes are fixed, as in the boards.
enum Typeface {
    @MainActor private static var usesGeist: Bool { Appearance.shared.textFont == .geist && isInstalled }

    @MainActor static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        usesGeist ? .custom(textName(weight), fixedSize: size) : .system(size: size, weight: weight)
    }

    /// Geist has no italic of its own, so it is slanted.
    @MainActor static func italic(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard usesGeist else { return .system(size: size, weight: weight).italic() }
        var slant = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        return Font(CTFontCreateWithName(textName(weight) as CFString, size, &slant))
    }

    static func code(_ size: CGFloat) -> Font {
        isInstalled ? .custom(codeName, fixedSize: size) : .system(size: size, design: .monospaced)
    }

    @MainActor static func nsText(_ size: CGFloat, isMedium: Bool = false) -> NSFont {
        guard usesGeist, let font = NSFont(name: textName(isMedium ? .medium : .regular), size: size) else {
            return .systemFont(ofSize: size, weight: isMedium ? .medium : .regular)
        }
        return font
    }

    /// Its bold and italic are found by name, as the terminal asks the font manager for them.
    static func nsCode(_ size: CGFloat) -> NSFont {
        guard isInstalled, let font = NSFont(name: codeName, size: size) else {
            return .monospacedSystemFont(ofSize: size, weight: .regular)
        }
        return font
    }

    static func terminal(_ face: TerminalFont.Face, _ size: CGFloat) -> NSFont {
        switch face {
        case .jetBrainsMono: nsCode(size)
        case .sfMono: .monospacedSystemFont(ofSize: size, weight: .regular)
        case .menlo: NSFont(name: "Menlo-Regular", size: size) ?? nsCode(size)
        }
    }

    /// The named instances of the one variable file of Geist.
    static func textName(_ weight: Font.Weight) -> String {
        switch weight {
        case .medium: "Geist-Medium"
        case .semibold: "Geist-SemiBold"
        default: "Geist-Regular"
        }
    }

    static let codeName = "JetBrainsMonoNL-Regular"

    /// Registers the files for this process, once. Without them the system fonts do the work.
    private static let isInstalled: Bool = {
        guard let folder = fontsFolder() else {
            NSLog("Pavonis: fonts not found, using the system fonts")
            return false
        }
        let files = ["Geist", "JetBrains Mono"].flatMap {
            (try? FileManager.default.contentsOfDirectory(
                at: folder.appending(path: $0), includingPropertiesForKeys: nil))
                ?? []
        }.filter { $0.pathExtension == "ttf" }
        var failed = files.isEmpty
        for file in files {
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(file as CFURL, .process, &error) {
                // Already registered counts as installed.
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
                if code != CTFontManagerError.alreadyRegistered.rawValue { failed = true }
            }
        }
        if failed { NSLog("Pavonis: fonts could not be registered, using the system fonts") }
        return !failed
    }()

    private final class Anchor {}

    /// `Bundle.module` stops the program when its bundle is not there, and it is not in Contents/Resources.
    private static func fontsFolder() -> URL? {
        let main = Bundle.main
        let own = Bundle(for: Anchor.self).bundleURL
        let places = [main.resourceURL, main.bundleURL, own.deletingLastPathComponent(), own]
        for case let place? in places {
            let resources = place.appending(path: "Pavonis_Pavonis.bundle")
            guard let bundle = Bundle(url: resources) else { continue }
            if let folder = bundle.resourceURL?.appending(path: "Fonts"),
                FileManager.default.fileExists(atPath: folder.path)
            {
                return folder
            }
        }
        return nil
    }
}
