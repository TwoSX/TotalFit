/// A paragraph measured once, ready to break at any width.
///
/// Spaces separate words; ideographs (Han, kana, fullwidth forms) each stand alone and may
/// break between each other except where kinsoku rules forbid it. Runs of whitespace collapse
/// to one space, and line breaks in the text are treated as spaces, so pass one paragraph at a time.
public struct Paragraph: Sendable {
    struct Unit: Sendable {
        var text: String
        var characters: [Character]
        var width: Double
        var letterGaps: Int
        var isLetterSpaced: Bool
        var isIdeographic: Bool
        var pieces: Pieces?
        /// Width of an opening quote at the start, which may hang.
        var quoteWidth: Double
        /// Width of the trailing punctuation, which may hang.
        var punctuationWidth: Double
    }

    /// Measured pieces of a word that may break inside, at `offsets`.
    struct Pieces: Sendable {
        var offsets: [Int]
        var isExplicit: [Bool]
        /// Width of the piece between two offsets, at `start * offsets.count + end`.
        var widths: [Double]
        /// Width of the same piece followed by a generated hyphen.
        var hyphenWidths: [Double]
        var graphemes: [Int]
    }

    enum Junction: Sendable {
        case space
        case ideographic
    }

    struct BreakNode: Sendable {
        enum Kind: Sendable, Equatable {
            case start
            case junction(Junction)
            case hyphen(isExplicit: Bool)
            case end
        }

        var kind: Kind
        var startUnit: Int
        var startPiece: Int
        var endUnit: Int
        /// The piece offset a line ending here stops at, or `nil` for the end of `endUnit`.
        var endPiece: Int?

        var isHyphen: Bool {
            if case .hyphen = kind { true } else { false }
        }

        var addsHyphen: Bool {
            kind == .hyphen(isExplicit: false)
        }
    }

    let units: [Unit]
    /// The junction before each unit; `nil` for the first.
    let junctions: [Junction?]
    let nodes: [BreakNode]
    let spaceWidth: Double
    let ideographWidth: Double
    /// Each node's share of a line's metrics, as the line's start and as its end, so a line's
    /// metrics are one subtraction: `ends[end] - starts[start]`.
    private let starts: [LineMetrics]
    private let ends: [LineMetrics]

