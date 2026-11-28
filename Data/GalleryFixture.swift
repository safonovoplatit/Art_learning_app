#if DEBUG
import Foundation

struct GalleryFixture: MuseumAPIProvider {
    func page(_ number: Int) async throws -> ArtworkPage {
        let titles = [
            "Первая картина", "Вторая картина",
            "Длинное название картины с подробным описанием пейзажа и вечернего света"
        ]
        let artists = ["Claude Monet", "Vincent van Gogh", "Edgar Degas"]
        let genres = ["Пейзаж", "Натюрморт", "Портрет"]
        let works = titles.enumerated().map { i, title in
            Artwork(id: "cleveland:\(i)", source: .cleveland, originalTitle: title, originalArtist: artists[i],
                    originalDescription: "Аннотация для проверки галереи.", creationDate: "1880",
                    museumName: "Cleveland Museum of Art", city: "Cleveland", country: "United States",
                    imageBase: URL(string: "https://fixture.invalid/\(i)")!,
                    sourceURL: URL(string: "https://clevelandart.org/art/1915.534")!,
                    imageRights: "CC0 1.0", credit: nil, retrievedAt: .now, genre: genres[i])
        }
        return ArtworkPage(artworks: works, nextPage: nil, restrictedIDs: [])
    }
}

final class GalleryFixtureImage: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        return url.host == "fixture.invalid"
            || (url.host == "smarthistory.org" && url.path.hasPrefix("/wp-content/uploads/"))
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                             headerFields: ["Cache-Control": "no-store", "Content-Type": "image/png"]),
              let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAGAAAABACAIAAABqVuVZAAAAaUlEQVR42u3QMQ0AAAgDsClGAALQjQNujiZV0FQPhygQJEiQIEGCBAlCkCBBggQJEiQIQYIECRIkSJAgBAkSJEiQIEGCBCFIkCBBggQJEoQgQYIECRIkSBCCBAkSJEiQIEGCECRIkKB/Fq1wUf/3BgnOAAAAAElFTkSuQmCC")
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: image)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
