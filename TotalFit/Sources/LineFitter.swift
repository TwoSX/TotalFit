import Foundation

/// What a candidate line holds between two break points.
struct LineMetrics {
    static let zero = LineMetrics(natural: 0, spaces: 0, ideographicGaps: 0, letterGaps: 0)

    var natural: Double
    var spaces: Int
    var ideographicGaps: Int
    var letterGaps: Int

    static func + (lhs: LineMetrics, rhs: LineMetrics) -> LineMetrics {
        LineMetrics(
            natural: lhs.natural + rhs.natural,
            spaces: lhs.spaces + rhs.spaces,
            ideographicGaps: lhs.ideographicGaps + rhs.ideographicGaps,
            letterGaps: lhs.letterGaps + rhs.letterGaps
        )
    }

    static func - (lhs: LineMetrics, rhs: LineMetrics) -> LineMetrics {
        LineMetrics(
            natural: lhs.natural - rhs.natural,
            spaces: lhs.spaces - rhs.spaces,
            ideographicGaps: lhs.ideographicGaps - rhs.ideographicGaps,
            letterGaps: lhs.letterGaps - rhs.letterGaps
        )
    }
}

struct LineFit {
    var width = 0.0
    var natural = 0.0
    var wordSpacing = 0.0
    var letterSpacing = 0.0
    var ideographicSpacing = 0.0
    var startHang = 0.0
    var endHang = 0.0
    var residual = 0.0
    var demerits = 0.0
    var fitness = 1
}

/// Scores one candidate line. The cost model follows fast-justify's `fitLine`
/// (MIT, Aiden Bai), extended with ideographic gaps that stretch like word spaces.
struct LineFitter {
    private static let compressionPenalty = 2.0
    private static let emergencyStretch = 0.15
    /// How far past its stretch a balanced line may go before it's rejected.
    static let cubeRootOfTwo = cbrt(2.0)

    let policy: BreakPolicy
    let space: Double
    let ideograph: Double
    /// Keeps the strain ratios finite when a paragraph has no spaces to measure against.
    private let floor: Double

    init(policy: BreakPolicy, space: Double, ideograph: Double) {
        self.policy = policy
        self.space = space
        self.ideograph = ideograph
        floor = max(space, ideograph * 0.25, 1e-6)
    }

    func shrinkCapacity(_ metrics: LineMetrics) -> Double {
        Double(metrics.spaces) * space * policy.shrink
            + Double(metrics.ideographicGaps) * ideograph * policy.ideographicShrink
            + Double(metrics.letterGaps) * policy.letterSpacing
    }

    func stretchCapacity(_ metrics: LineMetrics) -> Double {
        Double(metrics.spaces) * space * policy.stretch
            + Double(metrics.ideographicGaps) * ideograph * policy.ideographicStretch
            + Double(metrics.letterGaps) * policy.letterSpacing
    }

    // swiftlint:disable:next function_parameter_count
    func fit(
        width: Double,
        metrics: LineMetrics,
        startHang: Double,
        endHang: Double,
        isLast: Bool,
        isContinued: Bool,
        isEmergency: Bool
    ) -> LineFit {
        let natural = metrics.natural
        let target = width + endHang + startHang
        // The last line keeps its natural spacing unless it overflows.
        let delta = isLast && natural <= target ? 0 : target - natural
        let isStretching = delta >= 0
        let spaceUnit = space * (isStretching ? policy.stretch : policy.shrink)
        let ideographUnit = ideograph * (isStretching ? policy.ideographicStretch : policy.ideographicShrink)
        let spaces = Double(metrics.spaces)
        let gaps = Double(metrics.ideographicGaps)
        let capacity = spaces * spaceUnit + gaps * ideographUnit + Double(metrics.letterGaps) * policy.letterSpacing
        let ratio = capacity > 0 ? min(1, abs(delta) / capacity) : 0
        let sign: Double = delta > 0 ? 1 : delta < 0 ? -1 : 0
        let unbounded = capacity > 0 ? delta / capacity : delta == 0 ? 0 : sign * .infinity

        var line = LineFit()
        line.width = width
        line.natural = natural
        line.startHang = startHang
        line.endHang = endHang
        // Report spacing only for gaps the line has, so a line of ideographs shows no word spacing.
        line.wordSpacing = metrics.spaces > 0 ? sign * ratio * spaceUnit : 0
        line.ideographicSpacing = metrics.ideographicGaps > 0 ? sign * ratio * ideographUnit : 0
        line.letterSpacing = metrics.letterGaps > 0 ? sign * ratio * policy.letterSpacing : 0
        line.residual = delta - sign * ratio * capacity
        line.fitness = unbounded < -0.5 ? 0 : unbounded <= 0.5 ? 1 : unbounded <= 1 ? 2 : 3
        finish(&line, metrics: metrics)

        let isOverfull = abs(line.residual) > 0.01
        if policy.mode == .balanced, !isEmergency, isBeyondStretch(delta, capacity) || isOverfull {
            line.demerits = .infinity
            return line
        }
        let gapNatural = spaces * space + gaps * ideograph
        let strain: Double = if isEmergency, delta > 0 {
            emergencyStrain(delta: delta, capacity: capacity, width: width, gapNatural: gapNatural)
        } else if policy.mode == .balanced {
            100 * cube(ratio + abs(line.residual) / max(capacity, gapNatural, floor))
        } else {
            100 * cube(ratio)
        }
        let endingCost = isLast && isContinued
            ? min(10000, 100 * cube(max(0, policy.lastLineFill * width - natural) / max(floor, stretchCapacity(metrics))))
            : 0
        let overflowCost = isOverfull
            ? Self.overflowCost(line.residual, mode: line.residual < 0 ? policy.mode : .strict)
            : 0
        line.demerits = 1 + strain * (delta < 0 ? Self.compressionPenalty : 1) + overflowCost + endingCost
        return line
    }

    /// In balanced mode, spreads what the limits left over across the line's primary gaps.
    private func finish(_ line: inout LineFit, metrics: LineMetrics) {
        guard policy.mode == .balanced, line.residual != 0 else { return }
        if metrics.spaces > 0 {
            let spaces = Double(metrics.spaces)
            let spacing = max(-space * policy.shrink, line.wordSpacing + line.residual / spaces)
            line.residual -= (spacing - line.wordSpacing) * spaces
            line.wordSpacing = spacing
        } else if metrics.ideographicGaps > 0 {
            let gaps = Double(metrics.ideographicGaps)
            let spacing = max(-ideograph * policy.ideographicShrink, line.ideographicSpacing + line.residual / gaps)
            line.residual -= (spacing - line.ideographicSpacing) * gaps
            line.ideographicSpacing = spacing
        }
        if abs(line.residual) < 1e-9 { line.residual = 0 }
    }

    private func isBeyondStretch(_ delta: Double, _ capacity: Double) -> Bool {
        delta > capacity * Self.cubeRootOfTwo + 0.01
    }

    private func emergencyStrain(delta: Double, capacity: Double, width: Double, gapNatural: Double) -> Double {
        100 * cube(delta / max(floor, capacity + min(width * Self.emergencyStretch, gapNatural)))
    }

    private static func overflowCost(_ residual: Double, mode: BreakPolicy.Mode) -> Double {
        mode == .balanced ? 1e6 + residual * residual * 1e4 : 1e4 + residual * residual * 100
    }

    private func cube(_ value: Double) -> Double {
        value * value * value
    }
}
