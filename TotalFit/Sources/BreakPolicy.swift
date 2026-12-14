/// How far a line may stretch or shrink, and how far punctuation may hang past the margins.
///
/// Word spacing limits are fractions of the measured space. Ideographic limits are fractions of
/// an ideograph's width. `letterSpacing` is an absolute amount, in the units `measure` returns.
public struct BreakPolicy: Sendable, Hashable {
    public enum Mode: Sendable, Hashable {
        /// Spreads width the limits can't absorb across word spaces, so lines stay flush.
        case balanced
        /// Never spaces past `stretch` or `shrink`; leftover width stays in `residual`.
        case strict
    }

    public var mode: Mode
    /// How far a word space may stretch, as a fraction of its width.
    public var stretch: Double
    /// How far a word space may shrink, as a fraction of its width, at most 1.
    public var shrink: Double
    /// The largest letter spacing between the graphemes of a word.
    public var letterSpacing: Double
    /// How far the gap between ideographs may open, as a fraction of an ideograph's width.
    public var ideographicStretch: Double
    /// How far the gap between ideographs may close, as a fraction of an ideograph's width, at most 0.5.
    public var ideographicShrink: Double
    /// The fraction of a word's trailing punctuation that hangs past the end edge.
    public var hangPunctuation: Double
    /// The fraction of a word's opening quote that hangs past the start edge.
    public var hangQuotes: Double
    /// The fraction of a trailing ideographic comma or full stop (，。、．) that hangs past the end edge.
    public var hangIdeographicPunctuation: Double
    /// The fraction of the width the last line should fill.
    public var lastLineFill: Double

    public init(
        mode: Mode = .balanced,
        stretch: Double = 0.6,
        shrink: Double = 0.25,
        letterSpacing: Double = 0.3,
        ideographicStretch: Double = 0.25,
        ideographicShrink: Double = 0,
        hangPunctuation: Double = 1,
        hangQuotes: Double = 0.3,
        hangIdeographicPunctuation: Double = 0,
        lastLineFill: Double = 0.33
    ) {
        self.mode = mode
        self.stretch = stretch
        self.shrink = shrink
        self.letterSpacing = letterSpacing
        self.ideographicStretch = ideographicStretch
        self.ideographicShrink = ideographicShrink
        self.hangPunctuation = hangPunctuation
        self.hangQuotes = hangQuotes
        self.hangIdeographicPunctuation = hangIdeographicPunctuation
        self.lastLineFill = lastLineFill
    }

    /// fast-justify's defaults, with ideographic punctuation kept inside the margins.
    public static let standard = BreakPolicy()

    func validate() throws(TotalFitError) {
        let values = [
            stretch, shrink, letterSpacing, ideographicStretch, ideographicShrink,
            hangPunctuation, hangQuotes, hangIdeographicPunctuation, lastLineFill,
        ]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw .invalidPolicy("Policy values must be finite and nonnegative")
        }
        guard shrink <= 1, ideographicShrink <= 0.5 else {
            throw .invalidPolicy("shrink must be at most 1 and ideographicShrink at most 0.5")
        }
        guard hangPunctuation <= 1, hangQuotes <= 1, hangIdeographicPunctuation <= 1, lastLineFill <= 1 else {
            throw .invalidPolicy("Hang fractions and lastLineFill must be at most 1")
        }
    }
}

/// How a paragraph chooses its breaks.
public enum BreakStrategy: Sendable, Hashable {
    /// Knuth–Plass: chooses every break in the paragraph together for the lowest total demerits.
    case totalFit
    /// Fills each line as far as it goes before moving on, as most text engines do.
    case firstFit
}
