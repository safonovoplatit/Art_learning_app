#if ART_GALLERY_TEST_TARGET
import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import ArtGallery

@MainActor
final class GalleryTests: XCTestCase {
    func testLearningStreakCountsLocalDaysAndRestoresAfterReopening() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day,
                                                             hour: hour, minute: minute)))
        }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(url: directory.appending(path: "progress.store"))
        let saturday = try date(5, 23, 59)
        let sunday = try date(6, 1)
        let monday = try date(7)
        let tuesday = try date(8)
        XCTAssertEqual(sunday.timeIntervalSince(saturday), 60)

        do {
            let container = try ModelContainer(for: StoredLessonProgress.self, configurations: configuration)
            let context = ModelContext(container)
            context.insert(StoredLessonProgress(lessonID: "legacy", completedAt: saturday))
            try context.save()
            let store = LearningStore(container: container)
            store.loadProgress()
            XCTAssertEqual(store.streak(at: sunday, calendar: calendar), .init(dayCount: 1, completedToday: false))

            store.toggleCompletion("first", at: sunday)
            store.toggleCompletion("second", at: sunday)
            XCTAssertEqual(store.streak(at: sunday, calendar: calendar), .init(dayCount: 2, completedToday: true))
            store.toggleCompletion("first", at: sunday)
            XCTAssertEqual(store.streak(at: sunday, calendar: calendar), .init(dayCount: 2, completedToday: true))
            store.toggleCompletion("second", at: sunday)
            XCTAssertEqual(store.streak(at: sunday, calendar: calendar), .init(dayCount: 1, completedToday: false))
            store.toggleCompletion("second", at: sunday)
        }

        let container = try ModelContainer(for: StoredLessonProgress.self, configurations: configuration)
        let reopened = LearningStore(container: container)
        reopened.loadProgress()
        XCTAssertEqual(reopened.streak(at: monday, calendar: calendar), .init(dayCount: 2, completedToday: false))
        XCTAssertEqual(reopened.streak(at: tuesday, calendar: calendar), .init(dayCount: 0, completedToday: false))
        reopened.toggleCompletion("restart", at: tuesday)
        XCTAssertEqual(reopened.streak(at: tuesday, calendar: calendar), .init(dayCount: 1, completedToday: true))
    }

    func testTretyakovGuideUsesCurrentArtworkAndResolvesBundledLesson() async throws {
        let works = try await GalleryFixture(includesMatchingArtworks: true).page(1).artworks
        let work = try XCTUnwrap(works.first)
        let content = TretyakovGuideContent(artwork: work, reading: nil)
        XCTAssertNil(content.annotation)
        XCTAssertEqual(content.museumURL, work.sourceURL)
        let catalog = try LearningCatalog.load()
        let lesson = try XCTUnwrap(catalog.articles.first { $0.id == TretyakovGuideContent.lessonID })
        XCTAssertNotNil(SmarthistoryDocument.article(at: lesson.original))
    }

    func testBundledLearningCourseRestoresLegacyProgressAndResumes() throws {
        let catalog = try LearningCatalog.load()
        XCTAssertEqual(catalog.topics.map { $0.articles.count }, [10, 7, 4, 5, 5, 9, 6, 8, 16])
        for topic in catalog.topics {
            let illustration = try XCTUnwrap(LearningIllustration.forTopic(topic.id))
            XCTAssertNotNil(UIImage(named: illustration.asset))
        }

        let first = try XCTUnwrap(catalog.articles.first)
        XCTAssertEqual(first.id, "https://smarthistory.org/why-art-history-doesnt-explain-art/")
        XCTAssertEqual(first.paragraphs.count, 2)
        XCTAssertTrue(first.matches("свидетельства", topic: ""))
        let color = try XCTUnwrap(catalog.articles.first { $0.id == "https://smarthistory.org/color/" })
        let container = try ModelContainer(for: StoredLessonProgress.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        context.insert(StoredLessonProgress(lessonID: color.id, completedAt: .now))
        try context.save()

        let store = LearningStore(container: container)
        store.loadProgress()
        XCTAssertTrue(store.completedArticleIDs.contains(color.id))
        let second = catalog.articles[1]
        store.open(second.id)

        let reopened = LearningStore(container: container)
        reopened.loadProgress()
        XCTAssertEqual(catalog.nextUnread(completed: reopened.completedArticleIDs,
                                         recentlyOpened: reopened.recentlyOpenedArticleIDs)?.id, second.id)
        reopened.toggleCompletion(second.id)
        XCTAssertEqual(catalog.nextUnread(completed: reopened.completedArticleIDs,
                                         recentlyOpened: reopened.recentlyOpenedArticleIDs)?.id, first.id)
    }

    func testEverySmarthistoryLessonHasItsOriginalTextAndMedia() throws {
        let catalog = try LearningCatalog.load()
        let documents = catalog.articles.compactMap { SmarthistoryDocument.article(at: $0.original) }
        XCTAssertEqual(documents.count, catalog.articles.count)
        XCTAssertEqual(documents.flatMap(\.blocks).filter { $0.kind == .image }.count, 156)
        XCTAssertEqual(documents.flatMap(\.blocks).filter { $0.kind == .video }.count, 49)
        XCTAssertTrue(documents.allSatisfy { !$0.title.isEmpty && !$0.blocks.isEmpty })

        let line = try XCTUnwrap(SmarthistoryDocument.originals["/line/"])
        let firstImage = try XCTUnwrap(line.blocks.firstIndex { $0.kind == .image })
        XCTAssertEqual(line.blocks[firstImage + 1].kind, .caption)
        XCTAssertEqual(line.blocks[firstImage].url?.host, "smarthistory.org")
        let paragraph = try XCTUnwrap(line.blocks.first { $0.kind == .paragraph }?.runs)
        XCTAssertTrue(String(SmarthistoryDocument.attributed(paragraph).characters)
            .hasPrefix("Line is the most basic visual element."))
        let caption = try XCTUnwrap(line.blocks[firstImage + 1].runs)
        XCTAssertTrue(caption.contains { $0.traits == 2 })
        XCTAssertEqual(String(SmarthistoryDocument.attributed(caption).characters), caption.map(\.text).joined())

        let goya = try XCTUnwrap(SmarthistoryDocument.originals["/art-historical-analysis/"])
        XCTAssertTrue(goya.blocks.contains { $0.runs?.map(\.text).joined() == "Video transcript" })
        XCTAssertTrue(goya.blocks.contains { $0.kind == .video && $0.url?.host == "www.youtube.com" })
    }

    func testClevelandLearningNotesDecodeByAccessionNumber() throws {
        let response = Data("""
        {"data":{"accession_number":"1958.39","description":"<p>Snow &amp; trees.</p>",
                 "did_you_know":"<p>Monet kept the painting.</p>"}}
        """.utf8)
        let notes = try ClevelandAPI.decodeNotes(response, accession: "1958.39")
        XCTAssertEqual(notes.description, "Snow & trees.")
        XCTAssertEqual(notes.fact, "Monet kept the painting.")
        XCTAssertThrowsError(try ClevelandAPI.decodeNotes(response, accession: "1922.1133"))

        let empty = Data("""
        {"data":{"accession_number":"1958.39","description":"<p>&nbsp;</p>","did_you_know":null}}
        """.utf8)
        let emptyNotes = try ClevelandAPI.decodeNotes(empty, accession: "1958.39")
        XCTAssertNil(emptyNotes.description)
        XCTAssertNil(emptyNotes.fact)
    }

    func testClevelandUsesItsOwnCC0ImagesAndPaginates() throws {
        let response = Data("""
        {"info":{"total":25},"data":[
          {"id":94979,"title":"Nathaniel Hurd","description":"Portrait","share_license_status":"CC0",
           "genre":"<em>Portrait</em>",
           "url":"https://clevelandart.org/art/1915.534",
           "images":{"web":{"url":"https://openaccess-cdn.clevelandart.org/web.jpg"},
                     "print":{"url":"https://openaccess-cdn.clevelandart.org/print.jpg"}}},
          {"id":9,"title":"Restricted","share_license_status":"Copyrighted"}
        ]}
        """.utf8)
        let page = try ClevelandAPI.decode(response, page: 1, limit: 20)
        let work = try XCTUnwrap(page.artworks.first)
        XCTAssertEqual(page.artworks.map(\.id), ["cleveland:94979"])
        XCTAssertEqual(page.restrictedIDs, ["cleveland:9"])
        XCTAssertEqual(page.nextPage, 2)
        XCTAssertEqual(work.genre, "Portrait")
        XCTAssertEqual(work.imageURL(width: 843).lastPathComponent, "web.jpg")
        XCTAssertEqual(work.imageURL(width: 1800).lastPathComponent, "print.jpg")
    }

    func testTretyakovCatalogDecodesMuseumCardsAndPaginates() throws {
        let first = try TretyakovCollection.decode(Self.tretyakovResponse, page: 1)
        XCTAssertEqual(first.nextPage, 2)
        XCTAssertEqual(first.artworks.map(\.id), ["tretyakov:8470", "tretyakov:8395"])
        let work = try XCTUnwrap(first.artworks.first)
        XCTAssertEqual(work.originalTitle, "Московский трактир")
        XCTAssertEqual(work.originalArtist, "Борис Кустодиев")
        XCTAssertEqual(work.genre, "бытовой жанр")
        XCTAssertEqual(work.sourceURL.absoluteString, "https://my.tretyakov.ru/app/masterpiece/8470")
        XCTAssertEqual(work.imageURL(width: 843).lastPathComponent, "preview.jpg")
        XCTAssertEqual(work.imageURL(width: 1800).lastPathComponent, "large.jpg")
        XCTAssertEqual(work.fallbackImageURL(width: 1800), work.imageBase)
        XCTAssertNil(work.creationDate)
        XCTAssertNil(first.artworks.last?.originalArtist)
        XCTAssertEqual(first.artworks.last?.imageBase.lastPathComponent, "swan.jpg")
        XCTAssertEqual(first.artworks.last?.creationDate, "1900")
        XCTAssertNil(try TretyakovCollection.decode(Self.tretyakovResponse, page: 2).nextPage)
        XCTAssertThrowsError(try TretyakovCollection.decode(Data(#"{"status":false,"data":null}"#.utf8), page: 1))
    }

    func testTretyakovLoadsMuseumDateAndReadingForCatalogArtwork() async throws {
        let catalog = try TretyakovCollection.decode(Self.tretyakovResponse, page: 1)
        let work = try XCTUnwrap(catalog.artworks.first)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TretyakovDetailProtocol.self]
        let collection = TretyakovCollection(session: URLSession(configuration: configuration))

        let loaded = try await collection.details(for: work)
        XCTAssertEqual(loaded.creationDate, "1916")
        let reading = try XCTUnwrap(loaded.reading)
        XCTAssertEqual(reading.id, work.id)
        XCTAssertEqual(reading.kind, .museum)
        XCTAssertEqual(reading.source, work.sourceURL)
        XCTAssertEqual(reading.text, "Первый абзац & детали.\n\nВторой абзац.\n\nПоследний абзац.")

        XCTAssertThrowsError(try TretyakovCollection.decodeDetails(TretyakovDetailProtocol.response, for: work, id: 8395))
        let dateOnly = Data(#"{"status":true,"data":{"id":8470,"creat":" 1910–1916 ","description":"<p>&nbsp;</p>"}}"#.utf8)
        let details = try TretyakovCollection.decodeDetails(dateOnly, for: work, id: 8470)
        XCTAssertEqual(details.creationDate, "1910–1916")
        XCTAssertNil(details.reading)
        let undated = Data(#"{"status":true,"data":{"id":8470,"creat":""}}"#.utf8)
        XCTAssertNil(try TretyakovCollection.decodeDetails(undated, for: work, id: 8470).creationDate)
    }

    func testTretyakovCatalogRestartsLegacyCursorAndPreservesFavoriteFolders() async throws {
        let official = try TretyakovCollection.decode(Self.tretyakovResponse, page: 1)
        let work = try XCTUnwrap(official.artworks.first)
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let legacy = StoredGallery()
        legacy.key = "gallery.tretyakov"
        legacy.currentID = work.id
        legacy.nextPage = 7
        context.insert(legacy)
        let oldWork = StoredArtwork(id: work.id, payload: try JSONEncoder().encode(work), order: 0)
        oldWork.savedAt = .now
        context.insert(oldWork)
        let folder = StoredFavoriteFolder(name: "Живопись", emoji: "🎨")
        context.insert(folder)
        context.insert(StoredFavoriteFolderArtwork(folderID: folder.id, artworkID: work.id))
        try context.save()

        let provider = StubProvider(result: .success(official))
        let store = GalleryStore(container: container, provider: provider, source: .tretyakov)
        let migrated = try store.restore()
        XCTAssertEqual(migrated.nextPage, 1)
        XCTAssertTrue(migrated.artworks.isEmpty)
        XCTAssertEqual(migrated.currentID, work.id)
        XCTAssertEqual(migrated.favorites.map(\.id), [work.id])
        XCTAssertEqual(migrated.favoriteFolders.first?.artworkIDs, Set([work.id]))

        try store.saveCreationDate("1916", for: work.id)
        _ = try await store.load(page: 1, knownIDs: [])
        let restored = try GalleryStore(container: container, provider: provider, source: .tretyakov).restore()
        XCTAssertEqual(restored.nextPage, 2)
        XCTAssertEqual(restored.artworks.map(\.id), official.artworks.map(\.id))
        XCTAssertEqual(restored.favorites.map(\.id), [work.id])
        XCTAssertEqual(restored.artworks.first?.displayDate, "1916")
        XCTAssertEqual(restored.favorites.first?.displayDate, "1916")
    }

    func testTretyakovResumesAtTheSameOffsetAfterChangingPageSize() throws {
        let page = try TretyakovCollection.decode(Self.tretyakovResponse, page: 1)
        let work = try XCTUnwrap(page.artworks.first)
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let previous = StoredGallery()
        previous.key = "gallery.tretyakov.catalog"
        previous.nextPage = 3
        previous.currentID = work.id
        context.insert(previous)
        context.insert(StoredArtwork(id: work.id, payload: try JSONEncoder().encode(work), order: 0))
        try context.save()

        let store = GalleryStore(container: container, provider: StubProvider(result: .success(page)), source: .tretyakov)
        let snapshot = try store.restore()
        XCTAssertEqual(snapshot.nextPage, 19)
        XCTAssertEqual(snapshot.currentID, work.id)
        XCTAssertEqual(snapshot.artworks.map(\.id), [work.id])
        XCTAssertEqual(try store.restore().nextPage, 19)
    }

    func testTretyakovPreloadsPreviewsInPairsAndRefillsTheBuffer() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageFallbackProtocol.self]
        let images = ImagePipeline(session: URLSession(configuration: configuration), cacheDirectory: directory)
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let provider = TretyakovPairProvider(cacheDirectory: directory)
        let store = GalleryStore(container: container, provider: provider, source: .tretyakov)
        let model = GalleryModel(repository: store, images: images, shuffleArtworks: false, source: .tretyakov)
        model.restore()

        await model.load()

        XCTAssertEqual(model.artworks.map(\.id), (1...8).map { "tretyakov:\($0)" })
        XCTAssertEqual(model.nextPage, 5)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 8)
        model.select(2)
        await model.load()
        XCTAssertEqual(model.current?.id, "tretyakov:3")
        XCTAssertEqual(model.artworks.count, 10)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 10)
    }

    private static let tretyakovResponse = Data("""
    {"status":true,"data":{"pageCount":2,"items":[
      {"id":8470,"name":"Московский трактир","author":[{"name":"Кустодиев Борис","nameRaw":"Борис Кустодиев"}],
       "style":[{"name":"бытовой жанр"}],"picture":["https://cdn.tretyakov.ru/preview.jpg"],
       "pictureBig":["https://cdn.tretyakov.ru/large.jpg"]},
      {"id":8395,"name":"Царевна-Лебедь","author":null,"style":null,"picture":[],
       "pictureThumb":["https://cdn.tretyakov.ru/swan.jpg"]},
      {"id":12,"name":"Без изображения","picture":[]}
    ]}}
    """.utf8)

    func testHarvardFiltersImagePermissionsAndPaginates() throws {
        let response = Data("""
        {"info":{"pages":2},"records":[
          {"objectid":1429,"title":"Landscape","description":"<p>Mist &amp; trees.</p>",
           "imagepermissionlevel":0,"primaryimageurl":"https://nrs.harvard.edu/urn-3:HUAM:79762_dynmc",
           "people":[{"name":"Lee Chun-Yi","role":"Artist"}]},
          {"objectid":12455,"title":"Restricted","description":"Text","imagepermissionlevel":1}
        ]}
        """.utf8)
        let page = try HarvardAPI.decode(response, number: 1)
        XCTAssertEqual(page.nextPage, 2)
        XCTAssertEqual(page.restrictedIDs, ["harvard:12455"])
        XCTAssertEqual(page.artworks.map(\.id), ["harvard:1429"])
        XCTAssertEqual(page.artworks.first?.originalDescription, "Mist & trees.")
        XCTAssertNil(page.artworks.first?.genre)
        XCTAssertEqual(page.artworks.first?.source, .harvard)
    }

    func testQuizUsesDistinctAnswersAndSkipsMissingMetadata() async throws {
        let works = try await GalleryFixture().page(1).artworks
        let round = ArtworkQuizQuestion.round(from: works)
        XCTAssertEqual(round.map(\.kind), [.title, .artist, .genre])
        for question in round {
            XCTAssertEqual(question.options.count, 3)
            XCTAssertEqual(Set(question.options).count, 3)
            XCTAssertTrue(question.options.contains(question.answer))
            XCTAssertEqual(question.answer, question.kind.answer(for: question.artwork))
        }

        var sameGenre = works[1]
        sameGenre.genre = works[0].genre?.uppercased()
        var noGenre = works[2]
        noGenre.genre = nil
        XCTAssertFalse(ArtworkQuizQuestion.round(from: [works[0], sameGenre, noGenre])
            .contains { $0.kind == .genre })
        XCTAssertFalse(ArtworkQuizQuestion.isAvailable(in: [works[0]]))
    }

    func testMuseumImageRejectionUsesAlternateRenditionAndCachesIt() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageFallbackProtocol.self]
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let museum = URL(string: "https://images.example.test/web.jpg")!
        let alternate = URL(string: "https://images.example.test/print.jpg")!
        let session = URLSession(configuration: configuration)
        let pipeline = ImagePipeline(session: session, cacheDirectory: directory)

        let image = try await pipeline.image(museum, pixels: 128, fallback: alternate)
        XCTAssertEqual(image.cgImage?.width, 96)
        let reopened = ImagePipeline(session: session, cacheDirectory: directory)
        let cached = try await reopened.image(museum, pixels: 128)
        XCTAssertEqual(cached.cgImage?.width, 96)
    }

    func testHTMLRemovesExecutableAndInvisibleContent() {
        XCTAssertEqual(MuseumText.plain("<p>Tea &amp; coffee</p><script>alert(1)</script><p>1880<br>Paris</p>"),
                       "Tea & coffee 1880 Paris")
        XCTAssertNil(MuseumText.plain("<p>&nbsp;</p>"))
    }

    func testTranslationExpandsCatalogAbbreviationsButKeepsInitials() {
        let source = "J.C. 1880; ca. 1890; approx.1900; No. 5; figs. 2–3; Vol. 4; St. Paul."
        XCTAssertEqual(MuseumText.expandingAbbreviations(in: source),
                       "J.C. 1880; circa 1890; circa 1900; number 5; figures 2–3; volume 4; St. Paul.")
    }

    func testStorageRestoresPositionFavoritesAndTranslationAcrossContexts() async throws {
        let page = try ClevelandAPI.decode(Self.museumResponse, page: 1, limit: 20)
        let work = try XCTUnwrap(page.artworks.first)
        XCTAssertEqual(work.displayDate, "1880")
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let provider = StubProvider(result: .success(page))
        let store = GalleryStore(container: container, provider: provider)
        let added = try await store.load(page: 1, knownIDs: [])
        XCTAssertEqual(added.artworks.count, 1)
        try store.savePosition(work.id)
        try store.setFavorite(work, saved: true)
        let translation = ArtworkTranslation(title: "Картина", annotation: "Аннотация",
                                             sourceTitle: work.originalTitle, sourceAnnotation: work.originalDescription,
                                             sourceLanguage: "en", targetLanguage: "ru",
                                             version: ArtworkTranslation.currentVersion)
        try store.saveTranslation(translation, for: work.id)
        let folder = try store.createFavoriteFolder(name: "Пейзажи", emoji: "🌄")
        try store.addFavorite(work, to: folder)
        let reopened = GalleryStore(container: container, provider: provider)
        let duplicate = try await reopened.load(page: 2, knownIDs: [work.id])
        XCTAssertTrue(duplicate.artworks.isEmpty)
        let snapshot = try reopened.restore()
        XCTAssertEqual(snapshot.currentID, work.id)
        XCTAssertEqual(snapshot.favorites.map(\.id), [work.id])
        XCTAssertEqual(snapshot.artworks.first?.translation, translation)
        XCTAssertEqual(snapshot.artworks.first?.displayDate, "1880")
        XCTAssertEqual(try XCTUnwrap(snapshot.favoriteFolders.first).artworkIDs, Set([work.id]))
        try reopened.setFavorite(work, saved: false)
        XCTAssertTrue(try reopened.restore().favorites.isEmpty)
        XCTAssertTrue(try XCTUnwrap(reopened.restore().favoriteFolders.first).artworkIDs.isEmpty)
    }

    func testLegacyChicagoFavoriteIsHidden() throws {
        let work = try XCTUnwrap(ClevelandAPI.decode(Self.museumResponse, page: 1, limit: 20).artworks.first)
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let payload = try JSONEncoder().encode(work)
        let legacy = try XCTUnwrap(String(data: payload, encoding: .utf8))
            .replacingOccurrences(of: #""source":"cleveland""#, with: #""source":"chicago""#)
        let row = StoredArtwork(id: "chicago:123", payload: Data(legacy.utf8), order: 0)
        row.savedAt = .now
        context.insert(row)
        try context.save()
        let store = GalleryStore(container: container, provider: StubProvider(result: .failure(URLError(.notConnectedToInternet))))
        let snapshot = try store.restore()
        XCTAssertTrue(snapshot.artworks.isEmpty)
        XCTAssertTrue(snapshot.favorites.isEmpty)
    }

    func testOfflineErrorRetainsRetryablePage() async throws {
        let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                           StoredFavoriteFolderArtwork.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let repository = GalleryStore(container: container, provider: StubProvider(result: .failure(URLError(.notConnectedToInternet))))
        let model = GalleryModel(repository: repository, images: ImagePipeline())
        model.restore()
        await model.load()
        XCTAssertEqual(model.failure, .offline)
        XCTAssertEqual(model.nextPage, 1)
        XCTAssertFalse(model.loading)
    }


    private static let museumResponse = Data("""
    {"info":{"total":25},"data":[
      {"id":94979,"title":"Work","description":"Oil &amp; canvas.","creation_date":"ca. 1880","share_license_status":"CC0",
       "url":"https://clevelandart.org/art/1915.534",
       "images":{"web":{"url":"https://openaccess-cdn.clevelandart.org/web.jpg"}}}
    ]}
    """.utf8)
}

