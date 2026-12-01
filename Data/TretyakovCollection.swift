import Foundation

struct TretyakovCollection: MuseumAPIProvider {
    static let pageSize = 2
    var session: URLSession = .shared

    func page(_ number: Int) async throws -> ArtworkPage {
        let data = try await request("https://my.tretyakov.ru/api/v1/gallery/get/", [
            "pageNum": String(number), "pageSize": String(Self.pageSize), "sort": "", "order": "", "lang": "ru"
        ])
        return try Self.decode(data, page: number)
    }

    static func decode(_ data: Data, page: Int) throws -> ArtworkPage {
        let response = try JSONDecoder().decode(CatalogResponse.self, from: data)
        guard response.status, let catalog = response.data, catalog.pageCount >= 0,
              !catalog.items.isEmpty || page > catalog.pageCount else {
            throw MuseumAPIError.invalidResponse
        }
        return ArtworkPage(
            artworks: catalog.items.compactMap { $0.artwork() },
            nextPage: page < catalog.pageCount ? page + 1 : nil,
            restrictedIDs: []
        )
    }

    private struct CatalogResponse: Decodable {
        struct Catalog: Decodable {
            let items: [CatalogItem]
            let pageCount: Int
        }

        let status: Bool
        let data: Catalog?
    }

    private struct CatalogItem: Decodable {
        struct Author: Decodable {
            let name: String?
            let nameRaw: String?
        }

        struct Style: Decodable {
            let name: String?
        }

        let id: Int
        let name: String?
        let author: [Author]?
        let style: [Style]?
        let picture: [String]?
        let pictureBig: [String]?
        let pictureThumb: [String]?
        let pictureThumb2: [String]?

        func artwork() -> Artwork? {
            let large = Self.image(in: pictureBig)
            guard let title = MuseumText.plain(name),
                  let preview = Self.image(in: picture) ?? Self.image(in: pictureThumb)
                    ?? Self.image(in: pictureThumb2) ?? large else { return nil }

            let authors = (author ?? []).compactMap { MuseumText.plain($0.nameRaw) ?? MuseumText.plain($0.name) }
            let starter = TretyakovCollection.starters[id]
            let genre = style?.lazy.compactMap { MuseumText.plain($0.name) }.first ?? starter?.genre
            let source = URL(string: "https://my.tretyakov.ru/app/masterpiece/")!.appending(path: String(id))
            return Artwork(id: "tretyakov:\(id)", source: .tretyakov,
                           originalTitle: title, originalArtist: authors.isEmpty ? nil : authors.joined(separator: ", "),
                           originalDescription: starter?.description ?? "", creationDate: starter?.year,
                           museumName: MuseumSource.tretyakov.displayName, city: "Москва", country: "Россия",
                           imageBase: preview, sourceURL: source,
                           imageRights: "Третьяковская галерея · лицензия не указана",
                           credit: nil, retrievedAt: .now, largeImageURL: large, genre: genre)
        }

        private static func image(in candidates: [String]?) -> URL? {
            (candidates ?? []).lazy.compactMap { URL(string: $0) }.first {
                $0.scheme == "https" && $0.host == "cdn.tretyakov.ru"
            }
        }
    }

