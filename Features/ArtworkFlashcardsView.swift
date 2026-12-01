import SwiftUI
import UIKit

struct ArtworkFlashcardsView: View {
    let onGrade: ((Bool) -> Void)?
    let images: ImagePipeline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var deck: [Artwork]
    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    @State private var forward = true
    @State private var isFlipped = false
    @State private var viewedIDs: Set<Artwork.ID> = []

    init(artworks: [Artwork], images: ImagePipeline, onGrade: ((Bool) -> Void)? = nil) {
        self.onGrade = onGrade
        self.images = images
        _deck = State(initialValue: artworks.shuffled())
    }

    private var artwork: Artwork? { deck.indices.contains(index) ? deck[index] : nil }

    var body: some View {
        GeometryReader { geometry in
            if let artwork, let fold = DisplayFold(in: geometry) {
                FoldPanes(fold: fold, size: geometry.size, gutterBackground: Color(uiColor: .systemBackground)) {
                    cardSurface(artwork, height: max(80, (fold.axis == .vertical ? fold.start : geometry.size.height) - 40), showBack: false)
                        .padding(20)
                } second: {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            instructions
                            if isFlipped { answerSide(artwork) }
                            controls
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        if let artwork {
                            instructions
                            cardSurface(artwork, height: 360)
                            controls
                        } else {
                            ContentUnavailableView("Пока нет картин", systemImage: "photo.on.rectangle",
                                                   description: Text("Загрузите произведения в галерее, чтобы открыть карточки."))
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Карточки")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var instructions: some View {
        Text("Вспомните название и автора картины.")
            .font(.system(.body, design: .serif).weight(.semibold))
            .accessibilityAddTraits(.isHeader)
        if onGrade == nil {
            ViewThatFits(in: .horizontal) {
                HStack {
                    cardPosition
                    Spacer()
                    viewedCount
                }
                VStack(alignment: .leading, spacing: 4) {
                    cardPosition
                    viewedCount
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func cardSurface(_ artwork: Artwork, height: CGFloat, showBack: Bool = true) -> some View {
        ZStack {
            Group {
                if isFlipped && showBack {
                    Button(action: flip) {
                        answerSide(artwork)
                            .padding(24)
                            .frame(maxWidth: .infinity, minHeight: height)
                            .contentShape(Rectangle())
                            .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Перевернуть карточку обратно")
                } else {
                    ArtworkImage(artwork: artwork, width: 843, pipeline: images, open: flip)
                        .id(artwork.id)
                        .padding(12)
                        .frame(height: height)
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 24))
            .rotation3DEffect(.degrees(isFlipped && showBack && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .contentShape(Rectangle())
            .offset(x: reduceMotion ? 0 : dragOffset)
            .id(index)
            .transition(reduceMotion ? .identity : .push(from: forward ? .trailing : .leading))
        }
        .clipped()
        .contentShape(Rectangle())
        .modifier(FlashcardSwipe(updateDrag: updateDrag, moveCard: moveCard))
    }

    @ViewBuilder private var controls: some View {
        if isFlipped, let onGrade {
            HStack {
                Button("Не вспомнил") { onGrade(false) }
                Button("Вспомнил") { onGrade(true) }
            }
            .buttonStyle(.bordered)
        } else {
            Button {
                if isFlipped {
                    moveCard(by: 1)
                } else {
                    flip()
                }
            } label: {
                Label(isFlipped ? "Следующая картина" : "Показать ответ",
                      systemImage: isFlipped ? "arrow.right" : "eye")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("flashcard-action")
        }
    }

    private var cardPosition: some View { Text("Картина \(index + 1) из \(deck.count)") }
    private var viewedCount: some View { Text("Просмотрено: \(viewedIDs.count)") }

    private func answerSide(_ artwork: Artwork) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(artwork.title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Label(artwork.author, systemImage: "person")
            Label(artwork.displayDate ?? "Год неизвестен", systemImage: "calendar")
            Label(artwork.source.displayName, systemImage: "building.columns")
            if let institution = artwork.museumName, !institution.isEmpty,
               institution != artwork.source.displayName {
                Text(institution).font(.subheadline).foregroundStyle(.secondary)
            }
            if let city = artwork.city, !city.isEmpty {
                Text([city, artwork.country].compactMap { $0 }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func flip() {
        if !isFlipped, let artwork { viewedIDs.insert(artwork.id) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8)) {
            isFlipped.toggle()
        }
    }

    private func updateDrag(_ distance: CGFloat) {
        guard deck.count > 1, !reduceMotion else { return }
        if distance == 0 {
            withAnimation(.smooth(duration: 0.28)) { dragOffset = 0 }
        } else {
            dragOffset = distance * 0.55
        }
    }

    private func moveCard(by offset: Int) {
        guard !deck.isEmpty else { return }
        forward = offset > 0
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.46)) {
            dragOffset = 0
            isFlipped = false
            index = (index + offset + deck.count) % deck.count
        }
    }
}

private struct FlashcardSwipe: ViewModifier {
    let updateDrag: (CGFloat) -> Void
    let moveCard: (Int) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(FlashcardPan(updateDrag: updateDrag, moveCard: moveCard))
        #else
        content.highPriorityGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            let translation = drag.translation
            guard abs(translation.width) >= 50,
                  abs(translation.width) > abs(translation.height) else { return }
            moveCard(translation.width < 0 ? 1 : -1)
        })
        #endif
    }
}

#if os(iOS)
private struct FlashcardPan: UIGestureRecognizerRepresentable {
    let updateDrag: (CGFloat) -> Void
    let moveCard: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let distance = recognizer.translation(in: nil).x
        switch recognizer.state {
        case .changed:
            updateDrag(distance)
        case .ended where abs(distance) >= 50:
            moveCard(distance < 0 ? 1 : -1)
        case .ended, .cancelled, .failed:
            updateDrag(0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
#endif
