import SwiftUI

struct TretyakovGuideContent {
    static let lessonID = "https://smarthistory.org/light-and-shadow/"

    let artwork: Artwork
    let reading: TretyakovCollection.Reading?

    var annotation: String? {
        if let reading, reading.id == artwork.id, reading.kind == .museum, !reading.english,
           let text = MuseumText.plain(reading.text) {
            return text
        }
        let note = TretyakovCollection.galleryNote(for: artwork)
        guard note != TretyakovCollection.collectionNote(for: artwork),
              artwork.translation != nil || !artwork.needsAnnotationTranslation else { return nil }
        return MuseumText.plain(note)
    }

    var museumURL: URL {
        if let reading, reading.id == artwork.id, reading.kind == .museum { return reading.source }
        if artwork.id == "tretyakov:Q11824935",
           let portrait = URL(string: "https://my.tretyakov.ru/app/masterpiece/20705") { return portrait }
        return artwork.sourceURL
    }

    var observation: String {
        switch artwork.id {
        case "tretyakov:8395":
            return "Сравните светлое оперение с сумерками вокруг. Затем проследите, где перья переходят в складки платья. На какой границе ваш взгляд задерживается?"
        case "tretyakov:8390":
            return "Посмотрите на ближайший ствол, а затем на стволы вдали. Где видны самые резкие границы света и тени? Как разница помогает почувствовать глубину леса?"
        case "tretyakov:Q11824935":
            return "Начните с красного отворота халата и проследите, как взгляд возвращается к лицу. Что вы замечаете на светлом фоне раньше всего, когда смотрите снова?"
        default:
            if artwork.genre?.localizedStandardContains("пейзаж") == true {
                return "Сравните ближайшую к вам часть пейзажа с дальней. Где переходы от светлого к тёмному заметнее? Помогает ли это почувствовать глубину?"
            }
            return "Вернитесь к детали, которую заметили первой. Сравните её освещённость с соседним участком. Что притягивает взгляд сильнее — сам свет или граница с тенью?"
        }
    }
}

struct TretyakovGuide: View {
    let artwork: Artwork
    let images: ImagePipeline
    let reading: TretyakovCollection.Reading?
    @Environment(LearningStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var question: Question?
    @State private var catalog: LearningCatalog?

    private enum Question: String, CaseIterable {
        case observe = "На что посмотреть?"
        case facts = "Что известно о картине?"
        case exercise = "Дай задание на минуту"

        var icon: String {
            switch self {
            case .observe: "eye"
            case .facts: "book.closed"
            case .exercise: "timer"
            }
        }
    }

    private var content: TretyakovGuideContent { .init(artwork: artwork, reading: reading) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        introduction
                        VStack(spacing: 8) {
                            ForEach(Question.allCases, id: \.self) { option in
                                Button {
                                    question = option
                                } label: {
                                    Label(option.rawValue, systemImage: option.icon)
                                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                                        .multilineTextAlignment(.leading)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityAddTraits(question == option ? .isSelected : [])
                            }
                        }
                        if let question {
                            answer(to: question).id("guide-answer")
                        }
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(22)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: question) { _, selected in
                    if selected != nil { proxy.scrollTo("guide-answer", anchor: .top) }
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Третьяков")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .task {
            if catalog == nil { catalog = try? LearningCatalog.load() }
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

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 14) {
            ArtworkImage(artwork: artwork, width: 480, pipeline: images)
                .frame(height: 140)
            Text(artwork.title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Куда вы посмотрели первым? Давайте разберёмся, чем художник привлёк ваше внимание.")
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }

    private func answer(to question: Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(question.rawValue)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("tretyakov-guide-answer")
            switch question {
            case .observe:
                Text(content.observation)
                if let topic = catalog?.topics.first(where: { topic in
                    topic.articles.contains { $0.id == TretyakovGuideContent.lessonID }
                }), let article = topic.articles.first(where: { $0.id == TretyakovGuideContent.lessonID }) {
                    NavigationLink {
                        LearningReader(article: article, topic: topic.title, next: nil, store: store,
                                       images: images, openNext: { _ in })
                    } label: {
                        Label(article.title, systemImage: "book")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("tretyakov-guide-lesson")
                }
            case .facts:
                Text([artwork.author, artwork.displayDate, artwork.museumName ?? artwork.source.displayName]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(content.annotation ?? "Подробной аннотации на русском пока нет. Сведения о работе можно уточнить в источнике.")
                Link(destination: content.museumURL) {
                    Label(content.museumURL.host?.hasSuffix("wikidata.org") == true
                          ? "Запись о произведении" : "Страница произведения в музее",
                          systemImage: "arrow.up.right")
                }
                if content.museumURL.host?.hasSuffix("wikidata.org") == true,
                   let museum = URL(string: "https://my.tretyakov.ru/") {
                    Link("Коллекция Третьяковской галереи", destination: museum)
                }
            case .exercise:
                Text("Первые 20 секунд смотрите на выбранную вами деталь в «\(artwork.title)». Ещё 20 секунд ищите участок, который заметно светлее или темнее. В оставшееся время переведите взгляд между ними и сформулируйте одним предложением, что изменилось в вашем впечатлении о картине.")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}
