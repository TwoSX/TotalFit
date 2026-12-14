import CoreFoundation
public import Foundation
import Synchronization

/// Where words may break with a generated hyphen.
///
/// Soft hyphens (U+00AD) in the text and hyphens already between letters are always break
/// points; this decides the rest.
public struct Hyphenation: Sendable {
    enum Storage: Sendable {
        case none
        case system(SystemHyphenator, minimumWordLength: Int, minimumPrefixLength: Int, minimumSuffixLength: Int)
        case custom(@Sendable (String) -> [Int])
    }

    let storage: Storage

    /// Breaks words only at soft hyphens and existing hyphens.
    public static let none = Hyphenation(storage: .none)

    /// The system's hyphenation dictionary for a locale, through `CFStringGetHyphenationLocationBeforeIndex`.
    ///
    /// The defaults follow TeX's English settings: words of five letters or more, at least two
    /// letters before a break and three after it.
    public static func system(
        locale: Locale,
        minimumWordLength: Int = 5,
        minimumPrefixLength: Int = 2,
        minimumSuffixLength: Int = 3
    ) -> Hyphenation {
        Hyphenation(storage: .system(
            SystemHyphenator.shared(for: locale.identifier),
            minimumWordLength: minimumWordLength,
            minimumPrefixLength: minimumPrefixLength,
            minimumSuffixLength: minimumSuffixLength
        ))
    }

    /// Your own hyphenator. It receives one run of letters and returns the character offsets
    /// where the run may break; offsets outside `1..<word.count` are ignored.
    public static func custom(_ points: @escaping @Sendable (String) -> [Int]) -> Hyphenation {
        Hyphenation(storage: .custom(points))
    }

    /// Whether the system has a hyphenation dictionary for `locale`.
    public static func isSystemHyphenationAvailable(for locale: Locale) -> Bool {
        CFStringIsHyphenationAvailableForLocale(SystemHyphenator.shared(for: locale.identifier).cfLocale)
    }

    var isEnabled: Bool {
        if case .none = storage { false } else { true }
    }

    /// The character offsets where `word` may break, in ascending order.
    public func points(in word: String) -> [Int] {
        let count = word.count
        let points: [Int] = switch storage {
        case .none:
            []
        case let .custom(hyphenate):
            hyphenate(word)
        case let .system(locale, minimumWordLength, minimumPrefixLength, minimumSuffixLength):
            count < minimumWordLength ? [] : locale.points(in: word).filter {
                $0 >= minimumPrefixLength && count - $0 >= minimumSuffixLength
            }
        }
        return Array(Set(points.filter { $0 > 0 && $0 < count })).sorted()
    }
}

/// The system dictionary for one locale. It remembers each word's break points, since asking
/// Core Foundation costs several microseconds per point and the same words come back in every
/// paragraph; one hyphenator per locale is shared by the whole process.
// CFLocale is immutable; the cache is behind the mutex.
final class SystemHyphenator: @unchecked Sendable {
    private static let hyphenators = Mutex<[String: SystemHyphenator]>([:])
    /// Words remembered per locale; past it the cache starts over.
    private static let limit = 16384

    let cfLocale: CFLocale
    private let cache = Mutex<[String: [Int]]>([:])

    private init(identifier: String) {
        cfLocale = CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier(rawValue: identifier as CFString))
    }

    static func shared(for identifier: String) -> SystemHyphenator {
        hyphenators.withLock { hyphenators in
            if let hyphenator = hyphenators[identifier] { return hyphenator }
            let hyphenator = SystemHyphenator(identifier: identifier)
            hyphenators[identifier] = hyphenator
            return hyphenator
        }
    }

    /// Every break point the dictionary has for `word`, as Character offsets.
    func points(in word: String) -> [Int] {
        if let points = cache.withLock({ $0[word] }) { return points }
        let points = lookUp(word)
        cache.withLock { cache in
            if cache.count >= Self.limit { cache.removeAll(keepingCapacity: true) }
            cache[word] = points
        }
        return points
    }

    private func lookUp(_ word: String) -> [Int] {
        let string = word as CFString
        let length = CFStringGetLength(string)
        var utf16Points: [Int] = []
        var location = length
        while location > 0 {
            let index = CFStringGetHyphenationLocationBeforeIndex(
                string, location, CFRange(location: 0, length: length), 0, cfLocale, nil
            )
            guard index != kCFNotFound, index > 0, index < location else { break }
            utf16Points.append(index)
            location = index
        }
        // The dictionary answers in UTF-16 offsets; the breaker counts Characters.
        var characterOffsets: [Int: Int] = [:]
        var utf16Offset = 0
        for (offset, character) in word.enumerated() {
            characterOffsets[utf16Offset] = offset
            utf16Offset += character.utf16.count
        }
        return utf16Points.compactMap { characterOffsets[$0] }
    }
}
