import Foundation

enum ActiveSheet: String, Identifiable {
    case newCategory
    case newDocument
    case move
    case commitPush
    case linkCheck
    case featuredDocuments

    var id: String { rawValue }
}
