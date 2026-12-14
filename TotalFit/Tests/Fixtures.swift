import TotalFit

/// A deterministic stand-in for a font: fixed widths per character class.
enum Fixtures {
    static func measure(_ text: String) -> Double {
        text.reduce(0) { $0 + width(of: $1) }
    }

    static func width(of character: Character) -> Double {
        if character == " " { return 4 }
        if let scalar = character.unicodeScalars.first,
           (0x3000...0x9FFF).contains(scalar.value) || (0xFF00...0xFFEF).contains(scalar.value) {
            return 16
        }
        if ".,;:!?'’".contains(character) { return 3 }
        if character == "-" { return 4 }
        if character.unicodeScalars.count > 1 { return 16 }
        if character.isUppercase { return 9 }
        return 7
    }

    static let english = """
    Most text engines set one line at a time, so a justified paragraph leaves some gaps far wider \
    than others. Choosing every break in the paragraph together, as TeX has done since 1981, spreads \
    the spacing evenly. Each candidate line gets a badness from how far its spaces stretch or shrink, \
    and the search keeps the cheapest way to reach every possible break before moving on to the next.
    """

    static let chinese = """
    浏览器一次只排一行，所以两端对齐的段落里，有些空隙会比别的宽得多。整段一起选择断点，\
    就像 TeX 自一九八一年以来所做的那样，能让间距分布得更均匀。中文没有词间空格，\
    多出来的宽度要分到字与字之间；逗号、句号这类标点不能出现在行首，「开引号」也不能留在行尾。
    """

    static let mixed = """
    TotalFit 用 Core Text 量出每个汉字和每个 English word 的宽度，再用 Knuth–Plass \
    算法一次性选出整段的断点，让中英文混排的段落两端对齐、间距均匀。
    """

    static let corpora: [String] = [english, chinese, mixed]

    static func paragraph(
        _ text: String,
        hyphenation: Hyphenation = .none
    ) throws -> Paragraph {
        try Paragraph(text, hyphenation: hyphenation, measure: measure)
    }

    /// The text with whitespace removed and generated hyphens dropped, for comparing content.
    static func content(of layout: ParagraphLayout) -> String {
        layout.lines.map { line in
            line.isHyphenated ? String(line.text.dropLast()) : line.text
        }
        .joined()
        .filter { !$0.isWhitespace }
    }

    static func content(of text: String) -> String {
        text.filter { !$0.isWhitespace && $0 != "\u{00AD}" }
    }

    /// Splits words of six letters or more every three letters.
    static let everyThirdLetter = Hyphenation.custom { word in
        word.count < 6 ? [] : Array(stride(from: 3, to: word.count - 2, by: 3))
    }
}
