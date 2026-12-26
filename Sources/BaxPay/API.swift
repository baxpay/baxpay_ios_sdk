import Foundation

/// Why a checkout can't be paid here. `message` is for you, in English: write your own words for the customer.
public struct BaxPayError: Error, Equatable, Sendable {
    public let code: String
    public let message: String
}

/// The public calls of one checkout: the ones BaxPay's payment page makes.
struct API {
    let base: URL
    var session: URLSession = .shared

    /// `https://pay.baxpay.com/fr/pay/link/plk_…`, or the short `https://pay.baxpay.com/plk_…`.
    init(checkout: URL, override: URL?) throws {
        let token = checkout.lastPathComponent
        guard token.range(of: "^plk_[a-f0-9]{48}$", options: .regularExpression) != nil,
              let origin = override
              ?? (checkout.scheme == "https" && checkout.host == "pay.baxpay.com" ? URL(string: "https://api.baxpay.com") : nil)
        else {
            throw BaxPayError(code: "INVALID_CHECKOUT_URL", message: "Give the url of a checkout, as POST /v1/checkouts answered it.")
        }
        base = origin.appendingPathComponent("v1/pay/link/\(token)")
    }

    struct Checkout: Decodable {
        struct Methods: Decodable { let cardRail: String? }
        struct Branding: Decodable { let primaryColor: String?; let logoUrl: String? }
        let sellerName: String
        let amount: Amount
        let currency: String
        let status: String
        let methods: Methods
        let branding: Branding?
    }

    struct Intent: Decodable {
        let paymentIntentId: String
        let clientSecret: String
        let publishableKey: String
        let stripeAccount: String?
        let status: String?
        let alreadySucceeded: Bool?
    }

    struct Receipt: Decodable {
        let status: String
        let challengeId: String?
    }

    /// The API writes amounts as numbers or as text.
    struct Amount: Decodable {
        let value: Decimal
        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let text = try? box.decode(String.self), let read = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) {
                value = read
            } else {
                value = try box.decode(Decimal.self)
            }
        }
    }

    func checkout() async throws -> Checkout { try await call("GET", "") }
    func intent() async throws -> Intent { try await call("POST", "stripe-intent") }
    func confirm(_ paymentIntentId: String) async throws -> Receipt {
        try await call("POST", "confirm-stripe", ["paymentIntentId": paymentIntentId])
    }

    func payTestCard(number: String, month: Int, year: Int, cvc: String) async throws -> Receipt {
        try await call("POST", "card", ["number": number, "expMonth": month, "expYear": year, "cvc": cvc, "holder": "Test"])
    }

    func finishTestBankCheck(_ challengeId: String, approved: Bool) async throws -> Receipt {
        try await call("POST", "card/3ds", ["challengeId": challengeId, "outcome": approved ? "complete" : "fail"])
    }

    private struct Envelope<T: Decodable>: Decodable { let data: T }
    private struct Refusal: Decodable { let code: String?; let message: String? }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> T {
        var request = URLRequest(url: path.isEmpty ? base : base.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Its words are for the developer. In other languages the API keeps only general ones for a test card's refusal.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue("BaxPay-iOS/\(version)", forHTTPHeaderField: "User-Agent")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let answer: (data: Data, response: URLResponse)
        do {
            answer = try await session.data(for: request)
        } catch {
            throw BaxPayError(code: "NETWORK", message: "BaxPay could not be reached: \(error.localizedDescription)")
        }
        let status = (answer.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let refusal = try? JSONDecoder().decode(Refusal.self, from: answer.data)
            throw BaxPayError(code: refusal?.code ?? "HTTP_\(status)", message: refusal?.message ?? "BaxPay answered \(status).")
        }
        do {
            return try JSONDecoder().decode(Envelope<T>.self, from: answer.data).data
        } catch {
            throw BaxPayError(code: "HTTP_\(status)", message: "BaxPay's answer could not be read.")
        }
    }
}
