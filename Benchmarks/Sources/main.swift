import CoreGraphics
import CoreText
import Foundation
import TotalFit
import TotalFitUI

// Times each stage of setting a paragraph on macOS. Run in release:
//   swift run -c release TotalFitBenchmarks [iterations]

let english = """
Most text engines set a paragraph one line at a time. They fill each line as far as it goes, \
then stretch its spaces to reach the margin, so a justified column ends up with some gaps far \
wider than others. TotalFit chooses every break in the paragraph together, the way TeX has \
since 1981: each candidate line gets a cost from how far its spaces stretch or shrink, and the \
search keeps the cheapest way to reach every possible break before it moves on.
"""
let chinese = """
大多数排版引擎一次只排一行：先把这一行尽量填满，再把剩下的宽度摊到空隙里，\
所以两端对齐的段落常常疏密不均。TotalFit 把整段的断点放在一起比较，\
为每个候选行计算拉伸或压缩的代价，再选出总代价最低的组合。中文没有词间空格，\
多出来的宽度分到字与字之间；逗号、句号不会出现在行首，「开引号」也不会留在行尾。
"""
let mixed = """
在中英文混排的段落里，排版引擎先用 Core Text 量出每个汉字和每个 English word 的宽度，\
再用 Knuth–Plass 算法一次性选出整段的断点。TotalFit 让这样的段落两端对齐、间距均匀：\
汉字之间可以断行，而 hyphenation 只作用于英文单词。
"""

struct Case {
    var name: String
    var text: String
    var font: JustifiedTextFont
    var hyphenation: Hyphenation
}

let latin = JustifiedTextFont.system(size: 17)
let han = JustifiedTextFont.system(size: 17, language: "zh-Hans")
let hyphenation = Hyphenation.system(locale: Locale(identifier: "en_US"))
let cases = [
    Case(name: "english", text: english, font: latin, hyphenation: hyphenation),
    Case(name: "chinese", text: chinese, font: han, hyphenation: .none),
    Case(name: "mixed", text: mixed, font: han, hyphenation: hyphenation),
    Case(name: "english x20", text: Array(repeating: english, count: 20).joined(separator: " "), font: latin, hyphenation: hyphenation),
    Case(name: "chinese x20", text: Array(repeating: chinese, count: 20).joined(), font: han, hyphenation: .none),
]

/// The median time of `body`, in microseconds.
func median(_ iterations: Int, _ body: () throws -> Void) rethrows -> Double {
    var samples: [Double] = []
    for _ in 0..<iterations {
        let start = ContinuousClock.now
        try body()
        let duration = ContinuousClock.now - start
        samples.append(Double(duration.components.seconds) * 1e6 + Double(duration.components.attoseconds) / 1e12)
    }
    return samples.sorted()[samples.count / 2]
}

func format(_ microseconds: Double) -> String {
    let text = microseconds >= 1000
        ? String(format: "%.2f ms", microseconds / 1000)
        : String(format: "%.1f us", microseconds)
    return text.padding(toLength: 12, withPad: " ", startingAt: 0)
}

/// A font no cache has seen: the same face at a size nudged by a new amount each time.
nonisolated(unsafe) var fontCount = 0
func unseenFont(like font: JustifiedTextFont) -> JustifiedTextFont {
    fontCount += 1
    return JustifiedTextFont(CTFontCreateCopyWithAttributes(font.ctFont, 17 + CGFloat(fontCount) * 1e-6, nil, nil))
}

let context = CGContext(
    data: nil, width: 400, height: 4000, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
let black = CGColor(gray: 0, alpha: 1)
let iterations = CommandLine.arguments.dropFirst().first.flatMap(Int.init) ?? 25

print("case        prepare cold  prepare warm  layout 300pt  layout/width  draw 300pt    first frame   lines")
for item in cases {
    let renderer = JustifiedTextRenderer(font: item.font)
    let prepareCold = try median(iterations) {
        _ = try unseenFont(like: item.font).prepare(item.text, hyphenation: item.hyphenation)
    }
    let prepareWarm = try median(iterations) { _ = try item.font.prepare(item.text, hyphenation: item.hyphenation) }
    let paragraph = try item.font.prepare(item.text, hyphenation: item.hyphenation)
    let layoutOnce = try median(iterations) { _ = try paragraph.layout(width: 300) }
    // Dragging a column-width slider from 120 to 360 points.
    let sweep = try median(max(3, iterations / 5)) {
        for width in 120...360 { _ = try paragraph.layout(width: Double(width)) }
    } / 241
    let layout = try paragraph.layout(width: 300)
    let draw = median(iterations) { renderer.draw(layout, in: context, color: black) }
    // Shaping is cold; Core Graphics' glyph cache for the drawn size is warm.
    let firstFrame = try median(iterations) {
        let paragraph = try unseenFont(like: item.font).prepare(item.text, hyphenation: item.hyphenation)
        renderer.draw(try paragraph.layout(width: 300), in: context, color: black)
    }
    print(
        item.name.padding(toLength: 12, withPad: " ", startingAt: 0)
            + [prepareCold, prepareWarm, layoutOnce, sweep, draw, firstFrame].map(format).joined(separator: "  "),
        layout.lines.count
    )
}
