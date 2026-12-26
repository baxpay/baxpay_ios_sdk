import Foundation

/// How it ended. Show it to the customer, but ship on what BaxPay tells your server (`checkout.paid`).
public enum BaxPayResult: Equatable, Sendable {
    case paid
    /// Paid or on its way, and not confirmed yet. Say that the payment is being confirmed, never « try again ».
    case processing
    /// Closed by the customer. The same checkout can be opened again.
    case canceled
    case failed(BaxPayError)
}

/// The steps of a payment with BaxPay, without any screen.
struct Payment {
    enum Step {
        /// To be paid: with the payment partner's intent, or a test key's checkout, which has none.
        case open(API.Checkout, API.Intent?)
        case end(BaxPayResult)
    }

    let api: API

    func begin() async throws -> Step {
        let checkout = try await api.checkout()
        if checkout.status == "PAID" { return .end(.paid) }
        guard checkout.status == "PAYABLE" else {
            throw BaxPayError(code: "CHECKOUT_CLOSED", message: "This checkout can no longer be paid. Create a new one.")
        }
        switch checkout.methods.cardRail {
        case "sandbox": return .open(checkout, nil)
        case "stripe":
            let intent = try await api.intent()
            if intent.alreadySucceeded == true { return .end(await confirm(intent)) }
            return intent.status == "processing" ? .end(.processing) : .open(checkout, intent)
        default:
            throw BaxPayError(code: "CARD_PAYMENT_UNAVAILABLE", message: "This business can't take card payments yet.")
        }
    }

    /// The money may have left: whatever the answer, it is never said to have failed.
    func confirm(_ intent: API.Intent) async -> BaxPayResult {
        let receipt = try? await api.confirm(intent.paymentIntentId)
        return receipt?.status == "PAID" ? .paid : .processing
    }
}

/// How the payment partner answered one try.
enum Outcome {
    case done
    case canceled
    /// Refused, with what the partner says of it, most precise first.
    case refused([String])
    /// No clear answer: the money may have left.
    case unknown
}

/// What the form shows, and what each button does.
@MainActor
final class FormModel: ObservableObject {
    @Published private(set) var checkout: API.Checkout?
    @Published private(set) var busy = true
    /// The name of the text that says what went wrong.
    @Published private(set) var problem: String?
    /// The bank's check of a test key's payment.
    @Published private(set) var bankCheck: String?

    private let payment: Payment
    private var intent: API.Intent?
    private var unsure = false
    private var ended: ((BaxPayResult) -> Void)?

    init(payment: Payment, ended: @escaping (BaxPayResult) -> Void) {
        self.payment = payment
        self.ended = ended
    }

    var isTest: Bool { checkout != nil && intent == nil }
    var canClose: Bool { checkout == nil || !busy }

    /// - Parameter ready: what the payment partner's fields need, before they are drawn.
    func load(ready: (API.Intent) -> Void) async {
        do {
            switch try await payment.begin() {
            case .end(let result): end(result)
            case .open(let checkout, let intent):
                if let intent { ready(intent) }
                self.intent = intent
                self.checkout = checkout
                busy = false
            }
        } catch {
            end(.failed(error as? BaxPayError ?? BaxPayError(code: "PAYMENT_FAILED", message: error.localizedDescription)))
        }
    }

    func close() {
        // A try whose end is not known may have been paid.
        if canClose { end(unsure ? .processing : .canceled) }
    }

    func pay(_ charge: (API.Intent) async -> Outcome) async {
        guard !busy else { return }
        busy = true
        problem = nil
        if unsure { await askAgain() }
        guard ended != nil, !unsure, let intent else { return stay("payment_failed") }
        switch await charge(intent) {
        case .done: end(await payment.confirm(intent))
        case .canceled: stay(nil)
        case .refused(let codes): stay(Self.text(for: codes))
        case .unknown:
            unsure = true
            await askAgain()
            stay("payment_failed")
        }
    }

    /// Was the last try paid? What BaxPay answers tells it: an open checkout was not.
    private func askAgain() async {
        switch try? await payment.begin() {
        case .end(let result): end(result)
        case .open(_, let intent):
            self.intent = intent
            unsure = false
        case nil: break
        }
    }

    func payTestCard(number: String, month: Int, year: Int, cvc: String) async {
        await test { try await $0.payTestCard(number: number, month: month, year: year, cvc: cvc) }
    }

    func answerTestBank(approved: Bool) async {
        guard let check = bankCheck else { return }
        bankCheck = nil
        await test { try await $0.finishTestBankCheck(check, approved: approved) }
    }

    private func test(_ call: (API) async throws -> API.Receipt) async {
        guard !busy else { return }
        busy = true
        problem = nil
        do {
            guard let check = try await call(payment.api).challengeId else { return end(.paid) }
            bankCheck = check
            busy = false
        } catch {
            stay(Self.text(for: [(error as? BaxPayError)?.code ?? ""]))
        }
    }

    private func stay(_ problem: String?) {
        guard ended != nil else { return }
        self.problem = problem
        busy = false
    }

    private func end(_ result: BaxPayResult) {
        ended?(result)
        ended = nil
    }

    static func text(for codes: [String]) -> String {
        for code in codes {
            switch code {
            case "insufficient_funds", "expired_card", "test_card_required", "authentication_failed": return code
            case "incorrect_cvc", "invalid_cvc": return "incorrect_cvc"
            case "payment_intent_authentication_failure": return "authentication_failed"
            case "PAYMENT_LINK_NOT_PAYABLE": return "link_closed"
            case "HTTP_429": return "too_many_tries"
            case "card_declined", "lost_card", "stolen_card", "fraudulent": return "card_declined"
            default: continue
            }
        }
        return "payment_failed"
    }
}
