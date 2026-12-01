import Foundation
import SwiftData

@Model
final class StoredArtwork {
    @Attribute(.unique) var id: String
    var payload: Data
    var order: Int?
    var savedAt: Date?
    // Retained for compatibility with existing SwiftData stores.
    var viewedAt: Date?

    init(id: String, payload: Data, order: Int? = nil) {
        self.id = id
        self.payload = payload
        self.order = order
    }
}

@Model
final class StoredGallery {
    @Attribute(.unique) var key: String = "gallery"
    var currentID: String?
    var nextPage: Int? = 1

    init() {}
}

@Model
final class StoredFavoriteFolder {
    @Attribute(.unique) var id: String
    var name: String
    var emoji: String
    var createdAt: Date

    init(id: String = UUID().uuidString, name: String, emoji: String, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.createdAt = createdAt
    }
}

@Model
final class StoredFavoriteFolderArtwork {
    @Attribute(.unique) var id: String
    var folderID: String
    var artworkID: String

    init(folderID: String, artworkID: String) {
        self.id = "\(folderID)|\(artworkID)"
        self.folderID = folderID
        self.artworkID = artworkID
    }
}

@MainActor
final class GalleryStore: ArtworkRepository {
    private let context: ModelContext
    private let provider: any MuseumAPIProvider
    private let source: MuseumSource
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(container: ModelContainer, provider: any MuseumAPIProvider, source: MuseumSource = .cleveland) {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.provider = provider
        self.source = source
    }

    func restore() throws -> GallerySnapshot {
        try migrateTretyakovFeed()
        let state = try storedState()
        let rows = try context.fetch(FetchDescriptor<StoredArtwork>())
        let decoded = rows.compactMap { row in decode(row).map { (row, $0) } }
        let expired = decoded.filter { $0.1.hasExpired }
        if !expired.isEmpty {
            try transaction {
                for (row, _) in expired { context.delete(row) }
                if source == .harvard { state?.nextPage = 1 }
            }
        }
        let available = decoded.filter { !$0.1.hasExpired }
        let folderRows = try context.fetch(FetchDescriptor<StoredFavoriteFolder>(
            sortBy: [SortDescriptor(\StoredFavoriteFolder.createdAt)]
        ))
        let favoriteIDs = Set(available.filter { $0.0.savedAt != nil }.map { $0.1.id })
        let membershipRows = try context.fetch(FetchDescriptor<StoredFavoriteFolderArtwork>())
        let staleMemberships = membershipRows.filter { !favoriteIDs.contains($0.artworkID) }
        if !staleMemberships.isEmpty {
            try transaction {
                for membership in staleMemberships { context.delete(membership) }
            }
        }
        let memberships = membershipRows.filter { favoriteIDs.contains($0.artworkID) }
        let artworkIDsByFolder = Dictionary(grouping: memberships, by: \.folderID)
            .mapValues { Set($0.map(\.artworkID)) }
        let folders = folderRows.map {
            FavoriteFolder(id: $0.id, name: $0.name, emoji: $0.emoji,
                           artworkIDs: artworkIDsByFolder[$0.id, default: []])
        }
        let gallery = available.filter { $0.0.order != nil && $0.1.source == source }
            .sorted { ($0.0.order ?? 0) < ($1.0.order ?? 0) }.map { $0.1 }
        let restartCleveland = source == .cleveland && state?.nextPage == nil
            && gallery.count <= 3
        return GallerySnapshot(
            artworks: gallery,
            favorites: available.filter { $0.0.savedAt != nil }
                .sorted { ($0.0.savedAt ?? .distantPast) > ($1.0.savedAt ?? .distantPast) }.map { $0.1 },
            favoriteFolders: folders,
            currentID: state?.currentID, nextPage: state == nil || restartCleveland || (source == .harvard && !available.contains { $0.1.source == .harvard && $0.0.order != nil }) ? 1 : state?.nextPage
        )
    }

    func load(page: Int, knownIDs: Set<String>) async throws -> ArtworkPage {
        let result = try await provider.page(page)
        try Task.checkCancellation()
        var seen = knownIDs
        let rows = try context.fetch(FetchDescriptor<StoredArtwork>())
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        var order = (rows.compactMap(\.order).max() ?? -1) + 1
        var additions: [Artwork] = []
        try transaction {
            for id in result.restrictedIDs {
                if let row = byID[id] { context.delete(row) }
                try deleteFolderMemberships(for: id)
            }
            for var artwork in result.artworks where !result.restrictedIDs.contains(artwork.id) {
                let existing = byID[artwork.id]
                guard !seen.contains(artwork.id) else { continue }
                if let existing, let stored = decode(existing) {
                    if let translation = stored.translation, translation.matches(artwork) {
                        artwork.translation = translation
                    }
                    if artwork.source == .tretyakov {
                        artwork.creationDate = stored.creationDate ?? artwork.creationDate
                    }
                }
                if let existing {
                    existing.payload = try encoder.encode(artwork)
                }
                seen.insert(artwork.id)
                if let existing {
                    existing.order = order
                } else {
                    context.insert(StoredArtwork(id: artwork.id, payload: try encoder.encode(artwork), order: order))
                }
                order += 1
                additions.append(artwork)
            }
            try state().nextPage = result.nextPage
        }
        return ArtworkPage(artworks: additions, nextPage: result.nextPage, restrictedIDs: result.restrictedIDs)
    }

