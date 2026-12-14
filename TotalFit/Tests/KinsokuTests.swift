import Testing
import TotalFit

struct KinsokuTests {
    static let lineStartProhibited = Set("，。、；：！？）」』》〉】”’…")
    static let lineEndProhibited = Set("（「『《〈【“‘")
    static let widths: [Double] = Array(stride(from: 90.0, through: 400, by: 7))

    @Test(arguments: [Fixtures.chinese, Fixtures.mixed], widths)
    func prohibitedPunctuationStaysOffLineEdges(text: String, width: Double) throws {
        let layout = try Fixtures.paragraph(text).layout(width: width)
        for (index, line) in layout.lines.enumerated() {
            if index > 0, let first = line.text.first {
                #expect(!Self.lineStartProhibited.contains(first), "line \(index) starts with \(first)")
            }
            if !line.isLast, let last = line.text.last {
                #expect(!Self.lineEndProhibited.contains(last), "line \(index) ends with \(last)")
            }
        }
    }

    @Test func ellipsisPairsStayTogether() throws {
        let text = String(repeating: "中", count: 9) + "……" + String(repeating: "文", count: 9)
        for width in stride(from: 40.0, through: 200, by: 4) {
            let layout = try Fixtures.paragraph(text).layout(width: width)
            for line in layout.lines.dropLast() {
                #expect(!line.text.hasSuffix("…") || line.text.hasSuffix("……"))
            }
        }
    }

    @Test func chineseLinesBreakBetweenIdeographs() throws {
        let layout = try Fixtures.paragraph(Fixtures.chinese).layout(width: 200)
        #expect(layout.lines.count > 3)
        for line in layout.lines where !line.isLast {
            #expect(line.ideographicSpacing >= 0)
            #expect(abs(line.endX - (line.width + line.endHang)) < 0.02)
        }
    }

    @Test func ideographicCommasHangWhenAllowed() throws {
        let policy = BreakPolicy(hangIdeographicPunctuation: 1)
        var sawHang = false
        for width in stride(from: 100.0, through: 400, by: 5) {
            let layout = try Fixtures.paragraph(Fixtures.chinese).layout(width: width, policy: policy)
            for line in layout.lines where !line.isLast {
                let endsInHangingMark = line.text.last.map { "，。、".contains($0) } ?? false
                #expect(line.endHang == (endsInHangingMark ? 16 : 0))
                sawHang = sawHang || line.endHang > 0
            }
        }
        #expect(sawHang)
    }
}
