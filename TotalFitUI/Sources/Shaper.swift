import CoreFoundation
import CoreGraphics
import CoreText
import Foundation
import Synchronization

/// One piece of text set by Core Text: its width and glyphs, kept for measuring and drawing.
// CTFont is immutable and thread-safe (see JustifiedTextFont); the arrays are values.
struct ShapedText: @unchecked Sendable {
    struct Run {
        var font: CTFont
        var glyphs: [CGGlyph]
        /// Positions from the text's start, before letter spacing.
        var positions: [CGPoint]
        var advances: [CGSize]
        /// The grapheme each glyph belongs to, which sets how far letter spacing moves it.
        var graphemes: [Int]
    }

    var width: Double
    var runs: [Run]
}

/// Shapes text in one font, with optional ligatures off, and remembers what it shaped.
///
/// Two things make Core Text slow for many short strings, and both are avoided here: the
/// `kCTLigatureAttributeName` attribute, which costs several times a plain line (the font's
/// `liga` and `clig` features are turned off instead), and the fallback cascade for characters
/// the font lacks, such as ideographs in the system font (the fallback font is looked up once per
/// script and used directly when it has every glyph).
// CTFont is immutable and thread-safe; the mutable state is behind the mutex.
final class Shaper: @unchecked Sendable {
    private struct State {
        var shapes: [String: ShapedText] = [:]
        var fallbacks: [Int: Fallback] = [:]
    }

    // CTFont is immutable and thread-safe.
    private struct Fallback: @unchecked Sendable {
        var font: CTFont
    }

    // CTFont is immutable and thread-safe.
    private struct FontKey: Hashable, @unchecked Sendable {
        var font: CTFont
    }

    /// Enough for many paragraphs' words; past it the cache starts over.
    private static let limit = 4096
    /// Fonts with a shaper; past it the registry starts over.
    private static let fontLimit = 16
    private static let shapers = Mutex<[FontKey: Shaper]>([:])

    private let font: CTFont
    private let baseFont: CTFont
    private let state = Mutex(State())

    private init(font: CTFont) {
        self.font = font
        baseFont = Self.withoutLigatures(font)
    }

    /// The shaper for a font, shared by every equal font so a view that makes a new font value on
    /// each update still finds the glyphs it shaped before.
    static func shared(for font: CTFont) -> Shaper {
        shapers.withLock { shapers in
            let key = FontKey(font: font)
            if let shaper = shapers[key] { return shaper }
            if shapers.count >= fontLimit { shapers.removeAll() }
            let shaper = Shaper(font: font)
            shapers[key] = shaper
            return shaper
        }
    }

    func shape(_ text: String) -> ShapedText {
        if let shaped = state.withLock({ $0.shapes[text] }) { return shaped }
        let shaped = makeShape(text)
        state.withLock { state in
            if state.shapes.count >= Self.limit { state.shapes.removeAll(keepingCapacity: true) }
            state.shapes[text] = shaped
        }
        return shaped
    }

