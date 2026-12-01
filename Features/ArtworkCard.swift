import SwiftUI
@preconcurrency import Translation

struct ArtworkCard: View {
    let artwork: Artwork
    let width: Int
    let imageHeight: CGFloat
    let model: GalleryModel
    var switchCollection: (() -> Void)?
    var showsImageProgress = true
    var displayFold: DisplayFold? = nil
    let showImage: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var scrollSpace
    @State private var reading: TretyakovCollection.Reading?
    @State private var readingLoading = false
    @State private var readingFailed = false
    @State private var readingRetry = 0
    @State private var favoriteFeedback = 0
    @State private var showsGuide = false

    private struct ReadingRequest: Hashable {
        let id: Artwork.ID
        let retry: Int
    }

    private let panelOverlap: CGFloat = 24
    private let horizontalPadding: CGFloat = 22
    private let actionSize: CGFloat = 44

    var body: some View {
        GeometryReader { geometry in
            if let fold = displayFold ?? DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemBackground)) {
                    artworkPane(fold: fold)
                } second: {
                    detailsPane
                }
            } else if geometry.size.width > geometry.size.height {
                HStack(spacing: 0) {
                    artworkPane().frame(width: geometry.size.width / 2)
                    detailsPane.frame(width: geometry.size.width / 2)
                }
            } else {
                portraitCard
            }
        }
        .background(Color(uiColor: .systemBackground))
        .task(id: ReadingRequest(id: artwork.id, retry: readingRetry)) {
            reading = nil
            readingFailed = false
            readingLoading = false
            guard artwork.source == .tretyakov,
                  artwork.id != "tretyakov:Q11824935" else { return }
            readingLoading = true
            defer { readingLoading = false }
            do {
                let result = try await model.details(for: artwork)
                if !Task.isCancelled { reading = result.reading }
            } catch {
                if !Task.isCancelled { readingFailed = true }
            }
        }
        .sensoryFeedback(.success, trigger: favoriteFeedback)
        .sheet(isPresented: $showsGuide) {
            TretyakovGuide(artwork: artwork, images: model.images,
                           reading: reading.flatMap { $0.id == artwork.id ? $0 : nil })
        }
    }

    private func artworkPane(fold: DisplayFold? = nil) -> some View {
        // Center the image against the midpoint of the white gutter while keeping it clear of the fold.
        let halfGutter = fold.map { ($0.end - $0.start) / 2 } ?? 0
        return artworkImage
            .padding(20)
            .padding(fold?.axis == .vertical ? .top : .leading, halfGutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: fold == nil ? .secondarySystemBackground : .systemBackground))
    }

    private var detailsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                cardActions
                    .frame(maxWidth: .infinity, alignment: .trailing)
                artworkDetails
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    private var portraitCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: -panelOverlap - actionSize / 2) {
                imageHeader

                artworkDetails
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, actionSize / 2 + 12)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        UnevenRoundedRectangle(
                            topLeadingRadius: panelOverlap,
                            topTrailingRadius: panelOverlap
                        )
                        .fill(Color(uiColor: .systemBackground))
                    }
                    .padding(.top, actionSize / 2)
                    .overlay(alignment: .topTrailing) {
                        cardActions
                            .padding(.trailing, horizontalPadding)
                    }
                    .zIndex(1)
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .coordinateSpace(name: scrollSpace)
        .scrollBounceBehavior(.always, axes: .vertical)
        .scrollIndicators(.hidden)
    }

    private var artworkDetails: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(artwork.title)
                    .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("artwork-title")
                Text(artwork.author).font(.title3).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 7) {
                if let date = artwork.displayDate, !date.isEmpty {
                    Text(verbatim: date)
                } else {
                    Text("Дата неизвестна")
                }
                Text(location)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            Button("Спросить Третьякова", systemImage: "bubble.left") { showsGuide = true }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("open-tretyakov-guide")

            let article = reading.flatMap { $0.id == artwork.id ? $0 : nil }
            let note = TretyakovCollection.galleryNote(for: artwork)
            let shortOriginal = artwork.originalDescription.split(whereSeparator: \.isWhitespace).count < 7
            let artistContext = article?.kind == .artistWikipedia
            let showFullReading = !artistContext && (shortOriginal || note == TretyakovCollection.collectionNote(for: artwork) || note.isEmpty || article?.kind == .museum)
            if !note.isEmpty || article != nil || artwork.source == .tretyakov {
                VStack(alignment: .leading, spacing: 8) {
                    Text("О картине").font(.headline)
                    if let article, showFullReading {
                        TretyakovReadingText(reading: article).id(article.id)
                    } else if !note.isEmpty {
                        Text(note).fixedSize(horizontal: false, vertical: true).lineSpacing(5)
                    } else if !readingLoading && !readingFailed {
                        Text("Подробная аннотация пока отсутствует в доступных источниках.")
                            .foregroundStyle(.secondary)
                    }
                    if let article, artistContext {
                        Text("О художнике").font(.headline)
                        TretyakovReadingText(reading: article).id(article.id)
                    } else if let article, !showFullReading {
                        DisclosureGroup(article.kind == .wikipedia ? "Подробнее о картине" : "Сведения о произведении") {
                            TretyakovReadingText(reading: article).id(article.id)
                        }
                    }
                    if readingLoading, artwork.id.hasPrefix("tretyakov:Q") {
                        ProgressView("Загружаем аннотацию…").font(.subheadline)
                    }
                    if readingFailed {
                        Button("Повторить загрузку аннотации") { readingRetry += 1 }
                            .font(.subheadline)
                    }
                }
            }
            if artwork.id == "tretyakov:Q11824935" {
                Link("О портрете · Третьяковская галерея", destination: URL(string: "https://my.tretyakov.ru/app/masterpiece/20705")!)
                    .font(.caption)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Link(destination: artwork.sourceURL) {
                    Label("Страница произведения", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44, alignment: .leading)
                }
                if let article {
                    HStack(spacing: 8) {
                        Link(article.kind == .museum ? "Источник аннотации: Третьяковская галерея" : (artistContext ? "О художнике: Википедия" : "Источник аннотации: Википедия"),
                             destination: article.source)
                        if article.kind != .museum {
                            Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                        }
                    }
                    .font(.caption2)
                }
                Text("Изображение: \(artwork.imageRights)")
                if let url = artwork.reproductionURL { Link("Репродукция на Wikimedia Commons", destination: url) }
                Link(artwork.source.displayName, destination: artwork.sourceURL)
                if artwork.translation != nil { Text("Название и аннотация переведены автоматически.") }
                if let credit = artwork.credit { Text(credit) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var cardActions: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 8) {
                actionButtons
            }
        } else {
            actionButtons
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            ShareLink(item: artwork.sourceURL) {
                actionLabel {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                }
            }
            Button {
                let wasFavorite = model.isFavorite(artwork)
                model.toggleFavorite(artwork)
                if !wasFavorite && model.isFavorite(artwork) {
                    favoriteFeedback += 1
                }
            } label: {
                actionLabel {
                    Image(systemName: model.isFavorite(artwork) ? "bookmark.fill" : "bookmark")
                }
            }
            .accessibilityLabel(model.isFavorite(artwork) ? "Удалить из избранного" : "Сохранить в избранное")
            .accessibilityIdentifier("toggle-favorite")
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func actionLabel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let label = content()
            .font(.title3)
            .frame(width: actionSize, height: actionSize)
            .contentShape(Circle())

        if #available(iOS 26, *) {
            label.glassEffect(.regular.interactive(), in: Circle())
        } else {
            label.background(.regularMaterial, in: Circle())
        }
    }

    private var artworkImage: some View {
        ArtworkImage(
            artwork: artwork, width: width, pipeline: model.images,
            open: showImage, offline: model.offline, switchCollection: switchCollection,
            showsLoadingIndicator: showsImageProgress
        )
    }

    private var imageHeader: some View {
        let space = scrollSpace
        let motionReduced = reduceMotion
        return artworkImage
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 20 + panelOverlap)
            .frame(height: imageHeight + panelOverlap)
            .background(Color(uiColor: .secondarySystemBackground))
            .clipped()
            .visualEffect { image, geometry in
                let top = geometry.frame(in: .named(space)).minY
                let pull = max(0, top)
                let height = max(1, geometry.size.height)
                let readingOffset = min(max(0, -top) * 0.30, height * 0.30)
                return image
                    .scaleEffect(motionReduced ? 1 : 1 + pull / height, anchor: .top)
                    .offset(y: motionReduced ? 0 : readingOffset - pull)
            }
    }

    private var location: String {
        if artwork.source == .cleveland {
            return String(localized: "Кливлендский музей искусства · Кливленд, США")
        }
        let parts = [artwork.museumName, artwork.city, artwork.country].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Местонахождение неизвестно") : parts.joined(separator: ", ")
    }
}


private struct TretyakovReadingText: View {
    let reading: TretyakovCollection.Reading
    @State private var translated: String?
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(translated ?? reading.text)
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(5)
            if reading.english && translated == nil {
                Button("Перевести на русский") {
                    if configuration == nil {
                        configuration = .init(source: TranslationService.source, target: TranslationService.target)
                    } else {
                        configuration?.invalidate()
                    }
                }
            }
            if translated != nil {
                Text("Автоматический перевод с английского").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .task {
            if reading.english, await TranslationService().availability() == .installed {
                configuration = .init(source: TranslationService.source, target: TranslationService.target)
            }
        }
        .translationTask(configuration) { session in
            if let result = try? await TranslationService().translate(reading.text, using: session), !Task.isCancelled {
                translated = result
            }
        }
    }
}
