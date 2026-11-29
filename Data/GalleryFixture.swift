#if DEBUG
import Foundation
import UIKit

struct GalleryFixture: MuseumAPIProvider {
    var includesMatchingArtworks = false

    func page(_ number: Int) async throws -> ArtworkPage {
        if includesMatchingArtworks { return matchingPage() }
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

    private func matchingPage() -> ArtworkPage {
        let works = [
            (2, "Четыре всадника Апокалипсиса", "Альбрехт Дюрер"),
            (3, "Мандала Гарбхадхату", "Неизвестный мастер"),
            (6, "Неверие апостола Фомы", "Караваджо"),
            (8, "Мадонна каноника ван дер Пале", "Ян ван Эйк")
        ].map { asset, title, artist in
            Artwork(id: "cleveland:\(asset)", source: .cleveland, originalTitle: title, originalArtist: artist,
                    originalDescription: "", creationDate: nil, museumName: nil, city: nil, country: nil,
                    imageBase: URL(string: "https://fixture.invalid/matching/SmarthistoryCover\(asset)")!,
                    sourceURL: URL(string: "https://clevelandart.org")!, imageRights: "", credit: nil, retrievedAt: .now)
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
        if let url = request.url, url.path.hasPrefix("/matching/"),
           let image = UIImage(named: url.lastPathComponent)?.jpegData(compressionQuality: 0.65),
           let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                          headerFields: ["Cache-Control": "no-store", "Content-Type": "image/jpeg"]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: image)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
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
