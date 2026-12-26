import UIKit

/// For the Flutter and React Native packages, which speak in dictionaries.
extension BaxPay {
    @MainActor
    static func pay(_ asked: [String: Any], from root: UIViewController?) async -> [String: String] {
        guard var screen = root else { return said(.failed(BaxPayError(code: "NO_SCREEN", message: "There is no screen to show the payment form on."))) }
        guard let url = (asked["url"] as? String).flatMap(URL.init(string:)) else {
            return said(.failed(BaxPayError(code: "INVALID_CHECKOUT_URL", message: "Give the url of a checkout, as POST /v1/checkouts answered it.")))
        }
        while let above = screen.presentedViewController, !above.isBeingDismissed { screen = above }
        var options = Options(returnURL: asked["returnUrl"] as? String, apiURL: (asked["apiUrl"] as? String).flatMap(URL.init(string:)))
        if let merchantID = asked["applePayMerchantId"] as? String, let country = asked["applePayCountry"] as? String {
            options.applePay = ApplePay(merchantID: merchantID, country: country)
        }
        if let color = (asked["color"] as? NSNumber)?.uint32Value {
            options.color = UIColor(
                red: CGFloat(color >> 16 & 0xFF) / 255, green: CGFloat(color >> 8 & 0xFF) / 255, blue: CGFloat(color & 0xFF) / 255, alpha: 1)
        }
        return said(await pay(url, from: screen, options: options))
    }

    private static func said(_ result: BaxPayResult) -> [String: String] {
        switch result {
        case .paid: ["type": "paid"]
        case .processing: ["type": "processing"]
        case .canceled: ["type": "canceled"]
        case .failed(let error): ["type": "failed", "code": error.code, "message": error.message]
        }
    }
}

/// React Native calls from Objective-C.
@objc(BaxPayBridge)
final class ObjectiveCBridge: NSObject {
    @MainActor @objc(pay:from:answer:)
    static func pay(_ asked: [String: Any], from screen: UIViewController?, answer: @escaping ([String: String]) -> Void) {
        Task { @MainActor in answer(await BaxPay.pay(asked, from: screen)) }
    }

    @MainActor @objc(handle:)
    static func handle(_ url: URL) {
        BaxPay.handle(url)
    }
}
