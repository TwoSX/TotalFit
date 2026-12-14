/// Chooses a paragraph's breaks, either together (Knuth–Plass) or one line at a time.
///
/// The total-fit search is a dynamic program over break nodes, with one state per line slot
/// and fitness class, as in Knuth and Plass's algorithm and fast-justify's solver. It runs up to
/// three passes: within the policy's limits, then with emergency stretch, then allowing overflow.
struct LineBreaker {
    private static let fitnessClasses = 4
    private static let adjacentFitnessPenalty = 100.0
    private static let hyphenPenalty = 50.0
    private static let explicitHyphenPenalty = 20.0
    private static let consecutiveHyphenPenalty = 200.0
    private static let finalHyphenPenalty = 200.0

    let paragraph: Paragraph
    let policy: BreakPolicy
    let widths: [Double]
    /// Whether the total-fit search skips starts it can prove useless; tests turn it off to check
    /// that skipping never changes the result.
    var prunes = true
    private let fitter: LineFitter
    private let startHangs: [Double]
    private let endHangs: [Double]

    init(paragraph: Paragraph, policy: BreakPolicy, widths: [Double]) {
        self.paragraph = paragraph
        self.policy = policy
        self.widths = widths
        fitter = LineFitter(policy: policy, space: paragraph.spaceWidth, ideograph: paragraph.ideographWidth)
        startHangs = paragraph.nodes.map { node in
            guard !node.isHyphen, node.startUnit < paragraph.units.count else { return 0 }
            return paragraph.units[node.startUnit].quoteWidth * policy.hangQuotes
        }
        endHangs = paragraph.nodes.map { node in
            guard !node.isHyphen, node.endUnit >= 0 else { return 0 }
            let unit = paragraph.units[node.endUnit]
            return unit.punctuationWidth * (unit.isIdeographic ? policy.hangIdeographicPunctuation : policy.hangPunctuation)
        }
    }

    private var lastNode: Int {
        paragraph.nodes.count - 1
    }

    private func width(forLine index: Int) -> Double {
        widths[min(index, widths.count - 1)]
    }

    func layout(strategy: BreakStrategy) -> ParagraphLayout {
        switch strategy {
        case .totalFit:
            let (breaks, pass) = totalFit()
            return makeLayout(breaks: breaks, pass: pass)
        case .firstFit:
            let breaks = firstFit()
            return makeLayout(breaks: breaks, pass: firstPass(accepting: breaks))
        }
    }

    // MARK: Scoring

    private func candidate(from start: Int, to end: Int, width: Double, metrics: LineMetrics, isEmergency: Bool) -> LineFit {
        var line = fitter.fit(
            width: width,
            metrics: metrics,
            startHang: startHangs[start],
            endHang: endHangs[end],
            isLast: end == lastNode,
            isContinued: start > 0,
            isEmergency: isEmergency
        )
        if line.demerits.isFinite { line.demerits += hyphenPenalty(from: start, to: end) }
        return line
    }

    private func hyphenPenalty(from start: Int, to end: Int) -> Double {
        let isAfterHyphen = paragraph.nodes[start].isHyphen
        switch paragraph.nodes[end].kind {
        case let .hyphen(isExplicit):
            return (isExplicit ? Self.explicitHyphenPenalty : Self.hyphenPenalty)
                + (isAfterHyphen ? Self.consecutiveHyphenPenalty : 0)
        case .end:
            return isAfterHyphen ? Self.finalHyphenPenalty : 0
        case .start, .junction:
            return 0
        }
    }

    private func isAccepted(_ line: LineFit, in pass: ParagraphLayout.Pass) -> Bool {
        line.demerits.isFinite && !(pass == .emergency && line.residual < -0.01)
    }

    // MARK: Total fit

    private func totalFit() -> (breaks: [Int], pass: ParagraphLayout.Pass) {
        let stride = widths.count * Self.fitnessClasses
        var costs = [Double](repeating: .infinity, count: paragraph.nodes.count * stride)
        var previous = [Int](repeating: -1, count: costs.count)
        for pass in [ParagraphLayout.Pass.fit, .emergency] where search(pass, costs: &costs, previous: &previous) {
            return (trace(costs: costs, previous: previous), pass)
        }
        // Overflow accepts every line, so it always reaches the end.
        _ = search(.overflow, costs: &costs, previous: &previous)
        return (trace(costs: costs, previous: previous), .overflow)
    }