    private func makeShape(_ text: String) -> ShapedText {
        // Core Text sets CJK punctuation at a line's edge half as wide, and no font feature turns
        // that off. A paragraph's punctuation is shaped one mark at a time, where every mark is at
        // an edge, so shape it between two ideographs and keep the middle.
        let padding = Self.isCJKPunctuation(text) ? "\u{6C34}" : ""
        let shapedText = padding + text + padding
        let utf16 = Array(shapedText.utf16)
        let attributes = [kCTFontAttributeName: runFont(for: shapedText, utf16: utf16)] as CFDictionary
        guard let string = CFAttributedStringCreate(nil, shapedText as CFString, attributes) else {
            return ShapedText(width: 0, runs: [])
        }
        let line = CTLineCreateWithAttributedString(string)

        // Without combining marks or surrogates every UTF-16 unit is its own grapheme.
        let isSimple = text.utf16.allSatisfy { $0 < 0x300 }
        var graphemeIndex: [Int] = []
        if !isSimple {
            graphemeIndex.reserveCapacity(text.utf16.count)
            for (index, character) in text.enumerated() {
                graphemeIndex.append(contentsOf: repeatElement(index, count: character.utf16.count))
            }
        }
        let textRange = padding.utf16.count..<(padding.utf16.count + text.utf16.count)
        var runs: [ShapedText.Run] = []
        var leadingX: CGFloat?
        var trailingX: CGFloat?
        let glyphRuns = CTLineGetGlyphRuns(line)
        for index in 0..<CFArrayGetCount(glyphRuns) {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(glyphRuns, index), to: CTRun.self)
            let count = CTRunGetGlyphCount(run)
            let all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &positions)
            CTRunGetAdvances(run, all, &advances)
            CTRunGetStringIndices(run, all, &indices)
            var shaped = ShapedText.Run(
                font: Self.font(of: run) ?? baseFont, glyphs: [], positions: [], advances: [], graphemes: []
            )
            for glyph in 0..<count {
                let stringIndex = indices[glyph]
                guard textRange.contains(stringIndex) else {
                    if stringIndex >= textRange.upperBound {
                        trailingX = min(trailingX ?? .infinity, positions[glyph].x)
                    } else {
                        leadingX = min(leadingX ?? .infinity, positions[glyph].x)
                    }
                    continue
                }
                let offset = stringIndex - textRange.lowerBound
                shaped.glyphs.append(glyphs[glyph])
                shaped.positions.append(positions[glyph])
                shaped.advances.append(advances[glyph])
                shaped.graphemes.append(isSimple ? offset : graphemeIndex.indices.contains(offset) ? graphemeIndex[offset] : 0)
            }
            if !shaped.glyphs.isEmpty { runs.append(shaped) }
        }
        guard !padding.isEmpty else {
            return ShapedText(width: Double(CTLineGetTypographicBounds(line, nil, nil, nil)), runs: runs)
        }
        // The middle runs from where the leading ideograph would end on its own to where the trailing
        // one starts: Core Text puts the space before an opening bracket into the advance of the
        // character before it, and that space belongs to the bracket.
        let leadingEnd = (leadingX ?? 0) + CGFloat(shape(padding).width)
        for index in runs.indices {
            for glyph in runs[index].positions.indices { runs[index].positions[glyph].x -= leadingEnd }
        }
        return ShapedText(width: Double((trailingX ?? leadingEnd) - leadingEnd), runs: runs)
    }

    /// A single mark from CJK symbols and punctuation or the fullwidth forms.
    private static func isCJKPunctuation(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard let scalar = scalars.first, scalars.count == 1 else { return false }
        switch scalar.value {
        case 0x3000...0x303F, 0xFF01...0xFF0F, 0xFF1A...0xFF20, 0xFF3B...0xFF40, 0xFF5B...0xFF65: return true
        default: return false
        }
    }

    /// The base font when it has every glyph, else the fallback for the text's script when that
    /// one has them all, else the base font, leaving Core Text to cascade.
    private func runFont(for text: String, utf16: [UniChar]) -> CTFont {
        // Any font has ASCII; if one doesn't, Core Text still cascades.
        if utf16.allSatisfy({ $0 < 0x80 }) || Self.covers(baseFont, utf16) { return baseFont }
        guard let first = text.unicodeScalars.first else { return baseFont }
        let script = Self.script(of: first)
        let fallback: Fallback
        if let cached = state.withLock({ $0.fallbacks[script] }) {
            fallback = cached
        } else {
            let found = CTFontCreateForString(font, text as CFString, CFRange(location: 0, length: utf16.count))
            fallback = Fallback(font: Self.withoutLigatures(found))
            state.withLock { $0.fallbacks[script] = fallback }
        }
        return Self.covers(fallback.font, utf16) ? fallback.font : baseFont
    }

    private static func covers(_ font: CTFont, _ utf16: [UniChar]) -> Bool {
        var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
        return CTFontGetGlyphsForCharacters(font, utf16, &glyphs, utf16.count)
    }

    /// Buckets characters whose fallback font is the same in every system cascade we know of.
    private static func script(of scalar: Unicode.Scalar) -> Int {
        switch scalar.value {
        case 0x3000...0x303F: 1 // CJK symbols and punctuation
        case 0x3040...0x30FF, 0x31F0...0x31FF: 2 // kana
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: 3 // Hangul
        case 0xFF00...0xFFEF: 4 // fullwidth forms
        case 0x2E80...0x2FDF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: 5 // Han
        default: 0x10000 + Int(scalar.value >> 7)
        }
    }

    private static func withoutLigatures(_ font: CTFont) -> CTFont {
        let features: [[CFString: Any]] = ["liga", "clig"].map {
            [kCTFontOpenTypeFeatureTag: $0, kCTFontOpenTypeFeatureValue: 0]
        }
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontFeatureSettingsAttribute: features] as CFDictionary
        )
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }

    private static func font(of run: CTRun) -> CTFont? {
        let key = Unmanaged.passUnretained(kCTFontAttributeName).toOpaque()
        guard let value = CFDictionaryGetValue(CTRunGetAttributes(run), key) else { return nil }
        // Core Text always stores a CTFont under this key.
        return Unmanaged<CTFont>.fromOpaque(value).takeUnretainedValue()
    }
}
