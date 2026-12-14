import CoreGraphics
import CoreText
import Foundation
import Testing
import TotalFit
@testable import TotalFitUI

/// Checks that what Core Text draws lands where the layout planned it.
struct ConformanceTests {
    static let texts: [String] = [
        """
        Most text engines set one line at a time, so a justified paragraph leaves some gaps far wider \
        than others. Choosing every break in the paragraph together spreads the spacing evenly, and \
        “quoted” words, hyphenated compounds like state-of-the-art, and emoji 👩‍👩‍👧 all keep their places.
        """,
        """
        浏览器一次只排一行，所以两端对齐的段落里，有些空隙会比别的宽得多。整段一起选择断点，\
        能让间距分布得更均匀；逗号、句号这类标点不能出现在行首，「开引号」也不能留在行尾。
        """,
        """
        TotalFit 用 Core Text 量出每个汉字和每个 English word 的宽度，再用 Knuth–Plass \
        算法一次性选出整段的断点，让中英文混排的段落两端对齐、间距均匀。
        """,
    ]

    static let widths: [Double] = [200, 280, 360]
    static let font = JustifiedTextFont.system(size: 17)

    @Test(arguments: texts, widths)
    func drawnGlyphsEndWhereTheLayoutSays(text: String, width: Double) throws {
        let renderer = JustifiedTextRenderer(font: Self.font)
        let paragraph = try Self.font.prepare(text, hyphenation: .system(locale: Locale(identifier: "en_US")))
        let layout = try paragraph.layout(width: width)
        #expect(layout.pass != .overflow)
        for line in layout.lines {
            for fragment in line.fragments {
                let runs = renderer.glyphRuns(for: fragment)
                let start = runs.flatMap(\.positions).map(\.x).min() ?? 0
                let end = runs.flatMap { run in
                    zip(run.positions, run.advances).map { $0.x + $1.width }
                }.max() ?? 0
                // Core Text may inset a glyph inside its own advance, as with fullwidth brackets.
                #expect(Double(start) >= fragment.x - 0.01, "\(fragment.text) starts at \(start)")
                #expect(abs(Double(end) - (fragment.x + fragment.advance)) < 0.01, "\(fragment.text) ends at \(end)")
            }
            if !line.isLast {
                #expect(abs(line.endX - (width + line.endHang)) < 0.02)
            }
        }
    }

    @Test(arguments: texts)
    func inkStaysWithinTheColumn(text: String) throws {
        let width = 300.0
        let layout = try Self.font.prepare(text).layout(width: width)
        let renderer = JustifiedTextRenderer(font: Self.font)
        let scale = 2.0
        let size = CGSize(width: width + 40, height: renderer.height(of: layout) + 20)
        let bitmap = try #require(Bitmap(size: size, scale: scale))
        bitmap.context.translateBy(x: 20, y: 10)
        renderer.draw(layout, in: bitmap.context, color: CGColor(gray: 0, alpha: 1))

        let maxHang = layout.lines.map(\.endHang).max() ?? 0
        let inkColumns = bitmap.inkColumns()
        let leftInk = (Double(try #require(inkColumns.min())) / scale) - 20
        let rightInk = (Double(try #require(inkColumns.max())) / scale) - 20
        #expect(leftInk >= -2)
        #expect(rightInk <= width + maxHang + 2)
        #expect(rightInk >= width - 6)
    }

    /// The shaper skips the ligature attribute and Core Text's fallback cascade for speed; the
    /// widths must still be the ones Core Text sets with them.
    @Test(arguments: [
        JustifiedTextFont.system(size: 17), .system(size: 17, language: "zh-Hans"), .system(size: 17, language: "ja"),
        JustifiedTextFont(name: "NewYork-Regular", size: 17),
    ])
    func measurementMatchesCoreTextLine(font: JustifiedTextFont) {
        let texts = [
            "office", "afflict", "Typography", "a b", "水", "中文", "あ", "カ", "한", "👩‍👩‍👧", "é", "Ⅻ", "𠀋",
        ]
        func coreTextWidth(_ text: String) -> Double {
            let attributes: [CFString: Any] = [kCTFontAttributeName: font.ctFont, kCTLigatureAttributeName: 0]
            let string = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)!
            return Double(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
        }
        for text in texts {
            #expect(abs(font.width(of: text) - coreTextWidth(text)) < 0.001, "\(text)")
        }
        // CJK punctuation keeps the width it has inside a line, not the half width Core Text
        // gives it at a line's edge.
        for mark in ["，", "。", "：", "「", "」", "（", "、"] {
            let inside = coreTextWidth("水\(mark)水") - 2 * coreTextWidth("水")
            #expect(abs(font.width(of: mark) - inside) < 0.01, "\(mark) \(font.width(of: mark)) vs \(inside)")
        }
    }
}

/// A grayscale bitmap with a y-down coordinate system, like a view's.
private struct Bitmap {
    let context: CGContext
    let pixelWidth: Int
    let pixelHeight: Int

    init?(size: CGSize, scale: Double) {
        pixelWidth = Int(ceil(size.width * scale))
        pixelHeight = Int(ceil(size.height * scale))
        guard let context = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: pixelWidth,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        self.context = context
    }

    func inkColumns() -> [Int] {
        guard let data = context.data else { return [] }
        let pixels = data.bindMemory(to: UInt8.self, capacity: pixelWidth * pixelHeight)
        return (0..<pixelWidth).filter { column in
            (0..<pixelHeight).contains { row in pixels[row * pixelWidth + column] < 128 }
        }
    }
}
