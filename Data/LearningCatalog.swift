import Foundation

struct LearningArticle: Identifiable {
    enum Format: String {
        case essay = "Эссе"
        case video = "Видео"
        case videoSeries = "Серия видео"

        var icon: String {
            self == .essay ? "doc.text" : "play.rectangle"
        }
    }

    struct Source: Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
    }

    // The canonical URL matches progress saved before the Markdown course was bundled.
    let id: String
    let title: String
    let format: Format
    let paragraphs: [String]
    let original: URL
    let additionalSources: [Source]

    func matches(_ query: String, topic: String) -> Bool {
        ([title, topic] + paragraphs).contains { $0.localizedStandardContains(query) }
    }
}

struct LearningTopic: Identifiable {
    let id: String
    let title: String
    let summary: String
    let articles: [LearningArticle]

    var exercises: LearningExercises.Section? {
        guard let prefix = id.split(separator: "-").first, let number = Int(prefix),
              LearningExercises.sections.indices.contains(number - 1)
        else { return nil }
        return LearningExercises.sections[number - 1]
    }
}

struct LearningCatalog {
    enum LoadError: Error {
        case missingBundle
        case invalidMarkdown(URL)
    }

    static let guideURL = URL(string: "https://smarthistory.org/curated-guide/the-basics-of-art-history/")!
    let title: String
    let topics: [LearningTopic]

    var articles: [LearningArticle] { topics.flatMap(\.articles) }

    func nextUnread(completed: Set<String>, recentlyOpened: [String]) -> LearningArticle? {
        let unread = articles.filter { !completed.contains($0.id) }
        for id in recentlyOpened {
            if let article = unread.first(where: { $0.id == id }) {
                return article
            }
        }
        return unread.first
    }

    static func load(from bundle: Bundle = .main) throws -> Self {
        guard let folder = bundle.url(forResource: "The-Basics-of-Art-History", withExtension: nil) else {
            throw LoadError.missingBundle
        }
        return try load(directory: folder)
    }

    static func load(directory: URL) throws -> Self {
        let manager = FileManager.default
        let readme = directory.appending(path: "README.md")
        let blocks = try markdownBlocks(at: readme)
        guard let title = heading(in: blocks.first) else { throw LoadError.invalidMarkdown(readme) }

        let folders = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: .skipsHiddenFiles)
            .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let topics = try folders.map { folder in
            let readme = folder.appending(path: "README.md")
            let blocks = try markdownBlocks(at: readme)
            guard let title = heading(in: blocks.first), blocks.count > 1 else {
                throw LoadError.invalidMarkdown(readme)
            }
            let articles = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                           options: .skipsHiddenFiles)
                .filter { $0.pathExtension == "md" && $0.lastPathComponent != "README.md" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map(readArticle)
            guard !articles.isEmpty else { throw LoadError.invalidMarkdown(readme) }
            return LearningTopic(id: folder.lastPathComponent, title: title, summary: blocks[1], articles: articles)
        }
        let ids = topics.flatMap(\.articles).map(\.id)
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw LoadError.invalidMarkdown(readme) }
        return Self(title: title, topics: topics)
    }

    private static func readArticle(at file: URL) throws -> LearningArticle {
        let blocks = try markdownBlocks(at: file)
        let formatPrefix = "**Материал Smarthistory** · "
        guard blocks.count >= 4, let title = heading(in: blocks.first), blocks[1].hasPrefix(formatPrefix),
              let format = LearningArticle.Format(rawValue: String(blocks[1].dropFirst(formatPrefix.count)))
        else { throw LoadError.invalidMarkdown(file) }

        var paragraphs: [String] = []
        var additionalSources: [LearningArticle.Source] = []
        var original: URL?
        var canonicalID: String?
        for block in blocks.dropFirst(2) {
            guard let (label, destination) = standaloneLink(in: block) else {
                paragraphs.append(block)
                continue
            }
            // Relative links are navigation for the standalone Markdown files.
            guard var components = URLComponents(string: destination), components.scheme == "https",
                  let url = components.url else { continue }
            if label == "Оригинал в путеводителе Smarthistory", components.host == "smarthistory.org" {
                original = url
                components.query = nil
                components.fragment = nil
                canonicalID = components.url?.absoluteString
            } else {
                additionalSources.append(.init(title: label, url: url))
            }
        }
        guard let original, let canonicalID, !paragraphs.isEmpty else { throw LoadError.invalidMarkdown(file) }
        return LearningArticle(id: canonicalID, title: title, format: format, paragraphs: paragraphs,
                               original: original, additionalSources: additionalSources)
    }

    private static func markdownBlocks(at url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func heading(in block: String?) -> String? {
        guard let block, block.hasPrefix("# "), block.count > 2 else { return nil }
        return String(block.dropFirst(2))
    }

    private static func standaloneLink(in block: String) -> (String, String)? {
        guard block.hasPrefix("["), block.hasSuffix(")"), !block.contains("\n"),
              let separator = block.range(of: "](")
        else { return nil }
        return (String(block[block.index(after: block.startIndex)..<separator.lowerBound]),
                String(block[separator.upperBound..<block.index(before: block.endIndex)]))
    }
}

