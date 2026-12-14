/// The lines a paragraph broke into at a width.
public struct ParagraphLayout: Sendable, Hashable {
    /// Which solving pass produced the layout, from best to worst.
    public enum Pass: Int, Sendable, Hashable, Comparable {
        /// Every line fits within the policy's limits.
        case fit
        /// Some line had to space past the limits, but nothing overflows.
        case emergency
        /// Some piece is wider than the line, so a line overflows its width.
        case overflow

        public static func < (lhs: Pass, rhs: Pass) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public let lines: [Line]
    /// The summed cost of every line; lower is better.
    public let demerits: Double
    public let pass: Pass

    public struct Line: Sendable, Hashable {
        public enum Fitness: Int, Sendable, Hashable {
            case tight, decent, loose, veryLoose
        }

        /// A word, word piece, or ideograph, placed on the line.
        public struct Fragment: Sendable, Hashable {
            /// The text to draw, including a generated hyphen.
            public let text: String
            /// Where the fragment starts, from the line's start edge. Negative when it hangs.
            public let x: Double
            /// The width `measure` returned for `text`.
            public let naturalWidth: Double
            /// The space to add between each pair of graphemes in `text`.
            public let letterSpacing: Double
            /// The fragment's width once letter spacing is added.
            public let advance: Double
        }

        /// The line's text, with single spaces between words and a generated hyphen.
        public let text: String
        public let fragments: [Fragment]
        /// The width the line was fitted to.
        public let width: Double
        /// The line's width before any spacing is added.
        public let naturalWidth: Double
        /// The space added to every word space.
        public let wordSpacing: Double
        /// The space added between the graphemes of a word.
        public let letterSpacing: Double
        /// The space added between adjacent ideographs, and between an ideograph and a word.
        public let ideographicSpacing: Double
        /// How far the line hangs past its start edge.
        public let startHang: Double
        /// How far the line hangs past its end edge.
        public let endHang: Double
        /// The width left over: positive when underfull, negative when overfull.
        public let residual: Double
        /// Whether the line ends in a generated hyphen.
        public let isHyphenated: Bool
        public let isLast: Bool
        /// The line's cost, including hyphen and fitness penalties.
        public let demerits: Double
        public let fitness: Fitness

        /// Where the last fragment ends, from the line's start edge.
        public var endX: Double {
            fragments.last.map { $0.x + $0.advance } ?? 0
        }
    }
}