    /// Fills `costs` with the cheapest way to reach each (node, line slot, fitness) state.
    private func search(_ pass: ParagraphLayout.Pass, costs: inout [Double], previous: inout [Int]) -> Bool {
        let slots = widths.count
        let classes = Self.fitnessClasses
        let stride = slots * classes
        for index in costs.indices {
            costs[index] = .infinity
            previous[index] = -1
        }
        costs[1] = 0 // node 0, first line slot, decent fitness
        var reachable = [0]
        let isEmergency = pass != .fit
        // Earlier starts only make a line wider, so once one is too tight the rest are too.
        let stopsAtTightLine = pass != .overflow && !(policy.mode == .strict && pass == .fit)
        let widest = widths.max() ?? 0
        let narrowest = widths.min() ?? 0
        let widestStartHang = startHangs.max() ?? 0
        let unreachableLimit = widest + (endHangs.max() ?? 0) + widestStartHang + 0.01
        // In the balanced fit pass a line stretched past its limit is rejected, so the starts
        // nearest each end, whose lines are certainly too loose, can be skipped without scoring.
        let skipsLooseLines = prunes && pass == .fit && policy.mode == .balanced

        for end in 1...lastNode {
            let tightLimit = widest + endHangs[end] + widestStartHang + 0.01
            var upper = reachable.count
            if skipsLooseLines, end != lastNode {
                upper = firstCertainlyLoose(in: reachable, end: end, target: narrowest + endHangs[end])
            }
            for start in reachable[..<upper].reversed() {
                let metrics = paragraph.metrics(from: start, to: end)
                let isTooTight = metrics.natural - fitter.shrinkCapacity(metrics) > tightLimit
                if isTooTight, stopsAtTightLine {
                    // When even the last reached node is too far from this end, whatever its
                    // hang, it's too far from every later end too, and so is every other start:
                    // the pass can't finish.
                    if prunes, start == reachable.last, upper == reachable.count,
                       metrics.natural - fitter.shrinkCapacity(metrics) > unreachableLimit {
                        return false
                    }
                    break
                }
                var fittedWidth = -1.0
                var line = LineFit()
                for slot in 0..<slots {
                    let base = (start * slots + slot) * classes
                    guard (base..<(base + classes)).contains(where: { costs[$0].isFinite }) else { continue }
                    if widths[slot] != fittedWidth {
                        fittedWidth = widths[slot]
                        line = candidate(from: start, to: end, width: fittedWidth, metrics: metrics, isEmergency: isEmergency)
                    }
                    guard isAccepted(line, in: pass) else { continue }
                    let target = (end * slots + min(slot + 1, slots - 1)) * classes + line.fitness
                    for fitness in 0..<classes where costs[base + fitness].isFinite {
                        let adjacent = start > 0 && abs(fitness - line.fitness) > 1 ? Self.adjacentFitnessPenalty : 0
                        let total = costs[base + fitness] + line.demerits + adjacent
                        if total < costs[target] {
                            costs[target] = total
                            previous[target] = base + fitness
                        }
                    }
                }
                if isTooTight { break }
            }
            let base = end * stride
            if (base..<(base + stride)).contains(where: { costs[$0].isFinite }) {
                reachable.append(end)
            }
        }
        let base = lastNode * stride
        return (base..<(base + stride)).contains { costs[$0].isFinite }
    }

