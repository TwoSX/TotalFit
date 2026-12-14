import CoreGraphics
import Foundation
public import SwiftUI
import Synchronization
public import TotalFit

/// A paragraph set flush on both edges with TotalFit's total-fit line breaking.
///
/// The view measures its text once per font and hyphenation locale, and remembers the layouts
/// of recent widths, so resizing a column only breaks the lines again.
///
/// It draws into a `Canvas`, so the text isn't selectable; VoiceOver reads the whole paragraph.
public struct JustifiedText: View {
    private let text: String
    private let font: JustifiedTextFont
    private let hyphenationLocale: Locale?
    private let policy: BreakPolicy
    private let lineSpacing: CGFloat
    private let color: Color
    @State private var store = JustifiedTextStore()

    /// - Parameters:
    ///   - hyphenationLocale: Hyphenates words with the system dictionary for this locale; `nil`
    ///     breaks words only at soft hyphens and existing hyphens.
    public init(
        _ text: String,
        font: JustifiedTextFont = .system(size: 17),
        hyphenationLocale: Locale? = nil,
        policy: BreakPolicy = .standard,
        lineSpacing: CGFloat = 0,
        color: Color = .primary
    ) {
        self.text = text
        self.font = font
        self.hyphenationLocale = hyphenationLocale
        self.policy = policy
        self.lineSpacing = lineSpacing
        self.color = color
    }

    public var body: some View {
        let engine = JustifiedTextEngine(
            store: store,
            source: .init(text: text, font: font, hyphenationLocale: hyphenationLocale?.identifier),
            policy: policy,
            renderer: JustifiedTextRenderer(font: font, lineSpacing: lineSpacing)
        )
        JustifiedTextLayout(engine: engine) {
            Canvas { [color] context, size in
                engine.draw(in: &context, size: size, color: color)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Lays out a paragraph's height for the width SwiftUI proposes.
struct JustifiedTextLayout: Layout {
    let engine: JustifiedTextEngine

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = engine.width(for: proposal.width)
        return CGSize(width: width, height: engine.height(forWidth: width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The canvas reaches past the paragraph's bounds so hanging punctuation isn't clipped.
        let canvas = bounds.insetBy(dx: -engine.outset, dy: -engine.outset)
        for subview in subviews {
            subview.place(at: canvas.origin, proposal: ProposedViewSize(canvas.size))
        }
    }
}

struct JustifiedTextEngine: Sendable {
    let store: JustifiedTextStore
    let source: JustifiedTextStore.Source
    let policy: BreakPolicy
    let renderer: JustifiedTextRenderer

    /// How far the canvas extends past the paragraph on every side: a hanging mark or a glyph
    /// above the ascent never reaches farther than the font's size.
    var outset: CGFloat {
        ceil(renderer.font.size)
    }

    /// Without a proposed width, a paragraph is as wide as its text on one line.
    func width(for proposal: CGFloat?) -> CGFloat {
        guard let proposal, proposal.isFinite else {
            return max(1, ceil(store.naturalWidth(of: source)))
        }
        return max(1, proposal)
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        store.layout(of: source, width: Double(width), policy: policy).map(renderer.height(of:)) ?? 0
    }

    /// Draws into a canvas that extends `outset` past the paragraph on every side.
    func draw(in context: inout GraphicsContext, size: CGSize, color: Color) {
        let width = size.width - 2 * outset
        guard width > 0, let layout = store.layout(of: source, width: Double(width), policy: policy) else {
            return
        }
        let cgColor = color.resolve(in: context.environment).cgColor
        let origin = CGPoint(x: outset, y: outset)
        context.withCGContext { cgContext in
            renderer.draw(layout, in: cgContext, at: origin, color: cgColor)
        }
    }
}

/// Caches a view's prepared paragraph and its layouts at recent widths.
final class JustifiedTextStore: Sendable {
    struct Source: Hashable, Sendable {
        var text: String
        var font: JustifiedTextFont
        var hyphenationLocale: String?
    }

    private struct LayoutKey: Hashable {
        var width: Double
        var policy: BreakPolicy
    }

    private struct State {
        var source: Source?
        var paragraph: Paragraph?
        var layouts: [LayoutKey: ParagraphLayout] = [:]
    }

    private static let layoutLimit = 16
    private let state = Mutex(State())

    func naturalWidth(of source: Source) -> Double {
        state.withLock { state in
            Self.paragraph(for: source, in: &state)?.naturalWidth ?? 0
        }
    }

    func layout(of source: Source, width: Double, policy: BreakPolicy) -> ParagraphLayout? {
        state.withLock { state -> ParagraphLayout? in
            guard let paragraph = Self.paragraph(for: source, in: &state) else { return nil }
            let key = LayoutKey(width: width, policy: policy)
            if let layout = state.layouts[key] { return layout }
            guard let layout = try? paragraph.layout(width: width, policy: policy) else { return nil }
            if state.layouts.count >= Self.layoutLimit { state.layouts.removeAll() }
            state.layouts[key] = layout
            return layout
        }
    }

    private static func paragraph(for source: Source, in state: inout State) -> Paragraph? {
        if state.source != source {
            let hyphenation = source.hyphenationLocale.map { Hyphenation.system(locale: Locale(identifier: $0)) }
            state.source = source
            state.paragraph = try? source.font.prepare(source.text, hyphenation: hyphenation ?? .none)
            state.layouts = [:]
        }
        return state.paragraph
    }
}
