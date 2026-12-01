import SwiftUI

struct DisplayFold {
    let axis: Axis
    let start: CGFloat
    let end: CGFloat

    init?(in geometry: GeometryProxy) {
        guard #available(iOS 27.1, *),
              let region = geometry.reservedRegions(kind: .division, options: .includeInactive).first else { return nil }
        let frame = region.frame
        let vertical = frame.height > frame.width
        self.init(axis: vertical ? .horizontal : .vertical,
                  lower: vertical ? frame.minX : frame.minY,
                  upper: vertical ? frame.maxX : frame.maxY,
                  extent: vertical ? geometry.size.width : geometry.size.height)
    }

    init?(axis: Axis, lower: CGFloat, upper: CGFloat, extent: CGFloat) {
        // A flat display reports a zero-width division. Keep a hairline on the same center.
        let center = (lower + upper) / 2
        let start = min(lower, center - 0.5)
        let end = max(upper, center + 0.5)
        guard start >= 100, extent - end >= 100 else { return nil }
        self.axis = axis
        self.start = start
        self.end = end
    }
}

struct FoldPanes<First: View, Second: View>: View {
    let fold: DisplayFold
    let size: CGSize
    var gutterBackground: Color? = nil
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second

    var body: some View {
        if fold.axis == .horizontal {
            HStack(spacing: 0) {
                first().frame(width: fold.start, height: size.height)
                divider.frame(width: fold.end - fold.start, height: size.height)
                second().frame(width: max(0, size.width - fold.end), height: size.height)
            }
        } else {
            VStack(spacing: 0) {
                first().frame(width: size.width, height: fold.start)
                divider.frame(width: size.width, height: fold.end - fold.start)
                second().frame(width: size.width, height: max(0, size.height - fold.end))
            }
        }
    }

    private var divider: some View {
        Group {
            if let gutterBackground {
                gutterBackground
            } else {
                ZStack {
                    Color(uiColor: .systemGroupedBackground)
                    Rectangle()
                        .fill(Color(uiColor: .separator))
                        .frame(width: fold.axis == .horizontal ? 1 : nil, height: fold.axis == .vertical ? 1 : nil)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct GroupedFoldBackground: ViewModifier {
    func body(content: Content) -> some View {
        let background = Color(uiColor: .systemGroupedBackground)
        content
            .background { background.ignoresSafeArea() }
            .toolbarBackground(background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}