    /// The index of the first start in `starts` (ascending) whose line to `end` is too loose for
    /// the fit pass even with no hanging at its start. A later start only shortens the line, so
    /// this gallops back from the nearest start, then bisects.
    private func firstCertainlyLoose(in starts: [Int], end: Int, target: Double) -> Int {
        // The margin covers the rounding by which piece widths may break that order.
        func isLoose(_ index: Int) -> Bool {
            let metrics = paragraph.metrics(from: starts[index], to: end)
            return target - metrics.natural > fitter.stretchCapacity(metrics) * LineFitter.cubeRootOfTwo + 1
        }
        var high = starts.count
        var step = 1
        var low = high - step
        while low > 0, isLoose(low) {
            high = low
            step *= 2
            low = max(0, high - step)
        }
        while low < high {
            let middle = (low + high) / 2
            if isLoose(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    private func trace(costs: [Double], previous: [Int]) -> [Int] {
        let stride = widths.count * Self.fitnessClasses
        let base = lastNode * stride
        var state = (base..<(base + stride)).min { costs[$0] < costs[$1] } ?? base
        var breaks = [lastNode]
        while previous[state] >= 0 {
            state = previous[state]
            breaks.append(state / stride)
        }
        return breaks.reversed()
    }

    // MARK: First fit

    private func firstFit() -> [Int] {
        var breaks = [0]
        var start = 0
        while start < lastNode {
            let width = width(forLine: breaks.count - 1)
            var end = start + 1
            while end < lastNode, paragraph.metrics(from: start, to: end + 1).natural <= width {
                end += 1
            }
            breaks.append(end)
            start = end
        }
        return breaks
    }

    private func firstPass(accepting breaks: [Int]) -> ParagraphLayout.Pass {
        for pass in [ParagraphLayout.Pass.fit, .emergency] {
            let isAccepted = zip(breaks, breaks.dropFirst()).enumerated().allSatisfy { index, pair in
                let line = candidate(
                    from: pair.0, to: pair.1, width: width(forLine: index),
                    metrics: paragraph.metrics(from: pair.0, to: pair.1), isEmergency: pass != .fit
                )
                return self.isAccepted(line, in: pass)
            }
            if isAccepted { return pass }
        }
        return .overflow
    }

    // MARK: Output

    private func makeLayout(breaks: [Int], pass: ParagraphLayout.Pass) -> ParagraphLayout {
        var lines: [ParagraphLayout.Line] = []
        var total = 0.0
        var previousFitness = 1
        for (index, (start, end)) in zip(breaks, breaks.dropFirst()).enumerated() {
            let metrics = paragraph.metrics(from: start, to: end)
            var line = candidate(
                from: start, to: end, width: width(forLine: index), metrics: metrics, isEmergency: pass != .fit
            )
            if start > 0, abs(previousFitness - line.fitness) > 1 {
                line.demerits += Self.adjacentFitnessPenalty
            }
            previousFitness = line.fitness
            total += line.demerits
            lines.append(makeLine(from: start, to: end, fit: line))
        }
        return ParagraphLayout(lines: lines, demerits: total, pass: pass)
    }

    private func makeLine(from start: Int, to end: Int, fit: LineFit) -> ParagraphLayout.Line {
        let first = paragraph.nodes[start]
        let last = paragraph.nodes[end]
        var fragments: [ParagraphLayout.Line.Fragment] = []
        var text = ""
        var x = -fit.startHang
        for index in first.startUnit...last.endUnit {
            if index > first.startUnit, let junction = paragraph.junctions[index] {
                switch junction {
                case .space:
                    x += paragraph.spaceWidth + fit.wordSpacing
                    text += " "
                case .ideographic:
                    x += fit.ideographicSpacing
                }
            }
            let from = index == first.startUnit ? first.startPiece : 0
            let to = index == last.endUnit ? last.endPiece : nil
            let hyphenated = index == last.endUnit && last.addsHyphen
            let piece = paragraph.pieceMetrics(unit: index, from: from, to: to, hyphenated: hyphenated)
            let pieceText = paragraph.pieceText(unit: index, from: from, to: to) + (hyphenated ? "-" : "")
            let letterSpacing = paragraph.units[index].isLetterSpaced ? fit.letterSpacing : 0
            let advance = piece.width + letterSpacing * Double(piece.gaps)
            fragments.append(.init(
                text: pieceText, x: x, naturalWidth: piece.width, letterSpacing: letterSpacing, advance: advance
            ))
            x += advance
            text += pieceText
        }
        return ParagraphLayout.Line(
            text: text,
            fragments: fragments,
            width: fit.width,
            naturalWidth: fit.natural,
            wordSpacing: fit.wordSpacing,
            letterSpacing: fit.letterSpacing,
            ideographicSpacing: fit.ideographicSpacing,
            startHang: fit.startHang,
            endHang: fit.endHang,
            residual: fit.residual,
            isHyphenated: last.addsHyphen,
            isLast: end == lastNode,
            demerits: fit.demerits,
            fitness: ParagraphLayout.Line.Fitness(rawValue: fit.fitness) ?? .decent
        )
    }
}
