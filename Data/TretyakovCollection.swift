import Foundation

/// A curated selection from the museum catalogue with public-domain Commons reproductions.
struct TretyakovCollection: MuseumAPIProvider {
    var session: URLSession = .shared

    func page(_ number: Int) async throws -> ArtworkPage {
        if number == 1 {
            // Page 2 remains the first remote page for existing saved cursors.
            var cursor: Int? = 2
            do {
                while let next = cursor {
                    try Task.checkCancellation()
                    let remote = try await page(next)
                    cursor = remote.nextPage
                    if !remote.artworks.isEmpty {
                        return ArtworkPage(artworks: Self.paintings + remote.artworks,
                                           nextPage: cursor, restrictedIDs: [])
                    }
                }
            } catch {
                try Task.checkCancellation()
                // Keep the local selection available while the remote catalogue is unavailable.
            }
            return ArtworkPage(artworks: Self.paintings, nextPage: cursor, restrictedIDs: [])
        }
        let limit = 20
        let query = """
        SELECT ?item ?itemLabel ?itemDescription ?artistLabel ?genreLabel ?materialLabel ?subjectLabel ?image ?year WHERE {
          { SELECT ?item (MIN(STR(?img)) AS ?image) WHERE {
              ?item wdt:P195 wd:Q183334; wdt:P31 wd:Q3305213; wdt:P18 ?img .
              FILTER (?item NOT IN (wd:Q4503153, wd:Q4157667, wd:Q2666439, wd:Q1993685))
            } GROUP BY ?item ORDER BY ?item LIMIT \(limit) OFFSET \((number - 2) * limit) }
          OPTIONAL { ?item wdt:P136 ?genre }
          OPTIONAL { ?item wdt:P186 ?material }
          OPTIONAL { ?item wdt:P180 ?subject }
          OPTIONAL { ?item wdt:P170 ?artist }
          OPTIONAL { ?item wdt:P571 ?date . BIND(YEAR(?date) AS ?year) }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "ru,en". }
        } ORDER BY ?item ?artist ?year
        """
        let results: QueryResponse = try await fetch("https://query.wikidata.org/sparql",
                                                     ["query": query, "format": "json"])
        let rows = results.results.bindings
        let groups = Dictionary(grouping: rows) { $0["item"]?.value ?? "" }
        let titles = Set(rows.compactMap { row -> String? in
            guard let value = row["image"]?.value, let url = URL(string: value) else { return nil }
            return "File:" + url.lastPathComponent.replacingOccurrences(of: "_", with: " ")
        })
        var files: [String: FileInfo] = [:]
        if !titles.isEmpty {
            let response: CommonsResponse = try await fetch("https://commons.wikimedia.org/w/api.php", [
                "action": "query", "format": "json", "formatversion": "2", "prop": "imageinfo",
                "titles": titles.sorted().joined(separator: "|"), "iiprop": "url|extmetadata",
                "iiextmetadatafilter": "LicenseShortName", "iiextmetadatalanguage": "en",
                "iiurlwidth": "960", "redirects": "1"
            ])
            for page in response.query.pages {
                files[page.title] = page.imageinfo?.first
            }
            for alias in (response.query.redirects ?? []) + (response.query.normalized ?? []) {
                files[alias.from] = files[alias.to]
            }
        }
        let works = groups.keys.sorted().compactMap { key -> Artwork? in
            guard let entries = groups[key], let row = entries.first, let entity = URL(string: key),
                  let title = row["itemLabel"]?.value, title != entity.lastPathComponent,
                  let imageValue = row["image"]?.value, let image = URL(string: imageValue),
                  let file = files["File:" + image.lastPathComponent.replacingOccurrences(of: "_", with: " ")],
                  file.extmetadata?["LicenseShortName"]?.value.lowercased() == "public domain",
                  let preview = file.thumburl ?? file.url, preview.host == "upload.wikimedia.org",
                  let source = file.descriptionurl else { return nil }
            let artists = Set(entries.compactMap { $0["artistLabel"]?.value }.filter {
                $0.range(of: #"^Q[0-9]+$"#, options: .regularExpression) == nil
            }).sorted()
            func labels(_ field: String) -> String? {
                let names = Set(entries.compactMap { $0[field]?.value }.filter { $0.range(of: "[А-Яа-яЁё]", options: .regularExpression) != nil })
                return names.isEmpty ? nil : names.sorted().prefix(4).joined(separator: ", ")
            }
            var details: [String] = []
            if let subject = labels("subjectLabel") { details.append("В числе изображённых мотивов и персонажей — " + subject + ".") }
            if let material = labels("materialLabel") { details.append("В каталоге указаны материалы: " + material + ".") }
            return Artwork(id: "tretyakov:\(entity.lastPathComponent)", source: .tretyakov,
                           originalTitle: title, originalArtist: artists.isEmpty ? nil : artists.joined(separator: ", "),
                           originalDescription: details.isEmpty ? row["itemDescription"]?.value ?? "" : details.joined(separator: " "), creationDate: row["year"]?.value,
                           museumName: MuseumSource.tretyakov.displayName, city: "Москва", country: "Россия",
                           imageBase: preview, sourceURL: URL(string: "https://www.wikidata.org/wiki/")!.appending(path: entity.lastPathComponent),
                           imageRights: "Общественное достояние · Wikimedia Commons", credit: nil, retrievedAt: .now,
                           largeImageURL: file.url, reproductionURL: source, genre: labels("genreLabel"))
        }
        return ArtworkPage(artworks: works, nextPage: groups.count == limit ? number + 1 : nil, restrictedIDs: [])
    }

    private struct Value: Decodable { let value: String }
    private struct QueryResponse: Decodable {
        struct Results: Decodable { let bindings: [[String: Value]] }
        let results: Results
    }
    private struct FileInfo: Decodable {
        let url, thumburl, descriptionurl: URL?
        let extmetadata: [String: Value]?
    }
    private struct CommonsResponse: Decodable {
        struct Page: Decodable { let title: String; let imageinfo: [FileInfo]? }
        struct Alias: Decodable { let from, to: String }
        struct Query: Decodable { let pages: [Page]; let normalized, redirects: [Alias]? }
        let query: Query
    }

    private func fetch<T: Decodable>(_ endpoint: String, _ parameters: [String: String]) async throws -> T {
        var components = URLComponents(string: endpoint)!
        components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!, timeoutInterval: 60)
        request.setValue("ArtGallery/1.0 (iOS museum collection viewer)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MuseumAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw MuseumAPIError.http(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func starterDescription(for id: String) -> String? {
        paintings.first { $0.id == id }?.originalDescription
    }

    static func galleryNote(for work: Artwork) -> String {
        guard work.source == .tretyakov else { return work.annotation }
        if let starter = starterDescription(for: work.id) { return starter }
        if work.id == "tretyakov:Q11824935" {
            return "Весной 1881 года Илья Репин писал Модеста Мусоргского в петербургском госпитале, где композитор провёл последние недели жизни. Для портрета друг позировал ему в больничном халате. Репин сохранил и эту одежду, и растрёпанные волосы: они позволяют увидеть Мусоргского таким, каким художник застал его при встрече.\n\nКрасный отворот халата ведёт взгляд к лицу. На светлом, почти пустом фоне особенно заметны приподнятая бровь и взгляд, направленный чуть в сторону."
        }
        let title = work.title.lowercased()
        let genre = work.genre?.lowercased() ?? ""
        var parts: [String] = []
        if !genre.isEmpty { parts.append("Жанр произведения — " + genre + ".") }
        let detail = work.annotation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !detail.isEmpty, !detail.lowercased().hasPrefix("картина "), detail.count > 35 {
            parts.append(detail)
        }
        if genre.contains("портрет") || title.contains("портрет") {
            parts.append("В портрете о человеке рассказывает не только сходство черт. Проследите, куда направлен взгляд модели и что попало в границы изображения. По этим решениям можно понять, какую дистанцию художник выстраивает между зрителем и героем.")
        } else if genre.contains("пейзаж") || title.contains("пейзаж") {
            parts.append("Рассматривая этот пейзаж, начните с горизонта. Сколько места отведено небу? Сравните контуры и оттенки на ближнем и дальнем планах: их различие помогает почувствовать глубину пространства.")
        } else if genre.contains("натюрморт") || title.contains("натюрморт") {
            parts.append("В натюрморте важен выбор соседствующих предметов. Посмотрите, какие формы повторяются и где один силуэт перекрывает другой. Так можно увидеть, как из отдельных вещей складывается композиция.")
        } else if parts.joined().count < 150 {
            parts.append("Чтобы рассмотреть композицию, найдите участок, который первым привлёк ваше внимание. Проследите, какие линии или соседние оттенки ведут от него дальше. Затем вернитесь к названию: какую деталь оно помогает заметить?")
        }
        return parts.joined(separator: "\n\n")
    }

    struct Reading {
        let id: String
        let text: String
        let source: URL
    }

    func reading(for work: Artwork) async throws -> Reading? {
        guard work.id != "tretyakov:Q11824935", work.source == .tretyakov, work.id.hasPrefix("tretyakov:Q") else { return nil }
        let id = String(work.id.dropFirst("tretyakov:".count))
        struct Site: Decodable { let title: String }
        struct Entity: Decodable { let sitelinks: [String: Site]? }
        struct Entities: Decodable { let entities: [String: Entity] }
        let lookup: Entities = try await fetch("https://www.wikidata.org/w/api.php", [
            "action": "wbgetentities", "ids": id, "props": "sitelinks", "sitefilter": "ruwiki", "format": "json"
        ])
        guard let title = lookup.entities[id]?.sitelinks?["ruwiki"]?.title else { return nil }
        struct Page: Decodable { let pageid: Int?; let extract: String?; let pageprops: [String: String]? }
        struct Query: Decodable { let pages: [Page] }
        struct Response: Decodable { let query: Query }
        let response: Response = try await fetch("https://ru.wikipedia.org/w/api.php", [
            "action": "query", "titles": title, "format": "json", "formatversion": "2",
            "prop": "extracts|pageprops", "ppprop": "wikibase_item", "exintro": "1",
            "explaintext": "1", "redirects": "1"
        ])
        guard let page = response.query.pages.first, page.pageprops?["wikibase_item"] == id,
              let text = page.extract?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.count >= 160, text.count > work.originalDescription.count, let pageID = page.pageid,
              let source = URL(string: "https://ru.wikipedia.org/?curid=\(pageID)") else { return nil }
        return Reading(id: work.id, text: text, source: source)
    }

    private static let paintings = [
        painting(8395, "Царевна-Лебедь", "Михаил Врубель", "1900", "Сказочный сюжет",
                 "Царевна оборачивается к зрителю. Светлое оперение и блики на воде выделяются на фоне сумерек. Врубель написал картину в год постановки оперы Римского-Корсакова «Сказка о царе Салтане», для которой создавал сценическое оформление. На полотне особенно интересно проследить границу между крылом и платьем: перья переходят в складки ткани, и трудно уловить мгновение, когда птица становится человеком.",
                 file: "Swan_princess.jpg", directory: "c/ca"),
        painting(8393, "Демон (сидящий)", "Михаил Врубель", "1890", "Литературный сюжет",
                 "Фигура со сцепленными руками занимает почти всю высоту холста. Вокруг неё цветы и горы складываются в угловатые цветовые пятна. Образ восходит к поэме Лермонтова «Демон». Широкие плечи и согнутые колени словно упираются в края вытянутого холста. От этого неподвижность героя кажется особенно напряжённой: он наделён огромной силой, но в картине ей негде развернуться.",
                 file: "Il_demone_seduto.jpg", directory: "7/7b"),
        painting(8390, "Утро в сосновом лесу", "Иван Шишкин", "1889", "Пейзаж",
                 "Между стволами сосен стелется утренний туман. На поваленном дереве играют медвежата. Сцену с медведями написал Константин Савицкий. Если перевести взгляд с животных на дальний план, становится заметно, как устроен лес Шишкина: вблизи различимы кора и сломанные ветви, а в глубине стволы постепенно теряют чёткость и растворяются в освещённом тумане.",
                 file: "Morning_in_a_Pine_Forest_(Shishkin).jpg", directory: "9/98"),
        painting(8449, "Грачи прилетели", "Алексей Саврасов", "1871", "Пейзаж",
                 "На голых берёзах видны грачиные гнёзда. За деревьями стоят сельские дома и церковь, а на переднем плане уже тает снег. Саврасов работал над мотивом в селе Молвитино Костромской губернии. Весну здесь выдают небольшие перемены: вода проступает сквозь снег, птицы хлопочут у гнёзд, а за тёмными ветками открывается светлая полоса неба. Эти детали позволяют почувствовать смену сезона ещё до появления первой зелени.",
                 file: "Savrasov_1871.jpeg", directory: "b/b4"),
    ]

    private static func painting(_ id: Int, _ title: String, _ artist: String, _ year: String,
                                 _ genre: String, _ description: String, file: String, directory: String) -> Artwork {
        Artwork(id: "tretyakov:\(id)", source: .tretyakov, originalTitle: title, originalArtist: artist,
                originalDescription: description, creationDate: year, museumName: MuseumSource.tretyakov.displayName,
                city: "Москва", country: "Россия",
                imageBase: URL(string: "https://upload.wikimedia.org/wikipedia/commons/\(directory)/\(file)")!,
                sourceURL: URL(string: "https://my.tretyakov.ru/app/masterpiece/\(id)")!,
                imageRights: "Общественное достояние · Wikimedia Commons", credit: nil, retrievedAt: .now,
                reproductionURL: URL(string: "https://commons.wikimedia.org/wiki/File:\(file)"), genre: genre)
    }
}
