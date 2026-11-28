#if ART_GALLERY_TEST_TARGET
import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import ArtGallery

@MainActor
final class GalleryTests: XCTestCase {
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
