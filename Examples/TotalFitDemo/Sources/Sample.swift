import Foundation

/// The paragraphs the demo sets. The text is content, so it isn't localized.
enum Sample: String, CaseIterable, Identifiable {
    case english
    case chinese
    case mixed
    case spanish

    var id: Self {
        self
    }

    var title: LocalizedStringResource {
        switch self {
        case .english: "English"
        case .chinese: "Chinese"
        case .mixed: "Mixed"
        case .spanish: "Spanish"
        }
    }

    var usesChineseFont: Bool {
        self == .chinese || self == .mixed
    }

    /// The locale whose hyphenation dictionary breaks the sample's words.
    var locale: Locale {
        switch self {
        case .english, .mixed: Locale(identifier: "en_US")
        case .chinese: Locale(identifier: "zh_Hans")
        case .spanish: Locale(identifier: "es_ES")
        }
    }

    var text: String {
        switch self {
        case .english:
            """
            Most text engines set a paragraph one line at a time. They fill each line as far as it goes, \
            then stretch its spaces to reach the margin, so a justified column ends up with some gaps far \
            wider than others. TotalFit chooses every break in the paragraph together, the way TeX has \
            since 1981: each candidate line gets a cost from how far its spaces stretch or shrink, and the \
            search keeps the cheapest way to reach every possible break before it moves on.
            """
        case .chinese:
            """
            大多数排版引擎一次只排一行：先把这一行尽量填满，再把剩下的宽度摊到空隙里，\
            所以两端对齐的段落常常疏密不均。TotalFit 把整段的断点放在一起比较，\
            为每个候选行计算拉伸或压缩的代价，再选出总代价最低的组合。中文没有词间空格，\
            多出来的宽度分到字与字之间；逗号、句号不会出现在行首，「开引号」也不会留在行尾。
            """
        case .mixed:
            """
            在中英文混排的段落里，排版引擎先用 Core Text 量出每个汉字和每个 English word 的宽度，\
            再用 Knuth–Plass 算法一次性选出整段的断点。TotalFit 让这样的段落两端对齐、间距均匀：\
            汉字之间可以断行，而 hyphenation 只作用于英文单词。
            """
        case .spanish:
            """
            La mayoría de los motores de texto componen un párrafo línea por línea, de modo que una \
            columna justificada termina con espacios mucho más anchos que otros. TotalFit elige todos \
            los cortes del párrafo a la vez, como hace TeX desde 1981, y reparte el espacio de manera \
            uniforme, con guiones donde las palabras extraordinariamente largas lo necesitan.
            """
        }
    }
}
