import SwiftUI
@preconcurrency import Translation

struct LearningView: View {
    let store: LearningStore
    let images: ImagePipeline
    @State private var catalog: LearningCatalog?
    @State private var loadFailed = false
    @State private var path: [Route] = []
    @State private var search = ""

    private enum Route: Hashable {
        case topic(String)
        case reader(String)
        case exercises(String)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let catalog {
                    course(catalog)
                        .navigationDestination(for: Route.self) { route in
                            destination(for: route, catalog: catalog)
                        }
                } else if loadFailed {
                    ContentUnavailableView {
                        Label("Курс недоступен", systemImage: "book.closed")
                    } description: {
                        Text("Не удалось открыть материалы курса.")
                    } actions: {
                        Link("Открыть на Smarthistory", destination: LearningCatalog.guideURL)
                    }
                } else {
                    ProgressView("Открываем курс…")
                }
            }
            .navigationTitle("Обучение")
            .navigationBarTitleDisplayMode(.large)
        }
        .task {
            if catalog == nil {
                do {
                    catalog = try LearningCatalog.load()
                } catch {
                    loadFailed = true
                }
            }
        }
        .alert("Прогресс обучения", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("Закрыть", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private func course(_ catalog: LearningCatalog) -> some View {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return GeometryReader { geometry in
            if let fold = DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemGroupedBackground)) {
                    List {
                        courseIntroduction(catalog)
                    }
                    .listStyle(.insetGrouped)
                } second: {
                    topicList(catalog, term: term, includesIntroduction: false)
                }
                .modifier(GroupedFoldBackground())
            } else {
                topicList(catalog, term: term, includesIntroduction: true)
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Поиск по материалам")
    }

    private func courseIntroduction(_ catalog: LearningCatalog) -> some View {
        Section {
            LearningStreakRow(store: store)
            overview(catalog)
            if let next = catalog.nextUnread(completed: store.completedArticleIDs,
                                             recentlyOpened: store.recentlyOpenedArticleIDs) {
                NavigationLink(value: Route.reader(next.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.recentlyOpenedArticleIDs.contains(next.id) ||
                             catalog.articles.contains { store.completedArticleIDs.contains($0.id) }
                             ? "Продолжить" : "Начать обучение")
                            .font(.headline)
                        Text(next.title).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
                .accessibilityIdentifier("learning-resume")
            }
        }
    }

    private func topicList(_ catalog: LearningCatalog, term: String, includesIntroduction: Bool) -> some View {
        List {
            if term.isEmpty {
                if includesIntroduction { courseIntroduction(catalog) }
                Section("Темы") {
                    ForEach(catalog.topics) { topic in
                        NavigationLink(value: Route.topic(topic.id)) {
                            topicRow(topic)
                        }
                    }
                }
            } else {
                ForEach(catalog.topics) { topic in
                    let matches = topic.articles.filter { $0.matches(term, topic: topic.title) }
                    if !matches.isEmpty {
                        Section(topic.title) {
                            ForEach(matches) { article in
                                articleLink(article)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if !term.isEmpty && !catalog.topics.contains(where: { topic in
                topic.articles.contains { $0.matches(term, topic: topic.title) }
            }) {
                ContentUnavailableView.search(text: term)
            }
        }
    }

    private func overview(_ catalog: LearningCatalog) -> some View {
        let articles = catalog.articles
        let completed = articles.count { store.completedArticleIDs.contains($0.id) }

        return VStack(alignment: .leading, spacing: 16) {
            if let first = catalog.topics.first, let illustration = LearningIllustration.forTopic(first.id) {
                Image(illustration.asset)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityLabel(illustration.caption)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(catalog.title)
                    .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Курс Smarthistory")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(completed), total: Double(articles.count)) {
                Text("Пройдено \(completed) из \(articles.count)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .tint(.primary)
        }
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func topicRow(_ topic: LearningTopic) -> some View {
        let completed = topic.articles.count { store.completedArticleIDs.contains($0.id) }
        let status = String(localized: "Пройдено \(completed) из \(topic.articles.count)")
        return HStack(spacing: 14) {
            if let illustration = LearningIllustration.forTopic(topic.id) {
                Image(illustration.asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 46)
                    .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 7))
                    .clipShape(.rect(cornerRadius: 7))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(topic.title).font(.headline)
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            if completed == topic.articles.count {
                Spacer(minLength: 4)
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private func topicPage(_ topic: LearningTopic) -> some View {
        GeometryReader { geometry in
            if let fold = DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemGroupedBackground)) {
                    List { topicIntroduction(topic) }
                        .listStyle(.insetGrouped)
                } second: {
                    List { topicMaterials(topic) }
                        .listStyle(.insetGrouped)
                }
                .modifier(GroupedFoldBackground())
            } else {
                List {
                    topicIntroduction(topic)
                    topicMaterials(topic)
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func topicIntroduction(_ topic: LearningTopic) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                if let illustration = LearningIllustration.forTopic(topic.id) {
                    LearningFigure(illustration: illustration)
                }
                Text(topic.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("learning-topic-summary")
            }
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private func topicMaterials(_ topic: LearningTopic) -> some View {
        Section("Материалы") {
            ForEach(topic.articles) { article in
                articleLink(article)
            }
        }
        if let exercises = topic.exercises {
            Section {
                NavigationLink(value: Route.exercises(exercises.id)) {
                    Label("Упражнения с картиной", systemImage: "photo.artframe")
                }
            }
        }
    }

    private func articleLink(_ article: LearningArticle) -> some View {
        let completed = store.completedArticleIDs.contains(article.id)
        return NavigationLink(value: Route.reader(article.id)) {
            HStack(spacing: 12) {
                Image(systemName: completed ? "checkmark.circle.fill" : article.format.icon)
                    .foregroundStyle(completed ? Color.accentColor : .secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(article.title)
                    .padding(.vertical, 5)
            }
        }
        .accessibilityValue(completed ? "Пройдено" : article.format.rawValue)
    }

    @ViewBuilder
    private func destination(for route: Route, catalog: LearningCatalog) -> some View {
        switch route {
        case let .topic(id):
            if let topic = catalog.topics.first(where: { $0.id == id }) {
                topicPage(topic)
            }
        case let .reader(id):
            if let topic = catalog.topics.first(where: { $0.articles.contains { $0.id == id } }),
               let index = topic.articles.firstIndex(where: { $0.id == id }) {
                let next = topic.articles.dropFirst(index + 1).first
                LearningReader(article: topic.articles[index], topic: topic.title, next: next,
                               store: store, images: images) { nextID in
                    guard path.last == .reader(id) else { return }
                    path[path.count - 1] = .reader(nextID)
                }
                .id(id)
            }
        case let .exercises(id):
            if let section = LearningExercises.sections.first(where: { $0.id == id }) {
                LearningExercisePage(section: section, store: store)
            }
        }
    }
}

private struct LearningStreakRow: View {
    let store: LearningStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastRefresh = Date.now

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let streak = store.streak(at: .now, calendar: calendar)

        HStack(alignment: .top, spacing: 12) {
            Image(systemName: streak.completedToday ? "calendar.badge.checkmark" : "calendar")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Серия занятий").font(.subheadline.weight(.semibold))
                Text(streak.dayCountLabel)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .accessibilityIdentifier("learning-streak-count")
                Text(streak.completedToday
                     ? "Сегодняшнее занятие засчитано."
                     : "Отметьте материал как пройденный, чтобы засчитать сегодня.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { lastRefresh = .now }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            lastRefresh = .now
        }
        .task(id: lastRefresh) {
            let now = Date.now
            guard let midnight = calendar.dateInterval(of: .day, for: now)?.end else { return }
            try? await Task.sleep(for: .seconds(midnight.timeIntervalSince(now)))
            if !Task.isCancelled { lastRefresh = .now }
        }
    }
}

private struct LearningFigure: View {
    let illustration: LearningIllustration

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(illustration.asset)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)

            Text(illustration.caption).font(.footnote.weight(.medium))
            if !illustration.credit.isEmpty {
                Text(illustration.credit).font(.caption).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { credits }
                VStack(alignment: .leading, spacing: 0) { credits }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
    }

    @ViewBuilder private var credits: some View {
        Link("Источник", destination: illustration.source)
            .accessibilityLabel("Источник иллюстрации")
        ForEach(illustration.licenses) { license in
            Link(license.title, destination: license.url)
        }
    }
}

struct LearningReadingTitle: View {
    let title: AttributedString
    let format: LearningArticle.Format

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(format.rawValue, systemImage: format.icon)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("learning-reader-title")
        }
    }
}

private struct LearningReader: View {
    let article: LearningArticle
    let topic: String
    let next: LearningArticle?
    let store: LearningStore
    let images: ImagePipeline
    let openNext: (String) -> Void
    @State private var mode: ReadingMode = .russian

    private enum ReadingMode { case russian, original }
    private var completed: Bool { store.completedArticleIDs.contains(article.id) }

    var body: some View {
        GeometryReader { geometry in
            if let fold = DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemBackground)) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(article.title)
                                .font(.system(.title2, design: .serif).weight(.semibold))
                            languagePicker
                            footer
                        }
                        .padding(20)
                    }
                    .background(Color(uiColor: .secondarySystemBackground))
                } second: {
                    articleBody(includesFooter: false)
                }
            } else {
                VStack(spacing: 0) {
                    languagePicker
                    articleBody(includesFooter: true)
                }
            }
        }
        .navigationTitle(topic)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task(id: article.id) { store.open(article.id) }
    }

    private var languagePicker: some View {
        Picker("Вид материала", selection: $mode) {
            Text("На русском").tag(ReadingMode.russian)
            Text("Оригинал").tag(ReadingMode.original)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityIdentifier("learning-reader-mode")
    }

    private func articleBody(includesFooter: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let document = SmarthistoryDocument.article(at: article.original) {
                    SmarthistoryPage(document: document, russianTitle: article.title,
                                     format: article.format, images: images,
                                     russian: mode == .russian)
                    if includesFooter { footer }
                } else {
                    ContentUnavailableView {
                        Label("Материал недоступен", systemImage: "doc.text")
                    } actions: {
                        Link("Открыть оригинал", destination: article.original)
                        if let next { Button("Следующий материал") { openNext(next.id) } }
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Link(destination: article.original) {
                    Label("Источник на Smarthistory", systemImage: "arrow.up.right")
                }
                ForEach(article.additionalSources) { source in
                    Link(source.title, destination: source.url)
                }
            }
            .font(.subheadline)

            VStack(spacing: 10) {
                Button {
                    store.toggleCompletion(article.id)
                } label: {
                    Label(completed ? "Пройдено" : "Отметить как пройденное",
                          systemImage: completed ? "checkmark.circle.fill" : "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(completed ? .secondary : .accentColor)
                .accessibilityHint(completed ? "Снимает отметку о прохождении" : "Сохраняет отметку о прохождении")
                .accessibilityIdentifier("learning-completion")
                if let next {
                    Button {
                        openNext(next.id)
                    } label: {
                        VStack(spacing: 4) {
                            Label("Следующий материал", systemImage: "arrow.right")
                                .font(.subheadline.weight(.semibold))
                            Text(next.title)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("learning-next")
                }
            }
            .controlSize(.large)
        }
    }
}

private struct LearningExercisePage: View {
    let section: LearningExercises.Section
    let store: LearningStore

    var body: some View {
        List {
            Section {
                Image(section.asset)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                Link(destination: section.museumURL) {
                    Text("\(section.credit) · Cleveland Museum of Art, CC0")
                        .font(.caption)
                }
            }
            Section("Задания") {
                ForEach(section.lessons) { lesson in
                    let progressID = "\(section.id):\(lesson.id)"
                    let completed = store.completedArticleIDs.contains(progressID)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(lesson.title).font(.headline)
                        Text(lesson.text)
                        Button {
                            store.toggleCompletion(progressID)
                        } label: {
                            Label(completed ? "Пройдено" : "Отметить как пройденное",
                                  systemImage: completed ? "checkmark.circle.fill" : "circle")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityHint(completed ? "Снимает отметку о прохождении" : "Сохраняет отметку о прохождении")
                    }
                    .padding(.vertical, 6)
                }
            }
            ClevelandArtworkNotesSection(accession: section.accession, bundledNotes: section.notes)
                .id(section.accession)
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Упражнения")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ClevelandArtworkNotesSection: View {
    let accession: String
    let bundledNotes: ClevelandArtworkNotes
    @State private var refreshedNotes: ClevelandArtworkNotes?
    @State private var translation: TranslationSession.Configuration?

    var body: some View {
        let notes = refreshedNotes ?? bundledNotes
        Section {
            if let description = notes.description {
                Text(description)
                    .accessibilityIdentifier("learning-artwork-description")
            }
            if let fact = notes.fact {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Интересный факт").font(.headline)
                    Text(fact)
                        .accessibilityIdentifier("learning-artwork-fact")
                }
            }
        } header: {
            Text("О картине")
        } footer: {
            Text("Cleveland Museum of Art · Open Access")
        }
        .task {
            if await TranslationService().availability() == .installed, !Task.isCancelled {
                translation = .init(source: TranslationService.source, target: TranslationService.target)
            }
        }
        .translationTask(translation) { session in
            if let result = try? await translatedMuseumNotes(using: session), !Task.isCancelled {
                refreshedNotes = result
            }
        }
    }

    private func translatedMuseumNotes(using session: TranslationSession) async throws -> ClevelandArtworkNotes {
        let source = try await ClevelandAPI().notes(for: accession)
        let service = TranslationService()
        var description = bundledNotes.description
        var fact = bundledNotes.fact
        if let text = source.description {
            let translated = try await service.translate(text, using: session)
            if !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { description = translated }
        }
        if let text = source.fact {
            let translated = try await service.translate(text, using: session)
            if !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fact = translated }
        }
        return ClevelandArtworkNotes(description: description, fact: fact)
    }
}
