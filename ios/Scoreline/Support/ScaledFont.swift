import SwiftUI
import UIKit

extension Font {
    /// A fixed size that still follows the iPhone's text size setting (at most a third larger,
    /// so score rows keep their shape).
    static func scaled(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let scaled = UIFontMetrics.default.scaledValue(for: size)
        return .system(size: min(max(scaled, size * 0.9), size * 1.33), weight: weight, design: design)
    }
}
