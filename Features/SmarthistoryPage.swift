import SwiftUI
@preconcurrency import Translation

struct SmarthistoryDocument: Decodable {
    struct Run: Decodable {
        let text: String
        let traits: Int?
        let url: URL?
    }

    struct Block: Decodable {
        enum Kind: String, Decodable {
            case paragraph, heading, byline, image, caption, quote, video, tableRow, rule
        }

        let kind: Kind
        let runs: [Run]?
        let url: URL?
        let alt: String?
        let destination: URL?
        let marker: String?
        let cells: [[Run]]?
    }

    let title: [Run]
    let blocks: [Block]

    static let originals: [String: Self] = {
        guard let url = Bundle.main.url(forResource: "SmarthistoryOriginals", withExtension: "json",
                                        subdirectory: "The-Basics-of-Art-History"),
              let data = try? Data(contentsOf: url),
              let articles = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
        return articles
    }()

    static func article(at url: URL) -> Self? {
        guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path else { return nil }
        return originals[path]
    }

    static func attributed(_ runs: [Run]) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            var fragment = AttributedString(run.text)
            var intent: InlinePresentationIntent = []
            if (run.traits ?? 0) & 1 != 0 { intent.insert(.stronglyEmphasized) }
            if (run.traits ?? 0) & 2 != 0 { intent.insert(.emphasized) }
            if !intent.isEmpty { fragment.inlinePresentationIntent = intent }
            fragment.link = run.url
            result += fragment
        }
        return result
    }
}

struct SmarthistoryPage: View {
    let document: SmarthistoryDocument
    let russianTitle: String
    let format: LearningArticle.Format
    let images: ImagePipeline
    let russian: Bool

    @ScaledMetric(relativeTo: .body) private var paragraphSpacing = 16
    @State private var translations: [String: AttributedString] = [:]
    @State private var configuration: TranslationSession.Configuration?
    @State private var status: Status = .idle
    @State private var translationAttempt = 0