    /// Measures every word, word piece and ideograph once.
    ///
    /// - Parameters:
    ///   - measure: The width of a piece of text in the font you will draw it in. It's called once
    ///     for each distinct piece.
    public init(
        _ text: String,
        hyphenation: Hyphenation = .none,
        measure: (String) -> Double
    ) throws(TotalFitError) {
        var cache: [String: Double] = [:]
        func width(_ string: String) throws(TotalFitError) -> Double {
            if let cached = cache[string] { return cached }
            let value = measure(string)
            guard value.isFinite, value >= 0 else {
                throw TotalFitError.invalidMeasurement(text: string, width: value)
            }
            cache[string] = value
            return value
        }

        let segments = Self.segment(text)
        var units: [Unit] = []
        units.reserveCapacity(segments.count)
        // Words repeat; a repeated word is the same unit, so measure and hyphenate it once.
        var unitsByText: [String: Unit] = [:]
        for segment in segments {
            guard segment.softHyphens.isEmpty else {
                try units.append(Self.makeUnit(segment, hyphenation: hyphenation, width: width))
                continue
            }
            if let unit = unitsByText[segment.text] {
                units.append(unit)
            } else {
                let unit = try Self.makeUnit(segment, hyphenation: hyphenation, width: width)
                unitsByText[segment.text] = unit
                units.append(unit)
            }
        }
        self.units = units
        junctions = segments.map(\.junction)
        spaceWidth = try width(" ")
        ideographWidth = units.contains(where: \.isIdeographic) ? try width("\u{6C34}") : 0

        var nodes = [BreakNode(kind: .start, startUnit: 0, startPiece: 0, endUnit: -1, endPiece: nil)]
        for (index, unit) in units.enumerated() {
            if index > 0, let junction = segments[index].junction, segments[index].isBreakable {
                nodes.append(BreakNode(
                    kind: .junction(junction), startUnit: index, startPiece: 0, endUnit: index - 1, endPiece: nil
                ))
            }
            if let pieces = unit.pieces {
                for piece in 1..<(pieces.offsets.count - 1) {
                    nodes.append(BreakNode(
                        kind: .hyphen(isExplicit: pieces.isExplicit[piece]),
                        startUnit: index, startPiece: piece, endUnit: index, endPiece: piece
                    ))
                }
            }
        }
        nodes.append(BreakNode(kind: .end, startUnit: units.count, startPiece: 0, endUnit: units.count - 1, endPiece: nil))
        self.nodes = nodes

        // prefix[i]: everything in units 0..<i and the junctions before them.
        var prefix = [LineMetrics(natural: 0, spaces: 0, ideographicGaps: 0, letterGaps: 0)]
        prefix.reserveCapacity(units.count + 1)
        for (unit, junction) in zip(units, junctions) {
            var next = prefix[prefix.count - 1]
            next.natural += unit.width + (junction == .space ? spaceWidth : 0)
            next.letterGaps += unit.letterGaps
            next.spaces += junction == .space ? 1 : 0
            next.ideographicGaps += junction == .ideographic ? 1 : 0
            prefix.append(next)
        }
        // A line from unit a to unit b holds the head piece of a, then units a + 1 ..< b with the
        // junction before each, then the junction before b and b's tail piece:
        // (prefix[b + 1] - b + tail) - (prefix[a + 1] - head).
        func piece(_ unit: Int, from start: Int, to end: Int?, hyphenated: Bool) -> LineMetrics {
            let piece = Self.pieceMetrics(units[unit], from: start, to: end, hyphenated: hyphenated)
            return LineMetrics(natural: piece.width, spaces: 0, ideographicGaps: 0, letterGaps: piece.gaps)
        }
        starts = nodes.map { node in
            guard node.startUnit < units.count else { return .zero }
            return prefix[node.startUnit + 1] - piece(node.startUnit, from: node.startPiece, to: nil, hyphenated: false)
        }
        ends = nodes.map { node in
            guard node.endUnit >= 0 else { return .zero }
            let unit = units[node.endUnit]
            let whole = LineMetrics(natural: unit.width, spaces: 0, ideographicGaps: 0, letterGaps: unit.letterGaps)
            let tail = piece(node.endUnit, from: 0, to: node.endPiece, hyphenated: node.addsHyphen)
            return prefix[node.endUnit + 1] - whole + tail
        }
    }

    /// Whether the text has nothing to set.
    public var isEmpty: Bool {
        units.isEmpty
    }

    /// The paragraph's width set on one line with natural spacing.
    public var naturalWidth: Double {
        isEmpty ? 0 : metrics(from: 0, to: nodes.count - 1).natural
    }

    /// Breaks the paragraph into lines of one width.
    public func layout(
        width: Double,
        policy: BreakPolicy = .standard,
        strategy: BreakStrategy = .totalFit
    ) throws(TotalFitError) -> ParagraphLayout {
        try layout(widths: [width], policy: policy, strategy: strategy)
    }

    /// Breaks the paragraph into lines with one width per line; the last width repeats.
    public func layout(
        widths: [Double],
        policy: BreakPolicy = .standard,
        strategy: BreakStrategy = .totalFit
    ) throws(TotalFitError) -> ParagraphLayout {
        guard !widths.isEmpty else { throw .invalidWidth(0) }
        for width in widths where !(width.isFinite && width > 0) {
            throw .invalidWidth(width)
        }
        try policy.validate()
        guard !isEmpty else { return ParagraphLayout(lines: [], demerits: 0, pass: .fit) }
        return LineBreaker(paragraph: self, policy: policy, widths: widths).layout(strategy: strategy)
    }
}

// MARK: - Measuring lines

