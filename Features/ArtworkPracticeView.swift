import SwiftUI

struct ArtworkPracticeView: View {
    let model: GalleryModel

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if let fold = DisplayFold(in: geometry) {
                    FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemGroupedBackground)) {
                        List {
                            recallExercises
                            availability
                        }
                        .listStyle(.insetGrouped)
                    } second: {
                        List {
                            matchingExercises
                        }
                        .listStyle(.insetGrouped)
                    }
                    .modifier(GroupedFoldBackground())
                } else {
                    List {
                        recallExercises
                        matchingExercises
                        availability
                    }
                }
            }
            .navigationTitle("Практика")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private var recallExercises: some View {
        let quizAvailable = ArtworkQuizQuestion.isAvailable(in: model.artworks)
        Section {
            NavigationLink {
                ArtworkQuizView(artworks: model.artworks, images: model.images)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Квиз", systemImage: "questionmark.circle").font(.headline)
                    Text("Угадайте название, автора или жанр картины по изображению.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(!quizAvailable)
            .accessibilityIdentifier("practice-quiz")
        } footer: {
            if !quizAvailable, !model.artworks.isEmpty {
                Text("Для квиза нужны хотя бы две картины с разными названиями, авторами или жанрами.")
            }
        }

        Section {
            NavigationLink {
                ArtworkFlashcardsView(artworks: model.artworks, images: model.images)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Карточки", systemImage: "rectangle.on.rectangle").font(.headline)
                    Text("Вспомните название и автора. Переверните карточку, чтобы проверить себя.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(model.artworks.isEmpty)
            .accessibilityIdentifier("practice-flashcards")
        }
    }

    @ViewBuilder private var matchingExercises: some View {
        let matchingAvailable = ArtworkMatchingView.isAvailable(in: model.artworks)
        Section {
            NavigationLink {
                ArtworkMatchingView(artworks: model.artworks, images: model.images)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Найдите пары", systemImage: "square.grid.2x2").font(.headline)
                    Text("Соедините четыре картины с их названиями.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .disabled(!matchingAvailable)
            .accessibilityIdentifier("practice-matching")
        } footer: {
            if !model.artworks.isEmpty && !matchingAvailable {
                Text("Для задания нужны четыре картины с разными названиями.")
            }
        }

        Section {
            NavigationLink {
                MixedPracticeView(artworks: model.artworks, images: model.images)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Смешанное занятие", systemImage: "shuffle").font(.headline)
                    Text("Пять заданий: карточки, квиз и пары. В конце — ваш результат и время.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .disabled(!matchingAvailable)
            .accessibilityIdentifier("practice-mixed")
        }
    }

    @ViewBuilder private var availability: some View {
        if model.artworks.isEmpty {
            Section {
                if model.failure == nil &&
                    (!model.restored || model.loading || (!model.attemptedInitialLoad && model.nextPage != nil)) {
                    ProgressView("Загружаем картины…")
                } else if model.failure != nil {
                    Text("Не удалось загрузить картины для практики.")
                    Button("Повторить") { Task { await model.load(retry: true) } }
                } else {
                    Text("В коллекции пока нет картин для практики.")
                }
            }
        }
    }
}

struct ArtworkQuizQuestion {
    enum Kind: CaseIterable {
        case title, artist, genre

        var prompt: LocalizedStringKey {
            switch self {
            case .title: "Как называется эта картина?"
            case .artist: "Кто написал эту картину?"
            case .genre: "К какому жанру относится эта картина?"
            }
        }

        func answer(for artwork: Artwork) -> String? {
            let answer: String?
            switch self {
            case .title: answer = artwork.title
            case .artist: answer = artwork.originalArtist == nil ? nil : artwork.author
            case .genre: answer = artwork.genre
            }
            guard let answer = answer?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !answer.isEmpty else { return nil }
            return answer
        }
    }

    let kind: Kind
    let artwork: Artwork
    let answer: String
    let options: [String]

    static func isAvailable(in artworks: [Artwork]) -> Bool {
        Kind.allCases.contains { kind in
            let answers = artworks.lazy.compactMap { kind.answer(for: $0)?.lowercased() }
            guard let first = answers.first else { return false }
            return answers.contains { $0 != first }
        }
    }

    static func round(from artworks: [Artwork]) -> [Self] {
        var pools = Kind.allCases.compactMap { kind -> RoundPool? in
            let candidates = artworks.compactMap { artwork in
                kind.answer(for: artwork).map { (artwork: artwork, answer: $0) }
            }
            var seen = Set<String>()
            let answers = candidates.map(\.answer).filter { seen.insert($0.lowercased()).inserted }
            guard answers.count >= 2 else { return nil }
            return RoundPool(kind: kind, candidates: candidates.shuffled(), answers: answers)
        }

        let questionLimit = min(10, max(artworks.count, pools.count))
        var questions: [Self] = []
        var usedArtworks = Set<Artwork.ID>()
        while questions.count < questionLimit, !pools.isEmpty {
            for poolIndex in pools.indices where questions.count < questionLimit {
                let candidates = pools[poolIndex].candidates
                guard let candidateIndex = candidates.lastIndex(where: { !usedArtworks.contains($0.artwork.id) })
                    ?? candidates.indices.last else { continue }
                let candidate = candidates[candidateIndex]
                let answerKey = candidate.answer.lowercased()
                pools[poolIndex].candidates.removeAll { $0.answer.lowercased() == answerKey }
                let alternatives = pools[poolIndex].answers.shuffled().lazy
                    .filter { $0.lowercased() != answerKey }.prefix(3)
                questions.append(Self(kind: pools[poolIndex].kind, artwork: candidate.artwork,
                                      answer: candidate.answer, options: ([candidate.answer] + alternatives).shuffled()))
                usedArtworks.insert(candidate.artwork.id)
            }
            pools.removeAll { $0.candidates.isEmpty }
        }
        return questions
    }

    private struct RoundPool {
        let kind: Kind
        var candidates: [(artwork: Artwork, answer: String)]
        let answers: [String]
    }
}

private struct ArtworkQuizView: View {
    let artworks: [Artwork]
    let images: ImagePipeline
    @State private var questions: [ArtworkQuizQuestion] = []
    @State private var index = 0
    @State private var selectedAnswer: String?
    @State private var score = 0

    var body: some View {
        Group {
            if questions.indices.contains(index) {
                questionContent(questions[index])
            } else if !questions.isEmpty {
                ContentUnavailableView {
                    Label("Квиз завершён", systemImage: "checkmark.circle")
                } description: {
                    Text("Верных ответов: \(score) из \(questions.count)")
                } actions: {
                    Button("Сыграть ещё раз", action: startRound)
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Готовим вопросы…")
            }
        }
        .id(index)
        .navigationTitle("Квиз")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if questions.isEmpty { startRound() }
        }
    }

    private func questionContent(_ question: ArtworkQuizQuestion) -> some View {
        ArtworkQuestionLayout(artwork: question.artwork, images: images) {
            Text("Вопрос \(index + 1) из \(questions.count)")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(question.kind.prompt)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        } answers: {
            ForEach(question.options, id: \.self) { option in
                answerButton(option, correctAnswer: question.answer)
            }

            if let selectedAnswer {
                Text(selectedAnswer == question.answer ? "Верно!" : "Правильный ответ: \(question.answer)")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quiz-result")

                Button(index + 1 == questions.count ? "Показать результат" : "Следующий вопрос") {
                    index += 1
                    self.selectedAnswer = nil
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("quiz-next")
            }
        }
    }

    private func answerButton(_ option: String, correctAnswer: String) -> some View {
        let correct = selectedAnswer != nil && option == correctAnswer
        let incorrect = selectedAnswer == option && !correct

        return Button {
            guard selectedAnswer == nil else { return }
            selectedAnswer = option
            if option == correctAnswer { score += 1 }
        } label: {
            HStack(spacing: 8) {
                Text(option)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if correct || incorrect {
                    Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(correct ? Color.green : Color.red)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .disabled(selectedAnswer != nil)
        .accessibilityIdentifier("quiz-answer")
        .accessibilityValue(correct ? "Правильный ответ" : incorrect ? "Ваш ответ, неверно" : "")
    }

    private func startRound() {
        questions = ArtworkQuizQuestion.round(from: artworks)
        index = 0
        selectedAnswer = nil
        score = 0
    }
}

private struct ArtworkQuestionLayout<Prompt: View, Answers: View>: View {
    let artwork: Artwork
    let images: ImagePipeline
    @ViewBuilder let prompt: () -> Prompt
    @ViewBuilder let answers: () -> Answers

    var body: some View {
        GeometryReader { geometry in
            if let fold = DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size) {
                    picture.padding(20)
                } second: {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            prompt()
                            answers()
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        prompt()
                        picture.frame(height: 240)
                        answers()
                    }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var picture: some View {
        ArtworkImage(artwork: artwork, width: 843, pipeline: images)
            .id(artwork.id)
            .padding(8)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct ArtworkMatchingView: View {
    let artworks: [Artwork]
    let images: ImagePipeline
    var onComplete: ((Bool) -> Void)? = nil
    var onMismatch: ((Artwork, String) -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mistakeCount = 0
    @State private var roundNumber = 0
    @State private var deck: [Artwork] = []
    @State private var paintings: [Artwork] = []
    @State private var titles: [Artwork] = []
    @State private var selected: Artwork.ID?
    @State private var matched = Set<Artwork.ID>()
    @State private var selectedTitle: Artwork.ID?
    @State private var wrongPainting: Artwork.ID?
    @State private var wrongTitle: Artwork.ID?
    private let initialInstruction: LocalizedStringKey = "Выберите картину и её название в любом порядке."

    private enum TileState: Equatable {
        case available, selected, matched, incorrect

        var symbol: String {
            switch self {
            case .available: "circle"
            case .selected: "circle.inset.filled"
            case .matched: "checkmark.circle.fill"
            case .incorrect: "xmark.circle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .available: Color(uiColor: .tertiaryLabel)
            case .selected: .accentColor
            case .matched: .green
            case .incorrect: .red
            }
        }

        var accessibilityValue: Text {
            switch self {
            case .available: Text("")
            case .selected: Text("Выбрано")
            case .matched: Text("Пара найдена")
            case .incorrect: Text("Попробуйте ещё раз")
            }
        }
    }

    static func isAvailable(in artworks: [Artwork]) -> Bool {
        var seen = Set<String>()
        for artwork in artworks {
            if let title = ArtworkQuizQuestion.Kind.title.answer(for: artwork) {
                seen.insert(title.lowercased())
                if seen.count == 4 { return true }
            }
        }
        return false
    }

    var body: some View {
        GeometryReader { geometry in
            if let fold = DisplayFold(in: geometry) {
                let background = Color(uiColor: .systemGroupedBackground)
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: background) {
                    VStack(spacing: 0) {
                        header(showsBackground: false)
                        ScrollView {
                            paintingGrid(columns: fold.axis == .vertical ? 4 : 2).padding(20)
                        }
                    }
                } second: {
                    ScrollView {
                        titleList.padding(20)
                    }
                    .id(roundNumber)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if roundComplete { completionButton }
                    }
                }
                .modifier(GroupedFoldBackground())
            } else {
                compactBoard
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Найдите пары")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if paintings.isEmpty { nextRound() } }
        .sensoryFeedback(.success, trigger: matched.count) { previous, current in current > previous }
        .sensoryFeedback(.error, trigger: mistakeCount) { previous, current in current > previous }
    }

    private func header(showsBackground: Bool = true) -> some View {
        VStack(spacing: 0) {
            progressHeader
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .background(showsBackground ? Color(uiColor: .secondarySystemGroupedBackground) : .clear)
            if showsBackground { Divider() }
        }
    }

    private var compactBoard: some View {
        VStack(spacing: 0) {
            header()

            ScrollView {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        stackedBoard
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 22) {
                                paintingGrid()
                                titleList
                            }
                            .frame(minWidth: 620)
                            stackedBoard
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .id(roundNumber)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if roundComplete {
                    completionButton
                }
            }
        }
    }

    private var roundComplete: Bool { !paintings.isEmpty && matched.count == paintings.count }

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Собрано пар").font(.subheadline.weight(.semibold))
                    Spacer()
                    progressCount
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Собрано пар").font(.subheadline.weight(.semibold))
                    progressCount
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("matching-progress")

            HStack(spacing: 5) {
                ForEach(paintings.indices, id: \.self) { index in
                    Capsule()
                        .fill(index < matched.count ? Color.green : Color(uiColor: .tertiarySystemFill))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)

            ZStack(alignment: .topLeading) {
                Text(initialInstruction)
                    .hidden()
                    .accessibilityHidden(true)
                Text(instruction)
                    .accessibilityIdentifier("matching-instruction")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if onComplete != nil && !roundComplete {
                Text("Соберите все пары без ошибок, чтобы получить балл.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var progressCount: some View {
        Text("\(matched.count) из \(paintings.count)")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    private var instruction: LocalizedStringKey {
        if roundComplete { return "Все пары найдены!" }
        if wrongPainting != nil { return "Попробуйте другую пару." }
        if selected != nil { return "Теперь выберите название." }
        if selectedTitle != nil { return "Теперь выберите картину." }
        return initialInstruction
    }

    private var stackedBoard: some View {
        VStack(alignment: .leading, spacing: 18) {
            paintingGrid()
            titleList
        }
    }

    private func paintingGrid(columns: Int = 2) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Картины").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: columns), spacing: 9) {
                ForEach(Array(paintings.enumerated()), id: \.element.id) { index, painting in
                    let state = tileState(for: painting.id, selection: selected, mistake: wrongPainting)
                    Button {
                        choose(painting.id, isTitle: false)
                    } label: {
                        ArtworkImage(artwork: painting, width: 843, pipeline: images)
                            .accessibilityHidden(true)
                            .frame(height: 90)
                            .padding(8)
                            .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
                            .padding(5)
                            .modifier(TileSurface(state: state, animate: !reduceMotion))
                            .overlay(alignment: .topTrailing) {
                                if state != .available {
                                    Image(systemName: state.symbol)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(state.tint)
                                        .padding(5)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .circle)
                                        .padding(6)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(state == .matched)
                    .accessibilityLabel("Картина \(index + 1)")
                    .accessibilityValue(state.accessibilityValue)
                    .accessibilityAddTraits(state == .selected ? .isSelected : [])
                    .accessibilityIdentifier("matching-painting-\(painting.id)")
                }
            }
        }
    }

    private var titleList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Названия").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(titles) { title in
                let state = tileState(for: title.id, selection: selectedTitle, mistake: wrongTitle)
                Button {
                    choose(title.id, isTitle: true)
                } label: {
                    HStack(spacing: 10) {
                        Text(title.title)
                            .font(.system(.body, design: .serif).weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: state.symbol)
                            .foregroundStyle(state.tint)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(minHeight: 46)
                    .modifier(TileSurface(state: state, animate: !reduceMotion))
                }
                .buttonStyle(.plain)
                .disabled(state == .matched)
                .accessibilityValue(state.accessibilityValue)
                .accessibilityAddTraits(state == .selected ? .isSelected : [])
                .accessibilityIdentifier("matching-title-\(title.id)")
            }
        }
    }

    private var completionButton: some View {
        Button {
            if let onComplete { onComplete(mistakeCount == 0) } else { nextRound() }
        } label: {
            Label(onComplete == nil ? "Новый раунд" : "Дальше", systemImage: "arrow.right")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .accessibilityIdentifier("matching-continue")
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func tileState(for id: Artwork.ID, selection: Artwork.ID?, mistake: Artwork.ID?) -> TileState {
        if matched.contains(id) { return .matched }
        if mistake == id { return .incorrect }
        if selection == id { return .selected }
        return .available
    }

    private struct TileSurface: ViewModifier {
        let state: TileState
        let animate: Bool

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 14)
            content
                .background {
                    shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                        .overlay { shape.fill(state.tint.opacity(state == .available ? 0 : 0.12)) }
                }
                .overlay {
                    shape.strokeBorder(state.tint.opacity(state == .available ? 0.25 : 0.85),
                                       lineWidth: state == .available ? 1 : 2)
                        .allowsHitTesting(false)
                }
                .contentShape(shape)
                .animation(animate ? .easeInOut(duration: 0.18) : nil, value: state)
        }
    }

    private func choose(_ id: Artwork.ID, isTitle: Bool) {
        wrongPainting = nil
        wrongTitle = nil
        if isTitle { selectedTitle = selectedTitle == id ? nil : id }
        else { selected = selected == id ? nil : id }
        guard let painting = selected, let title = selectedTitle else { return }
        if painting == title {
            matched.insert(painting)
        } else {
            wrongPainting = painting
            wrongTitle = title
            mistakeCount += 1
            if let work = paintings.first(where: { $0.id == painting }),
               let answer = titles.first(where: { $0.id == title }) {
                onMismatch?(work, answer.title)
            }
        }
        selected = nil
        selectedTitle = nil
    }

    private func nextRound() {
        var round: [Artwork] = []
        var seen = Set<String>()
        // Finish the current deck before drawing from a freshly shuffled collection.
        while round.count < 4 {
            if deck.isEmpty {
                guard Self.isAvailable(in: artworks) else { return }
                deck = artworks.shuffled()
            }
            let artwork = deck.removeLast()
            if let title = ArtworkQuizQuestion.Kind.title.answer(for: artwork),
               seen.insert(title.lowercased()).inserted {
                round.append(artwork)
            }
        }
        mistakeCount = 0
        roundNumber += 1
        paintings = round
        titles = round.shuffled()
        matched.removeAll()
        selected = nil
        selectedTitle = nil
        wrongPainting = nil
        wrongTitle = nil
    }
}

private struct MixedPracticeView: View {
    private enum Kind: CaseIterable { case card, quiz, pairs }
    private enum Exercise {
        case card(Artwork), quiz(ArtworkQuizQuestion), pairs
    }

    let artworks: [Artwork]
    let images: ImagePipeline
    private struct Mistake: Identifiable {
        let id = UUID()
        let work: Artwork
        let detail: String
    }
    @State private var mistakes: [Mistake] = []
    @State private var quizChoice: String?
    @State private var showMistakes = false
    @State private var exercises: [Exercise] = []
    @State private var index = 0
    @State private var score = 0
    @State private var start = ContinuousClock.now
    @State private var elapsed: Duration = .zero

    var body: some View {
        VStack {
            if exercises.indices.contains(index) {
                Text("Задание \(index + 1) из \(exercises.count)")
                    .font(.subheadline).foregroundStyle(.secondary)
                exerciseView(exercises[index], position: index)
                    .id(index)
            } else if !exercises.isEmpty {
                ContentUnavailableView {
                    Label("Занятие завершено", systemImage: "checkmark.circle")
                } description: {
                    VStack(spacing: 8) {
                        Text("Верно выполнено: \(score) из \(exercises.count)")
                        Text("Время: \(elapsed.formatted(.time(pattern: .minuteSecond)))")
                    }
                } actions: {
                    if !mistakes.isEmpty {
                        Button("Посмотреть ошибки") { showMistakes = true }
                    }
                    Button("Пройти ещё раз", action: begin).buttonStyle(.borderedProminent)
                }
            }
        }
        .sheet(isPresented: $showMistakes) {
            NavigationStack {
                List(mistakes) { mistake in
                    HStack {
                        ArtworkImage(artwork: mistake.work, width: 600, pipeline: images)
                            .frame(width: 80, height: 80)
                        VStack(alignment: .leading) {
                            Text(mistake.work.title).font(.headline)
                            Text(mistake.detail)
                        }
                    }
                }
                .navigationTitle("Разбор ошибок")
                .toolbar { Button("Готово") { showMistakes = false } }
            }
        }
        .navigationTitle("Смешанное занятие")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if exercises.isEmpty { begin() } }
    }

    @ViewBuilder
    private func exerciseView(_ exercise: Exercise, position: Int) -> some View {
        let grade: (Bool) -> Void = { correct in
            guard index == position else { return }
            quizChoice = nil
            if correct { score += 1 }
            index += 1
            if index == exercises.count { elapsed = start.duration(to: .now) }
        }
        switch exercise {
        case .card(let artwork):
            ArtworkFlashcardsView(artworks: [artwork], images: images, onGrade: { correct in
                if !correct { mistakes.append(Mistake(work: artwork, detail: artwork.author)) }
                grade(correct)
            })
        case .pairs:
            ArtworkMatchingView(artworks: artworks, images: images, onComplete: grade, onMismatch: { work, choice in
                mistakes.append(Mistake(work: work, detail: "Выбрано: " + choice))
            })
        case .quiz(let question):
            ArtworkQuestionLayout(artwork: question.artwork, images: images) {
                Text(question.kind.prompt).font(.system(.title2, design: .serif).weight(.semibold))
            } answers: {
                    ForEach(question.options, id: \.self) { option in
                        Button { quizChoice = option } label: {
                            Text(option).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(quizChoice != nil)
                    }
                    if let choice = quizChoice {
                        Text(choice == question.answer ? "Верно!" : "Ваш ответ: \(choice)\nПравильный ответ: \(question.answer)")
                        Button("Дальше") {
                            if choice != question.answer {
                                mistakes.append(Mistake(work: question.artwork, detail: "Ваш ответ: \(choice)\nПравильный ответ: \(question.answer)"))
                            }
                            grade(choice == question.answer)
                        }.buttonStyle(.borderedProminent)
                    }
            }
            .navigationTitle("Квиз")
        }
    }

    private func begin() {
        var kinds = Kind.allCases
        // Include each format once, then draw the two extra formats independently.
        kinds += (0..<2).compactMap { _ in Kind.allCases.randomElement() }
        var cards = artworks.shuffled()
        var questions = ArtworkQuizQuestion.round(from: artworks)
        exercises = kinds.shuffled().compactMap { kind in
            switch kind {
            case .card: return cards.popLast().map(Exercise.card)
            case .quiz: return questions.popLast().map(Exercise.quiz)
            case .pairs: return .pairs
            }
        }
        index = 0
        score = 0
        mistakes.removeAll()
        quizChoice = nil
        elapsed = .zero
        start = .now
    }
}