private struct StubProvider: MuseumAPIProvider {
    let result: Result<ArtworkPage, URLError>
    func page(_ number: Int) async throws -> ArtworkPage { try result.get() }
}

private final class TretyakovDetailProtocol: URLProtocol {
    static let response = Data(#"{"status":true,"data":{"id":8470,"creat":"1916","description":"<p>Первый <em>абзац</em> &amp; детали.</p><script>ignored</script>Второй абзац.\r\nПоследний абзац."}}"#.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == "my.tretyakov.ru",
              components.path == "/api/v1/gallery/getById/",
              Set(components.queryItems ?? []) == [
                URLQueryItem(name: "id", value: "8470"), URLQueryItem(name: "lang", value: "ru")
              ] else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.response)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct TretyakovPairProvider: MuseumAPIProvider {
    let cacheDirectory: URL

    func page(_ number: Int) async throws -> ArtworkPage {
        let previews = (try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        let offset = (number - 1) * 2
        XCTAssertEqual(previews.count, offset)
        let artworks = (offset + 1...offset + 2).map { id in
            Artwork(id: "tretyakov:\(id)", source: .tretyakov, originalTitle: "Картина \(id)",
                    originalArtist: nil, originalDescription: "", creationDate: nil, museumName: nil, city: nil,
                    country: nil, imageBase: URL(string: "https://fixture.invalid/\(id)/print.jpg")!,
                    sourceURL: URL(string: "https://fixture.invalid/\(id)")!, imageRights: "", credit: nil,
                    retrievedAt: .now)
        }
        return ArtworkPage(artworks: artworks, nextPage: number + 1, restrictedIDs: [])
    }
}

private final class ImageFallbackProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let available = url.lastPathComponent == "print.jpg"
        let response = HTTPURLResponse(url: url, statusCode: available ? 200 : 403, httpVersion: nil,
                                       headerFields: ["Content-Type": available ? "image/png" : "text/html"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if available {
            let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAGAAAABACAIAAABqVuVZAAAAaUlEQVR42u3QMQ0AAAgDsClGAALQjQNujiZV0FQPhygQJEiQIEGCBAlCkCBBggQJEiQIQYIECRIkSJAgBAkSJEiQIEGCBCFIkCBBggQJEoQgQYIECRIkSBCCBAkSJEiQIEGCECRIkKB/Fq1wUf/3BgnOAAAAAElFTkSuQmCC")!
            client?.urlProtocol(self, didLoad: png)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