extension Paragraph {
    func pieceMetrics(unit index: Int, from start: Int, to end: Int?, hyphenated: Bool) -> (width: Double, gaps: Int) {
        Self.pieceMetrics(units[index], from: start, to: end, hyphenated: hyphenated)
    }

    static func pieceMetrics(_ unit: Unit, from start: Int, to end: Int?, hyphenated: Bool) -> (width: Double, gaps: Int) {
        guard let pieces = unit.pieces else { return (unit.width, unit.letterGaps) }
        let count = pieces.offsets.count
        let cell = start * count + (end ?? count - 1)
        let graphemes = pieces.graphemes[cell] + (hyphenated ? 1 : 0)
        return (
            hyphenated ? pieces.hyphenWidths[cell] : pieces.widths[cell],
            unit.isLetterSpaced ? max(0, graphemes - 1) : 0
        )
    }

    func pieceText(unit index: Int, from start: Int, to end: Int?) -> String {
        let unit = units[index]
        guard let pieces = unit.pieces else { return unit.text }
        let lower = pieces.offsets[start]
        let upper = pieces.offsets[end ?? pieces.offsets.count - 1]
        return String(unit.characters[lower..<upper])
    }

    /// What a line from break node `start` to break node `end` holds, in constant time.
    @inline(__always)
    func metrics(from start: Int, to end: Int) -> LineMetrics {
        let firstUnit = nodes[start].startUnit
        guard firstUnit != nodes[end].endUnit else {
            // A line inside one word, from one of its break points to another.
            let piece = pieceMetrics(
                unit: firstUnit, from: nodes[start].startPiece, to: nodes[end].endPiece, hyphenated: nodes[end].addsHyphen
            )
            return LineMetrics(natural: piece.width, spaces: 0, ideographicGaps: 0, letterGaps: piece.gaps)
        }
        return ends[end] - starts[start]
    }
}

// MARK: - Preparing

extension Paragraph {
    struct Segment {
        /// The characters, soft hyphens left out.
        var text: String
        var characters: [Character]
        var softHyphens: [Int]
        var isIdeographic: Bool
        var junction: Junction?
        var isBreakable = true
    }

    /// Splits text into words at whitespace, and each ideograph into its own unit.
    static func segment(_ text: String) -> [Segment] {
        var segments: [Segment] = []
        var current: [Character] = []
        var currentText = ""
        var softHyphens: [Int] = []
        var isAfterSpace = false

        func append(_ text: String, _ characters: [Character], softHyphens: [Int], isIdeographic: Bool) {
            var segment = Segment(text: text, characters: characters, softHyphens: softHyphens, isIdeographic: isIdeographic)
            if let previous = segments.last {
                segment.junction = isAfterSpace ? .space : .ideographic
                if !isAfterSpace, let before = previous.characters.last, let after = characters.first {
                    segment.isBreakable = CharacterClass.allowsBreak(after: before, before: after)
                }
            }
            isAfterSpace = false
            segments.append(segment)
        }

        func flushWord() {
            guard !current.isEmpty else { return }
            append(currentText, current, softHyphens: softHyphens, isIdeographic: false)
            current = []
            currentText = ""
            softHyphens = []
        }

        for character in text {
            if CharacterClass.isBreakingWhitespace(character) {
                flushWord()
                isAfterSpace = !segments.isEmpty
            } else if CharacterClass.isSoftHyphen(character) {
                if !current.isEmpty { softHyphens.append(current.count) }
            } else if CharacterClass.isIdeographic(character) {
                flushWord()
                append(String(character), [character], softHyphens: [], isIdeographic: true)
            } else {
                current.append(character)
                currentText.append(character)
            }
        }
        flushWord()
        return segments
    }