    private func fetch<T: Decodable>(_ endpoint: String, _ parameters: [String: String]) async throws -> T {
        let data = try await request(endpoint, parameters)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func request(_ endpoint: String, _ parameters: [String: String]) async throws -> Data {
        var components = URLComponents(string: endpoint)!
        components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!, timeoutInterval: 60)
        request.setValue("ArtGallery/1.0 (iOS museum collection viewer)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MuseumAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw MuseumAPIError.http(http.statusCode) }
        return data
    }

    static func galleryNote(for work: Artwork) -> String {
        guard work.source == .tretyakov else { return work.annotation.isEmpty ? collectionNote(for: work) : work.annotation }
        if let id = Int(work.id.dropFirst("tretyakov:".count)), let starter = starters[id] {
            return starter.description
        }
        if work.id == "tretyakov:Q11824935" {
            return "Весной 1881 года Илья Репин писал Модеста Мусоргского в петербургском госпитале, где композитор провёл последние недели жизни. Для портрета друг позировал ему в больничном халате. Репин сохранил и эту одежду, и растрёпанные волосы: они позволяют увидеть Мусоргского таким, каким художник застал его при встрече.\n\nКрасный отворот халата ведёт взгляд к лицу. На светлом, почти пустом фоне особенно заметны приподнятая бровь и взгляд, направленный чуть в сторону."
        }
        let detail = work.annotation.trimmingCharacters(in: .whitespacesAndNewlines)
        let labels = ["картина ", "painting by ", "в каталоге указаны материалы:", "в числе изображённых мотивов",
                      "материалы:", "авторство:", "жанр произведения:", "жанр произведения —"]
        guard detail.count > 35, !labels.contains(where: { detail.lowercased().hasPrefix($0) }) else { return collectionNote(for: work) }
        return detail
    }

    static func collectionNote(for work: Artwork) -> String {
        let museum = work.museumName ?? work.source.displayName
        let title = work.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = work.source == .tretyakov
            ? "«" + title + "» входит в собрание Третьяковской галереи."
            : "«" + title + "» хранится в музее " + museum + "."
        if let year = work.creationDate, year.range(of: #"^[0-9]{4}$"#, options: .regularExpression) != nil {
            text += " Работа датируется " + year + " годом."
        }
        if let genre = work.genre, !genre.isEmpty { text += " В каталоге она отнесена к жанру «" + genre.lowercased() + "»." }
        let subjectPrefix = "В числе изображённых мотивов и персонажей — "
        if work.originalDescription.hasPrefix(subjectPrefix) {
            let subjects = work.originalDescription.dropFirst(subjectPrefix.count)
                .components(separatedBy: ". В каталоге указаны материалы:").first ?? ""
            let names = subjects.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            if !names.isEmpty { text += " Среди изображённых мотивов и персонажей — " + names + "." }
        }
        return text
    }

    struct Reading: Sendable {
        enum Source: Sendable { case wikipedia, museum, artistWikipedia }
        let id: String
        let text: String
        let source: URL
        let kind: Source
        var english = false
    }

    struct Details: Sendable {
        let creationDate: String?
        let reading: Reading?
    }

    private struct Site: Decodable { let title: String }
    private struct Entity: Decodable {
        let sitelinks: [String: Site]?
        struct Creator: Decodable {
            struct Snak: Decodable {
                struct DataValue: Decodable { struct Item: Decodable { let id: String }; let value: Item }
                let datavalue: DataValue?
            }
            let mainsnak: Snak
        }
        struct Claims: Decodable { let P170: [Creator]? }
        let claims: Claims?
    }
    private struct Entities: Decodable { let entities: [String: Entity] }

    static func catalogID(for work: Artwork) -> Int? {
        guard work.source == .tretyakov, work.id.hasPrefix("tretyakov:"),
              let id = Int(work.id.dropFirst("tretyakov:".count)), id > 0 else { return nil }
        return id
    }

    func details(for work: Artwork) async throws -> Details {
        if let catalogID = Self.catalogID(for: work) {
            let data = try await request("https://my.tretyakov.ru/api/v1/gallery/getById/", [
                "id": String(catalogID), "lang": "ru"
            ])
            return try Self.decodeDetails(data, for: work, id: catalogID)
        }
        return Details(creationDate: nil, reading: try await legacyReading(for: work))
    }

    private func legacyReading(for work: Artwork) async throws -> Reading? {
        guard work.source == .tretyakov, work.id.hasPrefix("tretyakov:") else { return nil }
        let id = String(work.id.dropFirst("tretyakov:".count))
        guard id.hasPrefix("Q"), id != "Q11824935" else { return nil }
        let titleKey = work.originalTitle.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)).lowercased()
        if work.creationDate == "1869",
           ["стычка ширванцев с мюридами на гунибе", "clashes between the shirvans and the murids on gunib"].contains(titleKey),
           (work.originalArtist ?? "").lowercased().range(of: "айвазовск|aivazovsky|ayvazovsky", options: .regularExpression) != nil {
            let note = "Между отвесными скалами падает узкая струя водопада. Фигуры людей так малы по сравнению с каменными стенами, что сначала взгляд задерживается на самом ущелье и лишь затем замечает схватку. Айвазовский написал эту сцену в 1869 году, через десять лет после взятия аула Гуниб в Дагестане. В кавказской серии художника батальный сюжет оказался тесно связан с горным пейзажем."
            return Reading(id: work.id, text: note, source: URL(string: "https://my.tretyakov.ru/app/masterpiece/10932")!, kind: .museum)
        }
        let lookup: Entities = try await fetch("https://www.wikidata.org/w/api.php", [
            "action": "wbgetentities", "ids": id, "props": "sitelinks|claims",
            "sitefilter": "ruwiki|enwiki", "format": "json"
        ])
        guard let entity = lookup.entities[id] else { return nil }
        for language in ["ru", "en"] {
            try Task.checkCancellation()
            let candidate = entity.sitelinks?[language + "wiki"]?.title
                ?? (language == "ru" ? work.title.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)) : nil)
            guard let title = candidate, !title.isEmpty else { continue }
            if let article = try await wikipediaReading(workID: work.id, entityID: id, title: title, language: language) {
                return article
            }
        }
        try Task.checkCancellation()
        // Many works have no individual article. Use the verified creator's biography as explicitly labelled context.
        let creators = Set((entity.claims?.P170 ?? []).compactMap { $0.mainsnak.datavalue?.value.id })
        if creators.count == 1, let creator = creators.first, creator != "Q4233718", work.originalArtist != nil {
            let artists: Entities = try await fetch("https://www.wikidata.org/w/api.php", [
                "action": "wbgetentities", "ids": creator, "props": "sitelinks", "sitefilter": "ruwiki|enwiki", "format": "json"
            ])
            for language in ["ru", "en"] {
                guard let title = artists.entities[creator]?.sitelinks?[language + "wiki"]?.title else { continue }
                if let context = try await wikipediaReading(workID: work.id, entityID: creator, title: title,
                                                           language: language, aboutArtist: true) { return context }
            }
        }
        return nil
    }

    static func decodeDetails(_ data: Data, for work: Artwork, id: Int) throws -> Details {
        struct Response: Decodable {
            struct Detail: Decodable {
                let id: Int
                let description: String?
                let creat: String?
            }
            let status: Bool
            let data: Detail?
        }

        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.status, let detail = response.data, detail.id == id else {
            throw MuseumAPIError.invalidResponse
        }
        let reading = MuseumText.paragraphs(detail.description).map {
            Reading(id: work.id, text: $0, source: work.sourceURL, kind: .museum)
        }
        return Details(creationDate: MuseumText.plain(detail.creat), reading: reading)
    }

    private func wikipediaReading(workID: String, entityID: String, title: String, language: String, aboutArtist: Bool = false) async throws -> Reading? {
        struct Page: Decodable { let pageid: Int?; let extract: String?; let pageprops: [String: String]? }
        struct Query: Decodable { let pages: [Page] }
        struct Response: Decodable { let query: Query }
        let endpoint = "https://\(language).wikipedia.org/w/api.php"
        var parameters = [
            "action": "query", "titles": title, "format": "json", "formatversion": "2",
            "prop": "extracts|pageprops", "ppprop": "wikibase_item",
            "explaintext": "1", "exsectionformat": "wiki", "redirects": "1"
        ]
        if aboutArtist { parameters["exintro"] = "1" }
        let response: Response = try await fetch(endpoint, parameters)
        guard let page = response.query.pages.first, page.pageprops?["wikibase_item"] == entityID,
              let pageID = page.pageid, let extract = page.extract else { return nil }
        let text = aboutArtist ? String(extract.split(separator: "\n").first ?? "") : Self.museumAnnotation(from: extract)
        guard text.count >= 80,
              let source = URL(string: "https://\(language).wikipedia.org/?curid=\(pageID)") else { return nil }
        return Reading(id: workID, text: text, source: source, kind: aboutArtist ? .artistWikipedia : .wikipedia, english: language == "en")
    }

    /// Select complete passages about what the viewer sees and how the work was created.
    /// Keep the source wording and avoid guessing details that are absent from the article.
    static func museumAnnotation(from extract: String) -> String {
        enum Section { case introduction, visual, history, other }
        var section = Section.introduction
        var introduction: [String] = []
        var visual: [String] = []
        var history: [String] = []

        for line in extract.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("="), trimmed.hasSuffix("=") {
                let heading = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "= ")).lowercased()
                if ["описан", "композиц", "сюжет", "образ", "колорит", "иконограф", "техник",
                    "description", "composition", "subject", "iconography", "style", "technique"]
                    .contains(where: { heading.contains($0) }) {
                    section = .visual
                } else if ["истори", "создан", "замысел", "работа над", "написан",
                           "history", "creation", "background", "painting process", "provenance"]
                    .contains(where: { heading.contains($0) }) {
                    section = .history
                } else {
                    section = .other
                }
                continue
            }
            guard !trimmed.hasPrefix("*"), !trimmed.hasPrefix("•") else { continue }
            let paragraph = trimmed
                .replacingOccurrences(of: #"\[\d+(?:\s*[,–-]\s*\d+)*\]"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[\t ]+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard paragraph.count >= 60 else { continue }
            switch section {
            case .introduction: introduction.append(paragraph)
            case .visual: visual.append(paragraph)
            case .history: history.append(paragraph)
            case .other: break
            }
        }

        var paragraphs = Array(visual.prefix(1)) + Array(history.prefix(1))
        if paragraphs.isEmpty {
            paragraphs = Array(introduction.prefix(2))
        } else if paragraphs.joined().count < 350 {
            // A short passage benefits from the basic context in the introduction.
            paragraphs += introduction.prefix(1)
        }
        if paragraphs.isEmpty {
            return extract.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return paragraphs.joined(separator: "\n\n")
    }

    private struct Starter {
        let year: String
        let genre: String
        let description: String
    }

    private static let starters: [Int: Starter] = [
        8395: Starter(year: "1900", genre: "Сказочный сюжет",
                      description: "Царевна оборачивается к зрителю. Светлое оперение и блики на воде выделяются на фоне сумерек. Врубель написал картину в год постановки оперы Римского-Корсакова «Сказка о царе Салтане», для которой создавал сценическое оформление. На полотне особенно интересно проследить границу между крылом и платьем: перья переходят в складки ткани, и трудно уловить мгновение, когда птица становится человеком."),
        8393: Starter(year: "1890", genre: "Литературный сюжет",
                      description: "Фигура со сцепленными руками занимает почти всю высоту холста. Вокруг неё цветы и горы складываются в угловатые цветовые пятна. Образ восходит к поэме Лермонтова «Демон». Широкие плечи и согнутые колени словно упираются в края вытянутого холста. От этого неподвижность героя кажется особенно напряжённой: он наделён огромной силой, но в картине ей негде развернуться."),
        8390: Starter(year: "1889", genre: "Пейзаж",
                      description: "Между стволами сосен стелется утренний туман. На поваленном дереве играют медвежата. Сцену с медведями написал Константин Савицкий. Если перевести взгляд с животных на дальний план, становится заметно, как устроен лес Шишкина: вблизи различимы кора и сломанные ветви, а в глубине стволы постепенно теряют чёткость и растворяются в освещённом тумане."),
        8449: Starter(year: "1871", genre: "Пейзаж",
                      description: "На голых берёзах видны грачиные гнёзда. За деревьями стоят сельские дома и церковь, а на переднем плане уже тает снег. Саврасов работал над мотивом в селе Молвитино Костромской губернии. Весну здесь выдают небольшие перемены: вода проступает сквозь снег, птицы хлопочут у гнёзд, а за тёмными ветками открывается светлая полоса неба. Эти детали позволяют почувствовать смену сезона ещё до появления первой зелени."),
    ]
}
