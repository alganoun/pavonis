/// The boxes and the images of a formatted text.
enum MarkdownTexts {
    static var check: String { translated(french: "Cocher", english: "Check") }
    static var uncheck: String { translated(french: "Décocher", english: "Uncheck") }
    static var done: String { translated(french: "Fait", english: "Done") }
    static var toDo: String { translated(french: "À faire", english: "To do") }
    static var image: String { translated(french: "Image", english: "Image") }
    static var unreadableImage: String { translated(french: "Image illisible", english: "Image cannot be read") }
}
