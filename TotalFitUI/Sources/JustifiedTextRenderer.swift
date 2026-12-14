public import CoreGraphics
public import CoreText
import Foundation
public import TotalFit

/// Draws a `ParagraphLayout` with Core Text, placing every fragment where the layout put it.
public struct JustifiedTextRenderer: Sendable {
    public var font: JustifiedTextFont
    /// Extra space between lines.
    public var lineSpacing: CGFloat

    public init(font: JustifiedTextFont, lineSpacing: CGFloat = 0) {
        self.font = font
        self.lineSpacing = lineSpacing
    }

    /// The distance from one baseline to the next.
    public var lineHeight: CGFloat {
        ceil(font.ascent + font.descent + font.leading) + lineSpacing
    }

    public func height(of layout: ParagraphLayout) -> CGFloat {
        layout.lines.isEmpty ? 0 : CGFloat(layout.lines.count) * lineHeight - lineSpacing
    }

    /// Draws into a context whose origin is the top-left corner and whose y axis points down,
    /// as in SwiftUI's `Canvas` and UIKit.
    public func draw(_ layout: ParagraphLayout, in context: CGContext, at origin: CGPoint = .zero, color: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(color)
        // A line's glyphs collect into one batch per font, drawn in as few calls as the fonts allow.
        var batchFont: CTFont?
        var glyphs: [CGGlyph] = []
        var positions: [CGPoint] = []
        func flush() {
            if let batchFont, !glyphs.isEmpty {
                CTFontDrawGlyphs(batchFont, glyphs, positions, glyphs.count, context)
            }
            glyphs.removeAll(keepingCapacity: true)
            positions.removeAll(keepingCapacity: true)
        }
        for (index, line) in layout.lines.enumerated() {
            let baseline = origin.y + CGFloat(index) * lineHeight + font.ascent
            context.saveGState()
            // Core Text draws with y pointing up; flip around each baseline.
            context.translateBy(x: origin.x, y: baseline)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            for fragment in line.fragments {
                for run in font.shaper.shape(fragment.text).runs {
                    if run.font !== batchFont {
                        flush()
                        batchFont = run.font
                    }
                    glyphs.append(contentsOf: run.glyphs)
                    place(run, for: fragment, into: &positions)
                }
            }
            flush()
            context.restoreGState()
        }
    }

    /// Moves a run's glyphs to the fragment's place and spreads them by its letter spacing, one
    /// step per grapheme.
    private func place(_ run: ShapedText.Run, for fragment: ParagraphLayout.Line.Fragment, into positions: inout [CGPoint]) {
        let x = CGFloat(fragment.x)
        let spacing = CGFloat(fragment.letterSpacing)
        for (position, grapheme) in zip(run.positions, run.graphemes) {
            positions.append(CGPoint(x: position.x + x + spacing * CGFloat(grapheme), y: position.y))
        }
    }

    struct GlyphRun {
        var font: CTFont
        var glyphs: [CGGlyph]
        /// Positions from the line's start edge, letter spacing applied.
        var positions: [CGPoint]
        var advances: [CGSize]
    }

    /// The glyphs drawn for a fragment, where they are drawn.
    func glyphRuns(for fragment: ParagraphLayout.Line.Fragment) -> [GlyphRun] {
        font.shaper.shape(fragment.text).runs.map { run in
            var positions: [CGPoint] = []
            place(run, for: fragment, into: &positions)
            return GlyphRun(font: run.font, glyphs: run.glyphs, positions: positions, advances: run.advances)
        }
    }
}
