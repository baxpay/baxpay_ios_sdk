import PassKit
import StripeApplePay
import StripePayments
import StripePaymentsUI
import UIKit

/// The payment partner's part: the card goes from its fields to it. Neither your app nor BaxPay sees the number.
@MainActor
final class Partner: NSObject, STPAuthenticationContext, ApplePayContextDelegate {
    private let options: BaxPay.Options
    private var before: (key: String?, account: String?)?
    private var secret = ""
    private var answered: CheckedContinuation<Outcome, Never>?
    weak var screen: UIViewController?

    init(options: BaxPay.Options) { self.options = options }

    /// Its card fields only know the shared client: borrowed while the form is open, in case your app uses it too.
    func borrow(_ intent: API.Intent) {
        before = (STPAPIClient.shared.publishableKey, STPAPIClient.shared.stripeAccount)
        STPAPIClient.shared.publishableKey = intent.publishableKey
        STPAPIClient.shared.stripeAccount = intent.stripeAccount
    }

    func giveBack() {
        guard let before else { return }
        // It refuses an empty key: with none before, this one stays, and no one else uses it.
        if let key = before.key { STPAPIClient.shared.publishableKey = key }
        STPAPIClient.shared.stripeAccount = before.account
        self.before = nil
    }

    func pay(_ intent: API.Intent, with card: STPPaymentMethodParams, color: UIColor) async -> Outcome {
        let handler = STPPaymentHandler.shared()
        let (client, look) = (handler.apiClient, handler.threeDSCustomizationSettings)
        defer { (handler.apiClient, handler.threeDSCustomizationSettings) = (client, look) }
        handler.apiClient = .shared
        handler.threeDSCustomizationSettings = Self.bankScreens(color)
        let payment = STPPaymentIntentConfirmParams(clientSecret: intent.clientSecret)
        payment.paymentMethodParams = card
        payment.returnURL = options.returnURL
        let (status, seen, error) = await handler.confirmPaymentIntent(params: payment, authenticationContext: self)
        switch status {
        case .succeeded: return .done
        case .canceled: return .canceled
        default: return Self.outcome(of: error, seen)
        }
    }

    nonisolated func authenticationPresentingViewController() -> UIViewController {
        MainActor.assumeIsolated { screen ?? UIViewController() }
    }

    /// The bank's own native screen, in the form's colours.
    private static func bankScreens(_ color: UIColor) -> STPThreeDSCustomizationSettings {
        let settings = STPThreeDSCustomizationSettings()
        let look = settings.uiCustomization
        look.backgroundColor = Look.field
        look.navigationBarCustomization.barTintColor = Look.field
        look.navigationBarCustomization.textColor = Look.text
        look.labelCustomization.headingTextColor = Look.text
        look.labelCustomization.textColor = Look.text
        look.textFieldCustomization.cornerRadius = Look.corner
        look.textFieldCustomization.borderColor = Look.line
        look.footerCustomization.backgroundColor = Look.field
        for type in [STPThreeDSCustomizationButtonType.submit, .continue, .next] {
            look.setButtonCustomization(.init(backgroundColor: color, cornerRadius: Look.button / 2), for: type)
            look.buttonCustomization(for: type).textColor = color.readable
        }
        look.buttonCustomization(for: .cancel).textColor = Look.quiet
        return settings
    }

    private static func outcome(of error: Error?, _ seen: STPPaymentIntent?) -> Outcome {
        let error = error as NSError?
        if error?.domain == STPPaymentHandler.errorDomain, error?.code == STPPaymentHandlerErrorCode.notAuthenticatedErrorCode.rawValue {
            return .refused(["authentication_failed"])
        }
        let codes = [
            seen?.lastPaymentError?.declineCode, seen?.lastPaymentError?.code,
            error?.userInfo[STPError.stripeDeclineCodeKey] as? String, error?.userInfo[STPError.stripeErrorCodeKey] as? String,
        ].compactMap { $0 }.filter { !$0.isEmpty }
        // « Unexpected state »: an earlier try may have paid it.
        return codes.isEmpty || codes.contains("payment_intent_unexpected_state") ? .unknown : .refused(codes)
    }

    // MARK: Apple Pay

    var hasApplePay: Bool { options.applePay != nil && StripeAPI.deviceSupportsApplePay() }

    func applePay(_ intent: API.Intent, _ checkout: API.Checkout) async -> Outcome {
        guard let asked = options.applePay else { return .canceled }
        let request = StripeAPI.paymentRequest(withMerchantIdentifier: asked.merchantID, country: asked.country, currency: checkout.currency)
        request.paymentSummaryItems = [PKPaymentSummaryItem(label: checkout.sellerName, amount: checkout.amount.value as NSDecimalNumber)]
        guard let sheet = STPApplePayContext(paymentRequest: request, delegate: self) else { return .refused([]) }
        secret = intent.clientSecret
        return await withCheckedContinuation { waiting in
            answered = waiting
            sheet.presentApplePay(from: screen?.view.window)
        }
    }

    func applePayContext(_ context: STPApplePayContext, didCreatePaymentMethod paymentMethod: StripeAPI.PaymentMethod, paymentInformation: PKPayment) async throws -> String {
        secret
    }

    func applePayContext(_ context: STPApplePayContext, didCompleteWith status: STPApplePayContext.PaymentStatus, error: Error?) {
        let outcome: Outcome
        switch status {
        case .success: outcome = .done
        case .userCancellation: outcome = .canceled
        default: outcome = Self.outcome(of: error, nil)
        }
        answered?.resume(returning: outcome)
        answered = nil
    }
}
