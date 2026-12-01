#if ART_GALLERY_TEST_TARGET
import XCTest

final class GalleryUITests: XCTestCase {
    @MainActor
    func testTretyakovGuideOpensLessonAndCreditsLearningDay() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        let openGuide = app.buttons["open-tretyakov-guide"].firstMatch
        XCTAssertTrue(app.staticTexts["artwork-title"].firstMatch.waitForExistence(timeout: 8))
        for _ in 0..<4 where !openGuide.isHittable { app.swipeUp() }
        XCTAssertTrue(openGuide.isHittable)
        openGuide.tap()

        let facts = app.buttons["Что известно о картине?"]
        XCTAssertTrue(facts.waitForExistence(timeout: 5))
        facts.tap()
        let answer = app.staticTexts["tretyakov-guide-answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertEqual(answer.label, "Что известно о картине?")

        let exercise = app.buttons["Дай задание на минуту"]
        for _ in 0..<3 where !exercise.isHittable { app.swipeDown() }
        exercise.tap()
        XCTAssertEqual(answer.label, "Дай задание на минуту")

        let observe = app.buttons["На что посмотреть?"]
        for _ in 0..<3 where !observe.isHittable { app.swipeDown() }
        observe.tap()
        let lesson = app.buttons["tretyakov-guide-lesson"]
        for _ in 0..<3 where !lesson.isHittable { app.swipeUp() }
        XCTAssertTrue(lesson.isHittable)
        lesson.tap()
        let title = app.staticTexts["learning-reader-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Свет и тень")

        let completion = app.buttons["learning-completion"]
        for _ in 0..<14 where !completion.isHittable { app.swipeUp() }
        XCTAssertTrue(completion.isHittable)
        completion.tap()
        XCTAssertEqual(completion.label, "Пройдено")

        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Закрыть"].tap()
        app.buttons["Обучение"].tap()
        let streak = app.staticTexts["learning-streak-count"]
        XCTAssertTrue(streak.waitForExistence(timeout: 5))
        XCTAssertEqual(streak.label, "1 день")
    }

    @MainActor
    func testExerciseArtworkNotesAppearInRussian() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        let learning = app.buttons["Обучение"]
        XCTAssertTrue(learning.waitForExistence(timeout: 8))
        learning.tap()
        XCTAssertTrue(app.buttons["learning-resume"].waitForExistence(timeout: 5))

        let topic = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Принципы композиции")).firstMatch
        for _ in 0..<4 where !topic.isHittable { app.swipeUp() }
        XCTAssertTrue(topic.isHittable)
        topic.tap()

        let exercises = app.buttons["Упражнения с картиной"]
        for _ in 0..<4 where !exercises.isHittable { app.swipeUp() }
        XCTAssertTrue(exercises.isHittable)
        exercises.tap()

