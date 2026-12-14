import CoreGraphics
import Foundation
import Testing
import TotalFit
@testable import TotalFitUI

struct JustifiedTextStoreTests {
    @Test func reusesLayoutsAndRebuildsWhenTheTextChanges() throws {
        let store = JustifiedTextStore()
        let font = JustifiedTextFont.system(size: 15)
        let source = JustifiedTextStore.Source(text: "One two three four five six seven", font: font)
        let first = try #require(store.layout(of: source, width: 80, policy: .standard))
        #expect(store.layout(of: source, width: 80, policy: .standard) == first)

        var changed = source
        changed.text = "Eight nine"
        let second = try #require(store.layout(of: changed, width: 80, policy: .standard))
        #expect(second.lines.map(\.text) == ["Eight nine"])
    }

    @Test func unconstrainedWidthIsTheNaturalWidth() throws {
        let font = JustifiedTextFont.system(size: 15)
        let engine = JustifiedTextEngine(
            store: JustifiedTextStore(),
            source: .init(text: "Hello world", font: font),
            policy: .standard,
            renderer: JustifiedTextRenderer(font: font)
        )
        let natural = try font.prepare("Hello world").naturalWidth
        let unconstrained = engine.width(for: nil)
        #expect(unconstrained == CGFloat(ceil(natural)))
        #expect(engine.width(for: 0) == 1)
        #expect(engine.width(for: 240) == 240)
    }
}
