import SwiftUI
import UIKit

/// UIKit's own justification, which fills one line at a time, for comparison.
struct SystemJustifiedText: UIViewRepresentable {
    let text: String
    let font: UIFont
    let hyphenates: Bool

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let style = NSMutableParagraphStyle()
        style.alignment = .justified
        style.hyphenationFactor = hyphenates ? 1 : 0
        label.attributedText = NSAttributedString(
            string: text,
            attributes: [.font: font, .paragraphStyle: style, .foregroundColor: UIColor.label]
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        label.preferredMaxLayoutWidth = width
        let size = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(size.height))
    }
}
