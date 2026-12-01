import SwiftData
import SwiftUI

@main
struct MyApp: App {
    @State private var museum = MuseumSource.tretyakov
    @State private var model: GalleryModel?
    @State private var learningStore: LearningStore?
    @State private var activeMuseum: MuseumSource?
    @State private var startupFailed = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let model, let learningStore, activeMuseum == selectedMuseum {
                    TabView {
                        Tab("Галерея", systemImage: "photo.artframe") {
                            ContentView(model: model, translationEnabled: !Self.isUITest,
                                        museum: selectedMuseum, museums: Self.availableMuseums,
                                        selectMuseum: { museum = $0 })
                                .id(selectedMuseum)
                        }
                        Tab("Обучение", systemImage: "book") {
                            LearningView(store: learningStore, images: model.images)
                        }
                        Tab("Практика", systemImage: "rectangle.on.rectangle") {
                            ArtworkPracticeView(model: model)
                                .id(selectedMuseum)
                        }
                    }
                    .environment(learningStore)
                    .task(id: selectedMuseum) {
                        model.restore()
                        await model.load()
                    }
                    .task(id: selectedMuseum) { await model.observeConnectivity() }
                } else if startupFailed {
                    ContentUnavailableView {
                        Label("Не удалось открыть локальную коллекцию", systemImage: "externaldrive")
                    } actions: {
                        Button("Повторить", action: start)
                    }
                } else {
                    ProgressView("Открываем галерею…")
                }
            }
            .task(id: selectedMuseum) { start() }
        }
    }

    private static var isLiveGalleryTest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--live-cleveland-test")
        #else
        false
        #endif
    }

    private static var isUITest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
        #else
        false
        #endif
    }

    private static var harvardKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "HarvardAPIKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static var availableMuseums: [MuseumSource] {
        if isUITest { return [] }
        return harvardKey.isEmpty ? [.cleveland, .tretyakov] : [.cleveland, .harvard, .tretyakov]
    }

    private var selectedMuseum: MuseumSource {
        if Self.isLiveGalleryTest || Self.isUITest { return .cleveland }
        return Self.availableMuseums.contains(museum) ? museum : .tretyakov
    }

    private func start() {
        do {
            let config = ModelConfiguration(isStoredInMemoryOnly: Self.isUITest || Self.isLiveGalleryTest)
            let container = try ModelContainer(for: StoredArtwork.self, StoredGallery.self, StoredFavoriteFolder.self,
                                               StoredFavoriteFolderArtwork.self, StoredLesson.self, StoredLessonProgress.self,
                                               configurations: config)
            var source = Self.isLiveGalleryTest ? .cleveland : selectedMuseum
            var provider: any MuseumAPIProvider
            switch source {
            case .tretyakov: provider = TretyakovCollection()
            case .cleveland: provider = ClevelandAPI()
            case .harvard: provider = HarvardAPI(apiKey: Self.harvardKey)
            }
            var images = ImagePipeline()
            #if DEBUG
            if Self.isUITest {
                let testSession = URLSessionConfiguration.ephemeral
                testSession.protocolClasses = [GalleryFixtureImage.self]
                provider = GalleryFixture(includesMatchingArtworks: ProcessInfo.processInfo.arguments.contains("--matching-fixture"))
                source = .cleveland
                images = ImagePipeline(session: URLSession(configuration: testSession))
            }
            #endif
            let store = GalleryStore(container: container, provider: provider, source: source)
            let progress = LearningStore(container: container)
            progress.loadProgress()
            learningStore = progress
            model = GalleryModel(repository: store, images: images,
                                 shuffleArtworks: !Self.isUITest && !Self.isLiveGalleryTest, source: source)
            activeMuseum = selectedMuseum
            startupFailed = false
        } catch {
            model = nil
            learningStore = nil
            startupFailed = true
        }
    }
}