    func savePosition(_ id: String) throws {
        try transaction {
            try state().currentID = id
        }
    }

    func setFavorite(_ artwork: Artwork, saved: Bool) throws {
        try transaction {
            if let row = try row(artwork.id) {
                row.savedAt = saved ? .now : nil
                if !saved { try deleteFolderMemberships(for: artwork.id) }
            } else if saved {
                let row = StoredArtwork(id: artwork.id, payload: try encoder.encode(artwork))
                row.savedAt = .now
                context.insert(row)
            }
        }
    }

    func createFavoriteFolder(name: String, emoji: String) throws -> FavoriteFolder {
        let folder = StoredFavoriteFolder(name: name, emoji: emoji)
        try transaction {
            context.insert(folder)
        }
        return FavoriteFolder(id: folder.id, name: folder.name, emoji: folder.emoji, artworkIDs: [])
    }

    func addFavorite(_ artwork: Artwork, to folder: FavoriteFolder) throws {
        guard try row(artwork.id)?.savedAt != nil else { return }
        let membershipID = "\(folder.id)|\(artwork.id)"
        let descriptor = FetchDescriptor<StoredFavoriteFolderArtwork>(predicate: #Predicate { $0.id == membershipID })
        guard try context.fetch(descriptor).isEmpty else { return }
        let membership = StoredFavoriteFolderArtwork(folderID: folder.id, artworkID: artwork.id)
        try transaction {
            context.insert(membership)
        }
    }

    func removeFavorite(_ artwork: Artwork, from folder: FavoriteFolder) throws {
        let membershipID = "\(folder.id)|\(artwork.id)"
        let descriptor = FetchDescriptor<StoredFavoriteFolderArtwork>(predicate: #Predicate { $0.id == membershipID })
        guard let membership = try context.fetch(descriptor).first else { return }
        try transaction {
            context.delete(membership)
        }
    }

    func saveTranslation(_ translation: ArtworkTranslation, for id: String) throws {
        guard let row = try row(id), var artwork = decode(row), translation.matches(artwork) else { return }
        try transaction {
            artwork.translation = translation
            row.payload = try encoder.encode(artwork)
        }
    }

    func saveCreationDate(_ date: String, for id: String) throws {
        guard let row = try row(id), var artwork = decode(row), artwork.creationDate != date else { return }
        try transaction {
            artwork.creationDate = date
            row.payload = try encoder.encode(artwork)
        }
    }

    private func decode(_ row: StoredArtwork) -> Artwork? {
        guard var artwork = try? decoder.decode(Artwork.self, from: row.payload) else { return nil }
        if artwork.translation?.matches(artwork) == false { artwork.translation = nil }
        return artwork
    }

    private func row(_ id: String) throws -> StoredArtwork? {
        var descriptor = FetchDescriptor<StoredArtwork>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func deleteFolderMemberships(for artworkID: String) throws {
        let memberships = try context.fetch(FetchDescriptor<StoredFavoriteFolderArtwork>(
            predicate: #Predicate { $0.artworkID == artworkID }
        ))
        for membership in memberships { context.delete(membership) }
    }

    private func migrateTretyakovFeed() throws {
        guard source == .tretyakov, try storedState() == nil else { return }
        if let catalog = try storedState(for: "gallery.tretyakov.catalog") {
            try transaction {
                catalog.key = stateKey
                // Resume at the same catalog offset using pages of two.
                catalog.nextPage = catalog.nextPage.map { ($0 - 1) * 18 / TretyakovCollection.pageSize + 1 }
            }
            return
        }

        guard let legacy = try storedState(for: "gallery.tretyakov") else { return }

        // The Wikidata cursor is incompatible with the museum catalog. Keep saved artwork and folder membership.
        let prefix = "tretyakov:"
        let rows = try context.fetch(FetchDescriptor<StoredArtwork>(
            predicate: #Predicate { $0.order != nil && $0.id.starts(with: prefix) }
        ))
        try transaction {
            for row in rows { row.order = nil }
            legacy.key = stateKey
            legacy.nextPage = 1
        }
    }

    private var stateKey: String {
        source == .tretyakov ? "gallery.tretyakov.catalog.pairs" : "gallery.\(source.rawValue)"
    }

    private func storedState(for key: String? = nil) throws -> StoredGallery? {
        let key = key ?? stateKey
        return try context.fetch(FetchDescriptor<StoredGallery>(predicate: #Predicate { $0.key == key })).first
    }

    private func state() throws -> StoredGallery {
        if let state = try storedState() { return state }
        let new = StoredGallery()
        new.key = stateKey
        context.insert(new)
        return new
    }

    private func transaction(_ change: () throws -> Void) throws {
        do {
            try change()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
