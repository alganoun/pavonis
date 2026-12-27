import Files
import Foundation

/// Where a link of the text of an agent leads.
enum ConversationLink: Equatable {
    /// An address of the web.
    case web(URL)
    /// A file that exists, by its path. It may be outside the session.
    case file(String)

    /// Given to the Markdown as the project, so that what leads there is not on the web: a name under `.invalid` is
    /// never one.
    static let project = URL(string: "https://pavonis.invalid") ?? URL(filePath: "/")

    /// Nil when it leads to nothing that can be opened, such as `#12`. `root` is the top of the files of the session.
    init?(_ url: URL, root: String?) {
        guard url.host() == Self.project.host() else {
            guard url.isWebPage else { return nil }
            self = .web(url)
            return
        }
        guard let root else { return nil }
        var path = url.path(percentEncoded: false)
        // A relative link is read as from a file at the top of the project.
        if let relative = path.firstMatch(of: /^\/-\/blob\/HEAD\//) {
            path = root + "/" + path[relative.range.upperBound...]
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue else {
            return nil
        }
        self = .file(FolderEvents.realPath(path))
    }
}
