import Foundation

enum MuseumSource: String, Codable, Sendable {
    case harvard
    case cleveland
    case tretyakov

    var displayName: String {
        switch self {
        case .harvard: "Harvard Art Museums"
        case .cleveland: "Cleveland Museum of Art"
        case .tretyakov: "Третьяковская галерея"
        }
    }
}

struct Artwork: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let source: MuseumSource
    let originalTitle: String
    let originalArtist: String?
    let originalDescription: String
    var creationDate: String?
    let museumName: String?
    let city: String?
    let country: String?
    let imageBase: URL
    let sourceURL: URL
    let imageRights: String
    let credit: String?
    let retrievedAt: Date

    var hasExpired: Bool {
        source == .harvard && Date.now.timeIntervalSince(retrievedAt) >= 14 * 24 * 60 * 60
    }

    var title: String { translation?.title ?? originalTitle }
    var annotation: String { translation?.annotation ?? originalDescription }
    var needsTitleTranslation: Bool {
        source != .tretyakov || Self.isLatinText(originalTitle)
    }

    var needsAnnotationTranslation: Bool {
        !originalDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (source != .tretyakov || Self.isLatinText(originalDescription))
    }

    var needsRussianTranslation: Bool {
        translation == nil && (needsTitleTranslation || needsAnnotationTranslation)
    }

    // Some catalog titles and older saved Wikidata records use English.
    private static func isLatinText(_ text: String) -> Bool {
        text.range(of: #"[A-Za-z]"#, options: .regularExpression) != nil
            && text.range(of: #"\p{Cyrillic}"#, options: .regularExpression) == nil
    }

    var translation: ArtworkTranslation?
    var largeImageURL: URL?
    var reproductionURL: URL?
    var genre: String?

    var author: String {
        guard let originalArtist else { return String(localized: "Неизвестный автор") }
        return Self.artistNames[originalArtist] ?? originalArtist
    }

    var displayDate: String? {
        creationDate?.replacingOccurrences(
            of: #"(?i)^\s*(?:approximately|approx|circa|ca|c)(?=[.\s\d−-])\.?\s*"#,
            with: "",
            options: .regularExpression
        )
    }

    func imageURL(width: Int) -> URL {
        if source != .harvard { return width > 960 ? (largeImageURL ?? imageBase) : imageBase }
        return imageBase.appending(path: "full").appending(path: "\(width),")
            .appending(path: "0").appending(path: "default.jpg")
    }

    func fallbackImageURL(width: Int) -> URL? {
        guard source != .harvard, let largeImageURL, largeImageURL != imageBase else { return nil }
        return width > 960 ? imageBase : largeImageURL
    }

    private static let artistNames = [
        "Claude Monet": "Клод Моне", "Vincent van Gogh": "Винсент ван Гог",
        "Georges Seurat": "Жорж Сёра", "Gustave Caillebotte": "Гюстав Кайботт",
        "Camille Pissarro": "Камиль Писсарро", "Edgar Degas": "Эдгар Дега",
        "Paul Cézanne": "Поль Сезанн", "Édouard Manet": "Эдуар Мане",
        "Pierre-Auguste Renoir": "Пьер Огюст Ренуар", "Mary Cassatt": "Мэри Кэссетт",
        "Henri de Toulouse-Lautrec": "Анри де Тулуз-Лотрек", "Paul Gauguin": "Поль Гоген"
    ]
}

struct ArtworkTranslation: Codable, Hashable, Sendable {
    static let currentVersion = 2
    let title: String
    let annotation: String
    let sourceTitle: String
    let sourceAnnotation: String
    let sourceLanguage: String
    let targetLanguage: String
    let version: Int

    func matches(_ artwork: Artwork) -> Bool {
        version == Self.currentVersion && sourceTitle == artwork.originalTitle
            && sourceAnnotation == artwork.originalDescription
            && sourceLanguage == "en" && targetLanguage == "ru"
    }
}

struct ArtworkPage: Sendable {
    let artworks: [Artwork]
    let nextPage: Int?
    let restrictedIDs: Set<String>
}

protocol MuseumAPIProvider: Sendable {
    func page(_ number: Int) async throws -> ArtworkPage
}

struct GallerySnapshot: Sendable {
    var artworks: [Artwork]
    var favorites: [Artwork]
    var favoriteFolders: [FavoriteFolder]
    var currentID: String?
    var nextPage: Int?
}

struct FavoriteFolder: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let emoji: String
    var artworkIDs: Set<String>

    static func == (lhs: FavoriteFolder, rhs: FavoriteFolder) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

@MainActor
protocol ArtworkRepository {
    func restore() throws -> GallerySnapshot
    func load(page: Int, knownIDs: Set<String>) async throws -> ArtworkPage
    func savePosition(_ id: String) throws
    func setFavorite(_ artwork: Artwork, saved: Bool) throws
    func createFavoriteFolder(name: String, emoji: String) throws -> FavoriteFolder
    func addFavorite(_ artwork: Artwork, to folder: FavoriteFolder) throws
    func removeFavorite(_ artwork: Artwork, from folder: FavoriteFolder) throws
    func saveTranslation(_ translation: ArtworkTranslation, for id: String) throws
    func saveCreationDate(_ date: String, for id: String) throws
}
