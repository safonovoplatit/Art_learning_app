import SwiftUI

struct ArtworkPracticeView: View {
    let model: GalleryModel

    var body: some View {
        let quizAvailable = ArtworkQuizQuestion.isAvailable(in: model.artworks)

        NavigationStack {
            List {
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
                    .disabled(!ArtworkMatchingView.isAvailable(in: model.artworks))
                    .accessibilityIdentifier("practice-matching")
                } footer: {
                    if !model.artworks.isEmpty && !ArtworkMatchingView.isAvailable(in: model.artworks) {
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
                    .disabled(!ArtworkMatchingView.isAvailable(in: model.artworks))
                    .accessibilityIdentifier("practice-mixed")
                }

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
            .navigationTitle("Практика")
            .navigationBarTitleDisplayMode(.inline)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .id(index)
        .navigationTitle("Квиз")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if questions.isEmpty { startRound() }
        }
    }

    private func questionContent(_ question: ArtworkQuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Вопрос \(index + 1) из \(questions.count)")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(question.kind.prompt)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            ArtworkImage(artwork: question.artwork, width: 843, pipeline: images)
                .id(question.artwork.id)
                .frame(height: 240)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))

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

private struct ArtworkMatchingView: View {
    let artworks: [Artwork]
    let images: ImagePipeline
    var onComplete: ((Bool) -> Void)? = nil
    @State private var madeMistake = false
    @State private var deck: [Artwork] = []
    @State private var paintings: [Artwork] = []
    @State private var titles: [Artwork] = []
    @State private var selected: Artwork.ID?
    @State private var matched = Set<Artwork.ID>()
    @State private var retry = false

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
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if onComplete != nil {
                    Text("Чтобы получить балл, соберите все четыре пары без ошибок.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text("Выберите картину, затем её название.")
                    .font(.system(.headline, design: .serif).weight(.semibold))
                Text("Найдено пар: \(matched.count) из 4")
                ForEach(paintings.indices, id: \.self) { index in
                    let painting = paintings[index]
                    let title = titles[index]
                    HStack(spacing: 12) {
                        Button {
                            selected = painting.id
                            retry = false
                        } label: {
                            ArtworkImage(artwork: painting, width: 843, pipeline: images)
                                .id(painting.id)
                                .frame(maxWidth: .infinity)
                                .frame(height: 108)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(selected == painting.id ? Color.accentColor : .clear, lineWidth: 3)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if matched.contains(painting.id) {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .green)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Картина \(index + 1)")
                        .accessibilityAddTraits(selected == painting.id ? .isSelected : [])
                        .disabled(matched.contains(painting.id))

                        Button {
                            if selected == title.id {
                                matched.insert(title.id)
                                selected = nil
                                retry = false
                                if matched.count == 4 { onComplete?(!madeMistake) }
                            } else {
                                madeMistake = true
                                retry = true
                            }
                        } label: {
                            Text(title.title)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .buttonStyle(.bordered)
                        .disabled(selected == nil || matched.contains(title.id))
                        .opacity(matched.contains(title.id) ? 0.5 : 1)
                    }
                }
                if retry { Text("Попробуйте другое название.").foregroundStyle(.secondary) }
                if matched.count == 4 && onComplete == nil {
                    Button("Следующее задание", action: nextRound).buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Найдите пары")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if paintings.isEmpty { nextRound() } }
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
        madeMistake = false
        paintings = round
        titles = round.shuffled()
        matched.removeAll()
        selected = nil
        retry = false
    }
}

private struct MixedPracticeView: View {
    private enum Kind: CaseIterable { case card, quiz, pairs }
    private enum Exercise {
        case card(Artwork), quiz(ArtworkQuizQuestion), pairs
    }

    let artworks: [Artwork]
    let images: ImagePipeline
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
                    Button("Пройти ещё раз", action: begin).buttonStyle(.borderedProminent)
                }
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
            if correct { score += 1 }
            index += 1
            if index == exercises.count { elapsed = start.duration(to: .now) }
        }
        switch exercise {
        case .card(let artwork):
            ArtworkFlashcardsView(artworks: [artwork], images: images, onGrade: grade)
        case .pairs:
            ArtworkMatchingView(artworks: artworks, images: images, onComplete: grade)
        case .quiz(let question):
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(question.kind.prompt).font(.system(.title2, design: .serif).weight(.semibold))
                    ArtworkImage(artwork: question.artwork, width: 843, pipeline: images)
                        .frame(height: 240)
                    ForEach(question.options, id: \.self) { option in
                        Button { grade(option == question.answer) } label: {
                            Text(option).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding().frame(maxWidth: 640)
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
        elapsed = .zero
        start = .now
    }
}