        let description = app.staticTexts["learning-artwork-description"]
        let fact = app.staticTexts["learning-artwork-fact"]
        for _ in 0..<4 where !fact.isHittable { app.swipeUp() }
        XCTAssertTrue(description.label.contains("Икинс"))
        XCTAssertTrue(fact.label.contains("гребные гонки"))
    }

    @MainActor
    func testLearningOpensInRussianAndTracksProgress() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        let learning = app.buttons["Обучение"]
        XCTAssertTrue(learning.waitForExistence(timeout: 8))
        learning.tap()

        let resume = app.buttons["learning-resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        captureLearningScreen("Course")
        resume.tap()

        let russian = app.buttons["На русском"]
        let original = app.buttons["Оригинал"]
        let title = app.staticTexts["learning-reader-title"]
        XCTAssertTrue(russian.waitForExistence(timeout: 5))
        XCTAssertTrue(russian.isSelected)
        XCTAssertFalse(app.buttons["Конспект"].exists)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Почему история искусства устроена иначе, чем математика")

        original.tap()
        XCTAssertTrue(original.isSelected)
        XCTAssertEqual(title.label, "Why art history isn’t like math")
        XCTAssertTrue(app.images.matching(identifier: "smarthistory-inline-image").firstMatch.waitForExistence(timeout: 5))
        russian.tap()
        XCTAssertTrue(russian.isSelected)
        captureLearningScreen("Reader")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))

        let search = app.searchFields.firstMatch
        if !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Chase")
        let result = app.buttons["Зачем корпорации покупают искусство"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(russian.waitForExistence(timeout: 5))
        XCTAssertTrue(russian.isSelected)
        XCTAssertEqual(title.label, "Зачем корпорации покупают искусство")

        let completion = app.buttons["learning-completion"]
        for _ in 0..<8 where !completion.isHittable { app.swipeUp() }
        XCTAssertTrue(completion.isHittable)
        completion.tap()
        XCTAssertEqual(completion.label, "Пройдено")

        let next = app.buttons["learning-next"]
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(russian.waitForExistence(timeout: 5))
        XCTAssertTrue(russian.isSelected)
        XCTAssertNotEqual(title.label, "Зачем корпорации покупают искусство")
    }

    @MainActor
    private func captureLearningScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPracticeTabOpensQuizAndFlashcards() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        let practice = app.buttons["Практика"]
        XCTAssertTrue(practice.waitForExistence(timeout: 8))
        practice.tap()

        let quiz = app.buttons["practice-quiz"]
        XCTAssertTrue(quiz.waitForExistence(timeout: 5))
        let quizReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: quiz)
        XCTAssertEqual(XCTWaiter.wait(for: [quizReady], timeout: 5), .completed)
        quiz.tap()

        let answers = app.buttons.matching(identifier: "quiz-answer")
        XCTAssertTrue(answers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(answers.count, 3)
        XCTAssertTrue(app.staticTexts["Как называется эта картина?"].exists)
        XCTAssertGreaterThan(answers["Длинное название картины с подробным описанием пейзажа и вечернего света"].frame.height,
                             answers["Первая картина"].frame.height)
        answers.firstMatch.tap()
        let next = app.buttons["quiz-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(app.staticTexts["Вопрос 2 из 3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Кто написал эту картину?"].exists)
        XCTAssertTrue(answers["Клод Моне"].exists)
        answers.firstMatch.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(app.staticTexts["К какому жанру относится эта картина?"].waitForExistence(timeout: 5))
        XCTAssertTrue(answers["Натюрморт"].exists)

        app.navigationBars.buttons.firstMatch.tap()
        let flashcards = app.buttons["practice-flashcards"]
        XCTAssertTrue(flashcards.waitForExistence(timeout: 5))
        flashcards.tap()

        let cardAction = app.buttons["flashcard-action"]
        XCTAssertTrue(cardAction.waitForExistence(timeout: 5))
        let artwork = app.buttons["open-artwork"]
        XCTAssertTrue(artwork.waitForExistence(timeout: 5))
        artwork.swipeLeft()
        XCTAssertTrue(app.staticTexts["Картина 2 из 3"].waitForExistence(timeout: 5))
        artwork.swipeRight()
        XCTAssertTrue(app.staticTexts["Картина 1 из 3"].waitForExistence(timeout: 5))
        XCTAssertEqual(cardAction.label, "Показать ответ")
        XCTAssertTrue(app.staticTexts["Просмотрено: 0"].exists)

        cardAction.tap()
        XCTAssertEqual(cardAction.label, "Следующая картина")
        XCTAssertTrue(app.staticTexts["Просмотрено: 1"].exists)
        if !cardAction.isHittable { app.swipeUp() }
        cardAction.tap()
        XCTAssertTrue(app.staticTexts["Картина 2 из 3"].waitForExistence(timeout: 5))
        XCTAssertEqual(cardAction.label, "Показать ответ")
    }

    @MainActor
    func testDuoGalleryAndMatchingUseOppositeSidesOfFold() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(extraArguments: ["--matching-fixture"])
        let title = app.staticTexts.containing(NSPredicate(
            format: "identifier == %@ AND label == %@", "artwork-title", "Четыре всадника Апокалипсиса"
        )).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        try XCTSkipUnless(app.frame.width >= 600, "Requires the inner display of iPhone Duo.")
        let picture = app.buttons.containing(NSPredicate(
            format: "identifier == %@ AND value == %@", "open-artwork", "cleveland:2"
        )).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        assertSeparated(picture, title, in: app.frame)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        assertSeparated(picture, title, in: app.frame)

        XCUIDevice.shared.orientation = .portrait
        app.buttons["Практика"].tap()
        app.buttons["practice-flashcards"].tap()
        let flashcard = app.buttons["open-artwork"].firstMatch
        let flashcardAction = app.buttons["flashcard-action"]
        XCTAssertTrue(flashcard.waitForExistence(timeout: 5))
        XCTAssertTrue(flashcardAction.exists)
        assertSeparated(flashcard, flashcardAction, in: app.frame)
        app.buttons["BackButton"].tap()
        app.buttons["practice-matching"].tap()
        let painting = app.buttons["matching-painting-cleveland:2"]
        let answer = app.buttons["matching-title-cleveland:2"]
        XCTAssertTrue(painting.waitForExistence(timeout: 5))
        assertSeparated(painting, answer, in: app.frame)
        painting.tap()
        answer.tap()
        XCTAssertFalse(painting.isEnabled)

        app.buttons["Обучение"].tap()
        let resume = app.buttons["learning-resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        let topic = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Зачем смотреть на искусство")).firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 5))
        topic.tap()
        let summary = app.staticTexts["learning-topic-summary"]
        let material = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Почему история искусства устроена иначе"
        )).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(material.exists)
        assertSeparated(summary, material, in: app.frame)
        material.tap()
        let article = app.staticTexts["learning-reader-title"].firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 8))
        let language = app.segmentedControls["learning-reader-mode"]
        XCTAssertTrue(language.exists)
        assertSeparated(language, article, in: app.frame)
    }

    @MainActor
    private func assertSeparated(_ first: XCUIElement, _ second: XCUIElement, in window: CGRect,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let a = first.frame
        let b = second.frame
        // Duo's accessibility window can report portrait bounds while elements use rotated coordinates.
        let rotated = max(a.maxX, b.maxX) > window.width + 2 || max(a.maxY, b.maxY) > window.height + 2
        let middleX = (rotated ? window.height : window.width) / 2
        let middleY = (rotated ? window.width : window.height) / 2
        let across = a.maxX <= middleX + 2 && b.minX >= middleX - 2
        let down = a.maxY <= middleY + 2 && b.minY >= middleY - 2
        XCTAssertTrue(across || down, "Expected separate halves. Got \(a) and \(b) in \(window)",
                      file: file, line: line)
    }

    @MainActor
    func testMatchingBoardShowsFeedbackAndStartsAnotherRound() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(extraArguments: ["--matching-fixture"])
        let practice = app.buttons["Практика"]
        XCTAssertTrue(practice.waitForExistence(timeout: 8))
        practice.tap()

        let exercise = app.buttons["practice-matching"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: exercise)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        exercise.tap()

        let instructions = app.staticTexts["matching-instruction"]
        XCTAssertTrue(instructions.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Matching board"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let firstPainting = app.buttons["matching-painting-cleveland:2"]
        let wrongTitle = app.buttons["matching-title-cleveland:3"]
        let initialPaintingY = firstPainting.frame.minY
        firstPainting.tap()
        XCTAssertEqual(instructions.label, "Теперь выберите название.")
        XCTAssertEqual(firstPainting.frame.minY, initialPaintingY, accuracy: 1)
        if !wrongTitle.isHittable { app.swipeUp() }
        wrongTitle.tap()
        XCTAssertEqual(instructions.label, "Попробуйте другую пару.")

        for id in [2, 3, 6, 8] {
            let title = app.buttons["matching-title-cleveland:\(id)"]
            if !title.isHittable { app.swipeUp() }
            title.tap()
            XCTAssertEqual(instructions.label, "Теперь выберите картину.")
            let painting = app.buttons["matching-painting-cleveland:\(id)"]
            if !painting.isHittable { app.swipeDown() }
            painting.tap()
            XCTAssertFalse(painting.isEnabled)
        }
        XCTAssertEqual(instructions.label, "Все пары найдены!")
        app.buttons["matching-continue"].tap()
        XCTAssertTrue(firstPainting.isEnabled)
        XCTAssertEqual(instructions.label, "Выберите картину и её название в любом порядке.")
    }

    @MainActor
    func testSwipeBackAndCancelSmallDrag() {
        let app = launch()
        XCUIDevice.shared.orientation = .portrait
        let title = app.staticTexts["artwork-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "Первая картина")
        let firstCount = app.staticTexts["Картина 1"]
        let secondCount = app.staticTexts["Картина 2"]
        XCTAssertTrue(firstCount.exists)
        let surface = app.buttons["open-artwork"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 5))
        let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -35, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertEqual(title.label, "Первая картина")
        XCTAssertTrue(firstCount.exists)
        surface.swipeLeft()
        expectTitle("Вторая картина", in: app)
        XCTAssertTrue(secondCount.waitForExistence(timeout: 6))
        surface.swipeRight()
        expectTitle("Первая картина", in: app)
        XCTAssertTrue(firstCount.waitForExistence(timeout: 6))
    }

    @MainActor
    func testLandscapeSwipeAlignsNextCardToSamePosition() {
        let app = launch()
        let device = XCUIDevice.shared
        device.orientation = .landscapeLeft
        defer { device.orientation = .portrait }

        expectTitle("Первая картина", in: app)
        let title = app.staticTexts["artwork-title"].firstMatch
        let image = app.buttons["open-artwork"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        XCTAssertLessThan(image.frame.midX, title.frame.minX)
        let firstTitleX = title.frame.minX
        let firstTitleHeight = title.frame.height

        image.swipeLeft()
        expectTitle("Вторая картина", in: app)
        XCTAssertTrue(app.staticTexts["Картина 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(title.frame.minX, firstTitleX, accuracy: 1)

        app.buttons["next-artwork"].tap()
        expectTitle("Длинное название картины с подробным описанием пейзажа и вечернего света", in: app)
        XCTAssertGreaterThan(title.frame.height, firstTitleHeight)
    }

    @MainActor
    func testViewerAndFavoriteDetail() {
        let app = launch()
        let image = app.buttons["open-artwork"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 8))
        image.tap()
        let close = app.buttons["close-artwork"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        app.buttons["toggle-favorite"].firstMatch.tap()
        app.buttons["favorites"].tap()
        let row = app.descendants(matching: .any).matching(identifier: "favorite-row-cleveland:0").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("1880") || row.staticTexts["1880"].exists)
        row.tap()
        expectTitle("Первая картина", in: app)
        XCTAssertTrue(app.staticTexts["1880"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAccessibilityTextSizeAndNavigationButtons() {
        let app = launch(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        expectTitle("Первая картина", in: app)
        app.buttons["next-artwork"].tap()
        expectTitle("Вторая картина", in: app)
        app.buttons["previous-artwork"].tap()
        expectTitle("Первая картина", in: app)
    }

    @MainActor
    func testLiveClevelandDownloadsArtworksThroughPageThree() throws {
        // Run explicitly against the real museum API.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RUN_LIVE_CLEVELAND_TEST"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["--live-cleveland-test"]
        app.launch()
        expectTitle("Nathaniel Hurd", in: app)
        let next = app.buttons["next-artwork"]
        for position in 2...42 {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: next)
            guard XCTWaiter.wait(for: [ready], timeout: 25) == .completed else {
                XCTFail("Cleveland did not load enough artworks")
                return
            }
            next.tap()
            if let id = [34: 136510, 40: 149665, 41: 122338, 42: 171296][position] {
                let image = app.buttons.containing(NSPredicate(
                    format: "identifier == %@ AND value == %@", "open-artwork", "cleveland:\(id)"
                )).firstMatch
                XCTAssertTrue(image.waitForExistence(timeout: 25), "JPEG missing at artwork \(position)")
            }
        }
    }

    @MainActor private func launch(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + extraArguments
        app.launch()
        return app
    }

    @MainActor private func expectTitle(_ value: String, in app: XCUIApplication) {
        let title = app.staticTexts.containing(NSPredicate(format: "identifier == %@ AND label == %@", "artwork-title", value)).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 6))
    }
}
#endif
