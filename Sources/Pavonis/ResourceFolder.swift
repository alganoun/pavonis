import Foundation

/// The folders of files that come with the app: its fonts and the logos of the agents.
enum ResourceFolder {
    private final class Anchor {}

    /// Nil when the folder is not there. `Bundle.module` stops the program then, and it does not look in Contents/Resources.
    static func named(_ name: String) -> URL? {
        let main = Bundle.main
        let own = Bundle(for: Anchor.self).bundleURL
        let places = [main.resourceURL, main.bundleURL, own.deletingLastPathComponent(), own]
        for case let place? in places {
            guard let bundle = Bundle(url: place.appending(path: "Pavonis_Pavonis.bundle")) else { continue }
            if let folder = bundle.resourceURL?.appending(path: name),
                FileManager.default.fileExists(atPath: folder.path)
            {
                return folder
            }
        }
        return nil
    }
}
