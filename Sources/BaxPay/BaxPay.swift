import StripePayments
import SwiftUI
import UIKit

public enum BaxPay {
    public struct Options: Sendable {
        /// Your app's own address (`myshop://pay`), so that the customer comes back from their bank's app.
        /// Its scheme must be in your Info.plist, and the address given to ``BaxPay/handle(_:)``.
        public var returnURL: String?
        /// Shows Apple Pay above the card form.
        public var applePay: ApplePay?
        /// The colour of the « Pay » button. Default: the one of your payment page.
        public var color: UIColor?
        /// Only for BaxPay's own tests.
        public var apiURL: URL?

        public init(returnURL: String? = nil, applePay: ApplePay? = nil, color: UIColor? = nil, apiURL: URL? = nil) {
            self.returnURL = returnURL
            self.applePay = applePay
            self.color = color
            self.apiURL = apiURL
        }
    }

    public struct ApplePay: Sendable {
        let merchantID: String
        let country: String
        /// - Parameters:
        ///   - merchantID: Your Apple merchant ID, `merchant.com.example`. Its certificate comes from a request file BaxPay gives you.
        ///   - country: The country of your business, `FR`.
        public init(merchantID: String, country: String) {
            self.merchantID = merchantID
            self.country = country
        }
    }

    @MainActor private static var open = false

    /// Shows the card form above your screen, and says how it ended.
    /// - Parameter checkoutURL: The `url` of the checkout your server created.
    @MainActor
    public static func pay(_ checkoutURL: URL, from screen: UIViewController, options: Options = Options()) async -> BaxPayResult {
        guard !open else { return .failed(BaxPayError(code: "ALREADY_OPEN", message: "A payment form is already open.")) }
        open = true
        defer { open = false }
        let api: API
        do { api = try API(checkout: checkoutURL, override: options.apiURL) } catch { return .failed(error as! BaxPayError) }
        let partner = Partner(options: options)
        let result = await withCheckedContinuation { (ended: CheckedContinuation<BaxPayResult, Never>) in
            let form = UIHostingController(rootView: AnyView(EmptyView()))
            let model = FormModel(payment: Payment(api: api)) { result in
                Task { @MainActor in
                    // UIKit ignores a dismissal asked for while the screen is still arriving.
                    while form.isBeingPresented { try? await Task.sleep(nanoseconds: 50_000_000) }
                    form.presentingViewController?.dismiss(animated: true) { ended.resume(returning: result) }
                }
            }
            form.rootView = AnyView(FormView(model: model, partner: partner, asked: options.color))
            form.view.backgroundColor = Look.page
            // Closed by its own button only: how it ended is always known.
            form.isModalInPresentation = true
            partner.screen = form
            screen.present(form, animated: true)
        }
        partner.giveBack()
        return result
    }

    /// Give it the addresses your app is opened with: true when it was the customer coming back from their bank.
    @MainActor @discardableResult
    public static func handle(_ url: URL) -> Bool {
        StripeAPI.handleURLCallback(with: url)
    }
}

extension View {
    /// Shows the card form when `checkoutURL` is set, then empties it and says how it ended.
    public func baxpayCheckout(_ checkoutURL: Binding<URL?>, options: BaxPay.Options = .init(), onEnd: @escaping @MainActor (BaxPayResult) -> Void) -> some View {
        background(CheckoutPresenter(checkoutURL: checkoutURL, options: options, onEnd: onEnd))
    }
}

/// SwiftUI has no view controller to present from: this empty one is in the screen that asks.
private struct CheckoutPresenter: UIViewControllerRepresentable {
    @Binding var checkoutURL: URL?
    let options: BaxPay.Options
    let onEnd: @MainActor (BaxPayResult) -> Void

    final class Coordinator { var opened: URL? }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ screen: UIViewController, context: Context) {
        let coordinator = context.coordinator
        guard let url = checkoutURL, coordinator.opened == nil else { return }
        coordinator.opened = url
        Task { @MainActor in
            let result = await BaxPay.pay(url, from: screen, options: options)
            coordinator.opened = nil
            checkoutURL = nil
            onEnd(result)
        }
    }
}
