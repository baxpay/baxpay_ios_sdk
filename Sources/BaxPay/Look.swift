import SwiftUI
import UIKit

/// The colours and shapes of BaxPay's payment page.
enum Look {
    static let purple = UIColor(hex: "#7D13D8")!
    static let page = both("#F3F4F6", "#131316")
    static let field = both("#FFFFFF", "#1D1D20")
    static let text = both("#131316", "#FAFAFA")
    static let quiet = both("#6B7280", "#A1A1AA")
    static let line = both("#E1E4E8", "#2F2F33")
    static let bad = both("#DC2626", "#F87171")
    static let warm = both("#B45309", "#FBBF24")
    static let corner: CGFloat = 16
    static let button: CGFloat = 54

    private static func both(_ light: String, _ dark: String) -> UIColor {
        UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light)! }
    }

    #if SWIFT_PACKAGE
    static let texts = Bundle.module
    #else // CocoaPods, for React Native.
    static let texts = Bundle(url: Bundle(for: ObjectiveCBridge.self).url(forResource: "BaxPayForm", withExtension: "bundle")!)!
    #endif
    static func say(_ name: String) -> String { NSLocalizedString(name, bundle: texts, comment: "") }
}

extension UIColor {
    convenience init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }

    /// White or black, whichever is read best on this colour.
    var readable: UIColor {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return 0.299 * red + 0.587 * green + 0.114 * blue > 0.65 ? .black : .white
    }
}
