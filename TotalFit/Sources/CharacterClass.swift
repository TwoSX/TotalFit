/// The character classes the breaker needs: which characters set as ideographs, which scripts
/// take no letter spacing, and which punctuation CLREQ and JLREQ keep off a line's start or end.
enum CharacterClass {
    static func isIdeographic(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x2E80...0x2FDF, // CJK radicals, Kangxi radicals
             0x2FF0...0x303F, // description characters, CJK symbols and punctuation
             0x3040...0x31FF, // kana, bopomofo, strokes
             0x3200...0x33FF, // enclosed and compatibility CJK
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, // unified and compatibility ideographs
             0xFE10...0xFE1F, 0xFE30...0xFE4F, // vertical and compatibility forms
             0xFF00...0xFFEF, // halfwidth and fullwidth forms
             0x20000...0x3FFFF: // ideograph extensions
            return true
        default:
            return false
        }
    }

    /// Joining scripts whose letters connect, so letter spacing would break them apart.
    static func isCursive(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0600...0x08FF, // Arabic, Syriac, Thaana, NKo, Mandaic and Arabic extensions
                 0x1800...0x18AF, // Mongolian
                 0xA840...0xA87F, // Phags-pa
                 0xFB50...0xFDFF, 0xFE70...0xFEFF, // Arabic presentation forms
                 0x10D00...0x10D3F: // Hanifi Rohingya
                true
            default:
                false
            }
        }
    }

    /// The character's scalar when it is a single one, as every character in these classes is.
    /// Classifying scalars skips the normalization that hashing and comparing `Character`s does.
    @inline(__always)
    static func scalar(of character: Character) -> Unicode.Scalar? {
        let scalars = character.unicodeScalars
        guard let first = scalars.first, scalars.index(after: scalars.startIndex) == scalars.endIndex else {
            return nil
        }
        return first
    }

    /// Characters that may not start a line (行首禁则).
    static let lineStartProhibited: Set<Unicode.Scalar> = Set((
        "!%),.:;?]}¢°’”‰′″℃∶、。〃〆〕〗〙〛〞〟」』】〉》ゝゞヽヾー々〻"
            + "ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ"
            + "・゠〜～！＂％＇），．：；？］｝｡｣､･ｰ…‥"
    ).unicodeScalars)

    /// Characters that may not end a line (行尾禁则).
    static let lineEndProhibited: Set<Unicode.Scalar> = Set("([{£¥‘“〈《「『【〔〖〘〚〝（［｛｢￡￥".unicodeScalars)

    /// Characters that come in pairs a line may not split, such as —— and ……
    static let inseparable: Set<Unicode.Scalar> = Set("—―…‥".unicodeScalars)

    static let trailingPunctuation: Set<Unicode.Scalar> = Set(".,;:!?…’”'\"»›«‹،؛؟".unicodeScalars)
    static let openingQuotes: Set<Unicode.Scalar> = Set("“‘\"'«‹»›„‚".unicodeScalars)
    static let hangingIdeographicPunctuation: Set<Unicode.Scalar> = Set("，。、．".unicodeScalars)
    static let explicitHyphens: Set<Unicode.Scalar> = ["-", "\u{2010}"]
    static let noBreakSpaces: Set<Unicode.Scalar> = ["\u{00A0}", "\u{2007}", "\u{202F}"]
    static let softHyphen: Unicode.Scalar = "\u{00AD}"

    static func isTrailingPunctuation(_ character: Character) -> Bool {
        scalar(of: character).map(trailingPunctuation.contains) ?? false
    }

    static func isOpeningQuote(_ character: Character) -> Bool {
        scalar(of: character).map(openingQuotes.contains) ?? false
    }

    static func isHangingIdeographicPunctuation(_ character: Character) -> Bool {
        scalar(of: character).map(hangingIdeographicPunctuation.contains) ?? false
    }

    static func isExplicitHyphen(_ character: Character) -> Bool {
        scalar(of: character).map(explicitHyphens.contains) ?? false
    }

    static func isSoftHyphen(_ character: Character) -> Bool {
        scalar(of: character) == softHyphen
    }

    static func isBreakingWhitespace(_ character: Character) -> Bool {
        // "\r\n" is one Character of two scalars, and a line break like the others.
        guard let scalar = scalar(of: character) else { return character == "\r\n" }
        if scalar.isASCII { return scalar == " " || (0x09...0x0D).contains(scalar.value) }
        return scalar.properties.isWhitespace && !noBreakSpaces.contains(scalar)
    }

    /// Whether a line may break between two adjacent pieces that no space separates.
    static func allowsBreak(after previous: Character, before next: Character) -> Bool {
        if let next = scalar(of: next), lineStartProhibited.contains(next) { return false }
        guard let previous = scalar(of: previous) else { return true }
        if lineEndProhibited.contains(previous) { return false }
        return !(inseparable.contains(previous) && scalar(of: next) == previous)
    }
}
