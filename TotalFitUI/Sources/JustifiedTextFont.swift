public import CoreGraphics
public import CoreText
import Foundation
public import TotalFit

/// The font a paragraph is measured and drawn in.
///
/// Measuring and drawing share one shaping of each piece of text, with optional ligatures off,
/// so the widths the breaker plans with are the widths that get drawn: letter spacing would split
/// a ligature's glyph from the letters it stands for. Equal fonts share one cache of the pieces
/// they have shaped, so measuring a word again or drawing it costs a lookup.
// CTFont isn't annotated Sendable, but Core Text documents font objects as immutable and safe
// to use from several threads at once; the shaper guards its own state with a mutex.
public struct JustifiedTextFont: @unchecked Sendable, Hashable {
    public let ctFont: CTFont
    let shaper: Shaper

    public init(_ ctFont: CTFont) {
        self.ctFont = ctFont
        shaper = Shaper.shared(for: ctFont)
    }

    /// A font by PostScript or family name.
    public init(name: String, size: CGFloat) {
        self.init(CTFontCreateWithName(name as CFString, size, nil))
    }

    /// The system UI font. Core Text falls back to a CJK font for ideographs.
    public static func system(size: CGFloat, language: String? = nil) -> JustifiedTextFont {
        let font = CTFontCreateUIFontForLanguage(.system, size, language as CFString?)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        return JustifiedTextFont(font)
    }

    public static func == (lhs: JustifiedTextFont, rhs: JustifiedTextFont) -> Bool {
        lhs.ctFont == rhs.ctFont
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ctFont)
    }

    public var size: CGFloat {
        CTFontGetSize(ctFont)
    }

    public var ascent: CGFloat {
        CTFontGetAscent(ctFont)
    }

    public var descent: CGFloat {
        CTFontGetDescent(ctFont)
    }

    public var leading: CGFloat {
        CTFontGetLeading(ctFont)
    }

    /// The typographic width of `text` set on one line.
    public func width(of text: String) -> Double {
        shaper.shape(text).width
    }

    /// Measures `text` in this font, ready to break at any width.
    public func prepare(_ text: String, hyphenation: Hyphenation = .none) throws(TotalFitError) -> Paragraph {
        try Paragraph(text, hyphenation: hyphenation, measure: width(of:))
    }
}
