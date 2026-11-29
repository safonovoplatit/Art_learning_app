import SwiftUI
@preconcurrency import Translation

@MainActor
struct TranslationService {
    static let source = Locale.Language(identifier: "en")
    static let target = Locale.Language(identifier: "ru")

    func availability() async -> LanguageAvailability.Status {
        await LanguageAvailability().status(from: Self.source, to: Self.target)
    }

    func translate(_ text: String, using session: TranslationSession) async throws -> String {
        try await session.translate(MuseumText.expandingAbbreviations(in: text)).targetText
    }

    func translate(_ artwork: Artwork, using session: TranslationSession) async throws -> ArtworkTranslation {
        let titles = [
            "The Starry Night": "Звёздная ночь",
            "The Bedroom": "Спальня в Арле",
            "Paris Street; Rainy Day": "Парижская улица в дождливый день",
            "A Sunday on La Grande Jatte — 1884": "Воскресный день на острове Гранд-Жатт — 1884"
        ]
        let title: String
        if !artwork.needsTitleTranslation {
            title = artwork.originalTitle
        } else if let known = titles[artwork.originalTitle] {
            title = known
        } else {
            let translated = try await translate(artwork.originalTitle, using: session)
            let singleParagraph = translated.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            title = singleParagraph.isEmpty ? artwork.originalTitle : singleParagraph
        }
        let annotation = artwork.needsAnnotationTranslation
            ? try await translate(artwork.originalDescription, using: session)
            : artwork.originalDescription
        try Task.checkCancellation()
        return ArtworkTranslation(
            title: title, annotation: annotation, sourceTitle: artwork.originalTitle,
            sourceAnnotation: artwork.originalDescription, sourceLanguage: "en", targetLanguage: "ru",
            version: ArtworkTranslation.currentVersion
        )
    }
}

struct GalleryTranslation: ViewModifier {
    let model: GalleryModel
    private let service = TranslationService()

    @State private var configuration: TranslationSession.Configuration?
    @State private var status: LanguageAvailability.Status?
    @State private var failed = false
    @State private var runID = 0

    func body(content: Content) -> some View {
        content
            .toolbar {
                if model.current?.needsRussianTranslation == true, status == .supported || failed {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(failed ? "Повторить перевод" : "Загрузить перевод", systemImage: "translate") {
                            failed = false
                            begin()
                        }
                        .labelStyle(.iconOnly)
                    }
                }
            }
            .task {
                status = await service.availability()
                beginIfNeeded()
            }
            .onChange(of: model.artworks.count) { _, _ in
                beginIfNeeded()
            }
            .translationTask(configuration) { session in
                let activeRun = runID
                do {
                    if status != .installed {
                        try await session.prepareTranslation()
                        try Task.checkCancellation()
                        guard activeRun == runID else { return }
                        status = .installed
                    }
                    while let work = model.translationCandidates.first {
                        try Task.checkCancellation()
                        guard activeRun == runID else { return }
                        let translation = try await service.translate(work, using: session)
                        guard activeRun == runID else { return }
                        try model.apply(translation, to: work.id)
                    }
                } catch {
                    if !Task.isCancelled, activeRun == runID { failed = true }
                }
            }
    }

    private func beginIfNeeded() {
        guard !failed, !model.translationCandidates.isEmpty else { return }
        if status == .installed ||
            (status == .supported && configuration == nil && model.translationCandidates.contains { $0.source == .tretyakov }) {
            begin()
        }
    }

    private func begin() {
        runID += 1
        if configuration == nil {
            configuration = .init(source: TranslationService.source, target: TranslationService.target)
        } else {
            configuration?.invalidate()
        }
    }
}