struct LearningIllustration {
    let asset: String
    let caption: String
    let credit: String
    let source: URL
    let licenses: [LearningArticle.Source]

    static func forTopic(_ id: String) -> Self? { illustrations[id] }

    private static let by = LearningArticle.Source(title: "CC BY 2.0",
        url: URL(string: "https://creativecommons.org/licenses/by/2.0/")!)
    private static let bySA = LearningArticle.Source(title: "CC BY-SA 2.0",
        url: URL(string: "https://creativecommons.org/licenses/by-sa/2.0/")!)
    private static let byNCSA = LearningArticle.Source(title: "CC BY-NC-SA 2.0",
        url: URL(string: "https://creativecommons.org/licenses/by-nc-sa/2.0/")!)
    private static let publicDomain = LearningArticle.Source(title: "Общественное достояние",
        url: URL(string: "https://creativecommons.org/publicdomain/mark/1.0/")!)

    private static let illustrations: [String: Self] = [
        "01-why-art-matters": illustration(
            1, "Посетители перед «Завтраком гребцов» Пьера Огюста Ренуара", "The Phillips Collection. Фото: Steven Zucker.",
            "why-look-at-art/", [byNCSA]),
        "02-elements-of-art": illustration(
            2, "Альбрехт Дюрер. «Четыре всадника Апокалипсиса», фрагмент, 1498",
            "Метрополитен-музей, Нью-Йорк.", "line/", [publicDomain]),
        "03-principles-of-composition": illustration(
            3, "Мандала Гарбхадхату, фрагмент. Япония, конец IX века",
            "", "balance-symmetry-and-emphasis/", [publicDomain]),
        "04-how-to-analyze-art": illustration(
            4, "Римская фреска с восковыми табличками и мозаика с Юстинианом",
            "Слева: Meidosensei, CC BY-SA 2.0. Справа: Steven Zucker, CC BY-NC-SA 2.0.",
            "introduction-to-art-historical-analysis/", [bySA, byNCSA]),
        "05-what-is-art-history": illustration(
            5, "Маска-подвеска царицы-матери (ийоба). Двор Бенина, XVI век",
            "Метрополитен-музей, Нью-Йорк. Фото: Steven Zucker.", "queen-mother-pendant-mask-iyoba/", [byNCSA]),
        "06-art-historical-terms": illustration(
            6, "Караваджо. «Неверие апостола Фомы», ок. 1601–1602",
            "Картинная галерея Сан-Суси.", "naturalism/", [publicDomain]),
        "07-brief-histories-of-art-and-culture": illustration(
            7, "Часы Шартрского собора", "Фото: Steven Zucker.", "common-questions-about-dates/", [byNCSA]),
        "08-questions-in-art-history": illustration(
            8, "Ян ван Эйк. «Мадонна каноника ван дер Пале», 1436",
            "Музей Грунинге, Брюгге.", "what-made-art-valuable-then-and-now/", [publicDomain]),
        "09-current-issues-in-art-history": illustration(
            9, "Посетители в Венеции", "Фото: Gary Bembridge.", "cultural-heritage-in-crisis/", [by])
    ]

    private static func illustration(
        _ number: Int, _ caption: String, _ credit: String, _ sourcePath: String, _ licenses: [LearningArticle.Source]
    ) -> Self {
        Self(asset: "SmarthistoryCover\(number)", caption: caption, credit: credit,
             source: URL(string: "https://smarthistory.org/\(sourcePath)")!, licenses: licenses)
    }
}