    private static func makeUnit(
        _ segment: Segment,
        hyphenation: Hyphenation,
        width: (String) throws(TotalFitError) -> Double
    ) throws(TotalFitError) -> Unit {
        let characters = segment.characters
        let text = segment.text
        let unitWidth = try width(text)
        if segment.isIdeographic {
            let hangs = CharacterClass.isHangingIdeographicPunctuation(characters[0])
            return Unit(
                text: text, characters: characters, width: unitWidth, letterGaps: 0, isLetterSpaced: false,
                isIdeographic: true, pieces: nil, quoteWidth: 0, punctuationWidth: hangs ? unitWidth : 0
            )
        }

        let isLetterSpaced = !characters.contains(where: CharacterClass.isCursive)
        var quoteWidth = 0.0
        if let first = characters.first, CharacterClass.isOpeningQuote(first) {
            quoteWidth = try width(String(first))
        }
        var suffixStart = characters.count
        while suffixStart > 0, CharacterClass.isTrailingPunctuation(characters[suffixStart - 1]) {
            suffixStart -= 1
        }
        var punctuationWidth = 0.0
        if suffixStart < characters.count {
            punctuationWidth = try width(String(characters[suffixStart...]))
        }

        let breaks = breakOffsets(in: characters, softHyphens: segment.softHyphens, hyphenation: hyphenation)
        var pieces: Pieces?
        if !breaks.isEmpty {
            pieces = try makePieces(characters, unitWidth: unitWidth, breaks: breaks, width: width)
        }
        return Unit(
            text: text, characters: characters, width: unitWidth,
            letterGaps: isLetterSpaced ? characters.count - 1 : 0, isLetterSpaced: isLetterSpaced,
            isIdeographic: false, pieces: pieces, quoteWidth: quoteWidth, punctuationWidth: punctuationWidth
        )
    }

    /// Break offsets inside a word: soft hyphens, hyphenation points, then existing hyphens.
    private static func breakOffsets(
        in characters: [Character],
        softHyphens: [Int],
        hyphenation: Hyphenation
    ) -> [(offset: Int, isExplicit: Bool)] {
        guard characters.count > 1 else { return [] }
        var breaks: [Int: Bool] = [:]
        for offset in softHyphens where offset > 0 && offset < characters.count {
            breaks[offset] = false
        }
        if hyphenation.isEnabled {
            var runStart: Int?
            for index in 0...characters.count {
                if index < characters.count, characters[index].isLetter {
                    if runStart == nil { runStart = index }
                } else if let start = runStart {
                    for point in hyphenation.points(in: String(characters[start..<index])) {
                        breaks[start + point] = breaks[start + point] ?? false
                    }
                    runStart = nil
                }
            }
        }
        if characters.count > 2 {
            for index in 1..<(characters.count - 1) where CharacterClass.isExplicitHyphen(characters[index]) {
                let before = characters[index - 1]
                let after = characters[index + 1]
                if before.isLetter || before.isNumber, after.isLetter || after.isNumber {
                    breaks[index + 1] = true
                }
            }
        }
        return breaks.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private static func makePieces(
        _ characters: [Character],
        unitWidth: Double,
        breaks: [(offset: Int, isExplicit: Bool)],
        width: (String) throws(TotalFitError) -> Double
    ) throws(TotalFitError) -> Pieces {
        let offsets = [0] + breaks.map(\.offset) + [characters.count]
        let isExplicit = [false] + breaks.map(\.isExplicit) + [false]
        let count = offsets.count
        var widths = [Double](repeating: 0, count: count * count)
        var hyphenWidths = [Double](repeating: 0, count: count * count)
        var graphemes = [Int](repeating: 0, count: count * count)
        for start in 0..<(count - 1) {
            for end in (start + 1)..<count {
                let cell = start * count + end
                let piece = String(characters[offsets[start]..<offsets[end]])
                if start == 0, end == count - 1 {
                    widths[cell] = unitWidth
                } else {
                    widths[cell] = try width(piece)
                }
                graphemes[cell] = offsets[end] - offsets[start]
                guard end < count - 1 else { continue }
                if isExplicit[end] {
                    hyphenWidths[cell] = widths[cell]
                } else {
                    hyphenWidths[cell] = try width(piece + "-")
                }
            }
        }
        return Pieces(
            offsets: offsets, isExplicit: isExplicit, widths: widths,
            hyphenWidths: hyphenWidths, graphemes: graphemes
        )
    }
}
