import SwiftUI
import TotalFit
import TotalFitUI

enum RenderMode: String, CaseIterable, Identifiable {
    case ragged
    case system
    case totalFit

    var id: Self {
        self
    }

    var title: LocalizedStringResource {
        switch self {
        case .ragged: "Ragged"
        case .system: "System"
        case .totalFit: "TotalFit"
        }
    }
}

struct ContentView: View {
    @State private var sample = Sample.english
    @State private var mode = RenderMode.totalFit
    @State private var columnWidth: CGFloat = 300
    @State private var availableWidth: CGFloat = 360
    @State private var hyphenates = true
    @State private var hangsPunctuation = true
    @State private var showsGuides = true

    /// The system font, in its Chinese variant for samples with ideographs so punctuation is fullwidth.
    private var font: JustifiedTextFont {
        .system(size: 17, language: sample.usesChineseFont ? "zh-Hans" : nil)
    }

    private var width: CGFloat {
        min(columnWidth, availableWidth)
    }

    private var policy: BreakPolicy {
        BreakPolicy(
            hangPunctuation: hangsPunctuation ? 1 : 0,
            hangQuotes: hangsPunctuation ? 0.3 : 0,
            hangIdeographicPunctuation: hangsPunctuation ? 1 : 0
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    controls
                    preview
                    if mode == .totalFit {
                        StrategyComparison(
                            font: font,
                            text: sample.text,
                            hyphenation: hyphenates ? .system(locale: sample.locale) : .none,
                            width: Double(width),
                            policy: policy
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
                .padding()
            }
            .navigationTitle("TotalFit")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Sample", selection: $sample) {
                ForEach(Sample.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            Picker("Renderer", selection: $mode) {
                ForEach(RenderMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                Text("Column width: \(Int(width)) pt")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Slider(value: $columnWidth, in: 120...max(121, availableWidth))
            }

            Toggle("Hyphenation", isOn: $hyphenates)
            Toggle("Hanging punctuation", isOn: $hangsPunctuation)
                .disabled(mode != .totalFit)
            Toggle("Margin guides", isOn: $showsGuides)
        }
    }

    private var preview: some View {
        paragraph
            .frame(width: width, alignment: .topLeading)
            .overlay {
                if showsGuides {
                    HStack(spacing: 0) {
                        guide
                        Spacer(minLength: 0)
                        guide
                    }
                    .padding(.horizontal, -0.5)
                }
            }
            .animation(nil, value: width)
    }

    private var guide: some View {
        Rectangle()
            .fill(.red.opacity(0.45))
            .frame(width: 1)
    }

    @ViewBuilder private var paragraph: some View {
        switch mode {
        case .ragged:
            Text(sample.text)
                .font(Font(font.ctFont))
        case .system:
            SystemJustifiedText(text: sample.text, font: font.ctFont, hyphenates: hyphenates)
        case .totalFit:
            JustifiedText(
                sample.text,
                font: font,
                hyphenationLocale: hyphenates ? sample.locale : nil,
                policy: policy
            )
        }
    }
}

/// Compares TotalFit's total-fit layout with a first-fit layout of the same paragraph.
private struct StrategyComparison: View {
    let font: JustifiedTextFont
    let text: String
    let hyphenation: Hyphenation
    let width: Double
    let policy: BreakPolicy

    var body: some View {
        if let paragraph = try? font.prepare(text, hyphenation: hyphenation),
           let total = try? paragraph.layout(width: width, policy: policy),
           let first = try? paragraph.layout(width: width, policy: policy, strategy: .firstFit) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Strategy")
                    Text("Lines")
                    Text("Widest space")
                    Text("Demerits")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                row(Text("Total fit"), total)
                row(Text("First fit"), first)
            }
            .font(.caption.monospacedDigit())
        }
    }

    private func row(_ title: Text, _ layout: ParagraphLayout) -> some View {
        GridRow {
            title
            Text(layout.lines.count, format: .number)
            Text(widestSpace(in: layout), format: .number.precision(.fractionLength(1)))
            Text(layout.demerits, format: .number.precision(.fractionLength(0)))
        }
    }

    /// The widest word space on any justified line, in points.
    private func widestSpace(in layout: ParagraphLayout) -> Double {
        let space = font.width(of: " ")
        return layout.lines.filter { !$0.isLast }.map { space + $0.wordSpacing }.max() ?? space
    }
}