    private enum Status { case idle, translating, unsupported, failed }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: paragraphSpacing) {
            LearningReadingTitle(title: title, format: format)
            if russian { translationStatus }
            ForEach(document.blocks.indices, id: \.self) { index in
                block(document.blocks[index], index: index)
            }
        }
        .textSelection(.enabled)
        .task(id: russian ? translationAttempt : nil) {
            if russian, translations.count < translationItems.count {
                await prepareTranslation()
            } else {
                configuration = nil
                status = .idle
            }
        }
        .translationTask(configuration) { session in
            do {
                let remaining = translationItems.filter { translations[$0.id] == nil }
                for offset in stride(from: 0, to: remaining.count, by: 20) {
                    let batch = Array(remaining.dropFirst(offset).prefix(20))
                    let responses = try await session.translations(from: Self.requests(batch))
                    try Task.checkCancellation()
                    guard responses.count == batch.count else { throw TranslationFailure.incomplete }
                    for (item, response) in zip(batch, responses) {
                        guard !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw TranslationFailure.incomplete
                        }
                        if #available(iOS 26.4, *), let formatted = response.attributedTargetText {
                            translations[item.id] = formatted
                        } else {
                            translations[item.id] = AttributedString(response.targetText)
                        }
                    }
                }
                status = .idle
            } catch {
                if !Task.isCancelled { status = .failed }
            }
        }
    }

    private var title: AttributedString {
        if russian { return translations["title"] ?? AttributedString(russianTitle) }
        return SmarthistoryDocument.attributed(document.title)
    }

    @ViewBuilder private var translationStatus: some View {
        switch status {
        case .idle: EmptyView()
        case .translating:
            ProgressView("Переводим материал…")
                .font(.footnote)
        case .unsupported:
            Text("Apple Translation недоступен на этом устройстве.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .failed:
            Button("Повторить перевод") { translationAttempt += 1 }
                .font(.footnote)
        }
    }

    @ViewBuilder private func block(_ block: SmarthistoryDocument.Block, index: Int) -> some View {
        let id = String(index)
        switch block.kind {
        case .image:
            if let url = block.url {
                SmarthistoryImage(url: url, description: block.alt ?? "", destination: block.destination,
                                  pipeline: images)
            }
        case .video:
            if let url = block.url {
                Link(destination: url) {
                    Label {
                        Text(text(videoTitle(block), id: id))
                    } icon: {
                        Image(systemName: "play.rectangle")
                    }
                }
                .font(.callout)
            }
        case .tableRow:
            if let cells = block.cells {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(cells.indices, id: \.self) { column in
                        Text(text(cells[column], id: "\(index).\(column)"))
                            .font(column == 0 ? .footnote.weight(.medium) : .callout)
                            .foregroundStyle(column == 0 ? .secondary : .primary)
                    }
                    Divider()
                }
            }
        case .heading:
            Text(text(block.runs ?? [], id: id))
                .font(.title3.weight(.semibold))
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .byline, .caption:
            Text(text(block.runs ?? [], id: id))
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .quote:
            paragraph(text(block.runs ?? [], id: id), italic: true)
                .padding(.leading, 12)
        case .paragraph:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let marker = block.marker { Text(marker) }
                paragraph(text(block.runs ?? [], id: id))
            }
        case .rule:
            Divider()
        }
    }

    private func paragraph(_ value: AttributedString, italic: Bool = false) -> some View {
        let paragraph = Text(value)
        return (italic ? paragraph.italic() : paragraph).font(.body).lineSpacing(5)
    }

    private func text(_ runs: [SmarthistoryDocument.Run], id: String) -> AttributedString {
        if russian, let translation = translations[id] { return translation }
        return SmarthistoryDocument.attributed(runs)
    }

    private func videoTitle(_ block: SmarthistoryDocument.Block) -> [SmarthistoryDocument.Run] {
        let title = block.alt.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Открыть видео")
        return [.init(text: title, traits: nil, url: nil)]
    }

    private struct TranslationItem: Sendable {
        let id: String
        let text: AttributedString
    }

    private enum TranslationFailure: Error { case incomplete }

    private var translationItems: [TranslationItem] {
        var items: [TranslationItem] = []
        func append(_ runs: [SmarthistoryDocument.Run], id: String) {
            let text = SmarthistoryDocument.attributed(runs)
            if text.characters.contains(where: \.isLetter) { items.append(.init(id: id, text: text)) }
        }
        append(document.title, id: "title")
        for (index, block) in document.blocks.enumerated() {
            if let runs = block.runs { append(runs, id: String(index)) }
            if let cells = block.cells {
                for (column, runs) in cells.enumerated() { append(runs, id: "\(index).\(column)") }
            }
            if block.kind == .video, let title = block.alt, !title.isEmpty {
                append(videoTitle(block), id: String(index))
            }
        }
        return items
    }

    private func prepareTranslation() async {
        status = .translating
        let availability = await TranslationService().availability()
        guard !Task.isCancelled else { return }
        guard availability != .unsupported else { status = .unsupported; return }
        if configuration == nil {
            configuration = .init(source: TranslationService.source, target: TranslationService.target)
        } else {
            configuration?.invalidate()
        }
    }

    private nonisolated static func requests(_ batch: [TranslationItem]) -> sending [TranslationSession.Request] {
        batch.map { item in
            if #available(iOS 26.4, *) {
                return TranslationSession.Request(sourceText: item.text, clientIdentifier: item.id)
            }
            return TranslationSession.Request(sourceText: String(item.text.characters), clientIdentifier: item.id)
        }
    }
}

private struct SmarthistoryImage: View {
    let url: URL
    let description: String
    let destination: URL?
    let pipeline: ImagePipeline

    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 10))
                    .accessibilityLabel(description.isEmpty ? "Иллюстрация" : description)
                    .accessibilityIdentifier("smarthistory-inline-image")
                    .contextMenu {
                        if let destination { Link("Источник изображения", destination: destination) }
                    }
            } else if failed {
                Button("Повторить загрузку изображения", systemImage: "photo") { attempt += 1 }
                    .font(.footnote)
                    .frame(minHeight: 44)
            } else {
                ProgressView().accessibilityLabel("Загрузка изображения")
                    .frame(minHeight: 72)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: attempt) {
            failed = false
            do {
                let result = try await pipeline.image(url, pixels: 1500)
                try Task.checkCancellation()
                image = result
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
