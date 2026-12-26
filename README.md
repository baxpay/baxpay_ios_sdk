# BaxPay for iOS

Take a payment in your iPhone app: one call opens BaxPay's native payment form above your screen, with SwiftUI or UIKit.

<p>
  <img src="https://docs.baxpay.com/media/sdks/iphone-form.webp" alt="The form on an iPhone: the seller, the amount, Apple Pay and the card fields" width="240">
  <img src="https://docs.baxpay.com/media/sdks/iphone-dark.webp" alt="The form on an iPhone in dark mode, with a test key" width="240">
  <img src="https://docs.baxpay.com/media/sdks/iphone-declined.webp" alt="The form after a declined card: it says why, and the customer can try another card" width="240">
</p>

- **Cards and Apple Pay**, in a native form: not a web page in your app.
- **The bank's check is included**, with the way back from the bank's own app.
- **Your app never sees the card**, and never holds a key.
- **It follows the phone**: light or dark, larger text, and ten languages.
- **No answer is forgotten**: the result is an enum, and Swift tells you when a case is missing.

[Guide](https://docs.baxpay.com/sdks/swift/) · [Test cards](https://docs.baxpay.com/sandbox/#test-cards) · [Contact](https://baxpay.com/contact)

## Contents

[What you need](#what-you-need) · [Install](#install) · [1. On your server](#1-on-your-server) · [2. In your app, with SwiftUI](#2-in-your-app-with-swiftui) · [Or with UIKit](#or-with-uikit) · [The result](#the-result) · [Options](#options) · [Come back from the bank's app](#come-back-from-the-banks-app) · [Apple Pay](#apple-pay) · [Its look](#its-look) · [Test it](#test-it) · [If something goes wrong](#if-something-goes-wrong)

## What you need

- iOS 15 or later on the phone, and Xcode 16.3 or later.
- A [BaxPay Business](https://baxpay.com) account with a plan.
- A server that holds your [API key](https://docs.baxpay.com/developer-portal/). The app never holds it: anyone could read it there.

Your app is made with [Flutter](https://pub.dev/packages/baxpay_flutter_sdk) or
[React Native](https://www.npmjs.com/package/@baxpay/baxpay_react_native_sdk)? Each has its own package.

## Install

In Xcode, open **File > Add Package Dependencies…**, paste this address, and add **BaxPay** to your app:

```text
https://github.com/baxpay/baxpay_ios_sdk
```

In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/baxpay/baxpay_ios_sdk", from: "1.0.0"),
],
targets: [
    .target(name: "Shop", dependencies: [
        .product(name: "BaxPay", package: "baxpay_ios_sdk"),
    ]),
]
```

## 1. On your server

Your server creates a checkout for the order, and gives its `url` to the app. With
[BaxPay for Node.js](https://www.npmjs.com/package/@baxpay/baxpay_server_sdk) and Express:

```js
import express from 'express';
import { BaxPay } from '@baxpay/baxpay_server_sdk';

const app = express();
const baxpay = new BaxPay(process.env.BAXPAY_API_KEY);

app.post('/checkout', async (req, res) => {
  const order = await currentOrder(req); // yours

  // Asked again for the same order, give the same checkout:
  // two open ones could both be paid
  const kept = order.checkoutId && (await baxpay.checkouts.get(order.checkoutId));
  if (kept && kept.status === 'OPEN') return res.json({ url: kept.url });

  const checkout = await baxpay.checkouts.create({
    amountMinor: order.totalMinor, // cents: 5970 is €59.70
    orderReference: order.number,
    // Asked for, but the native form does not open them
    successUrl: 'https://shop.example/thank-you',
    cancelUrl: 'https://shop.example/cart',
  });
  await keepCheckout(order, checkout.id); // yours: save it with the order
  res.json({ url: checkout.url });
});
```

Another language? It is one call of the [API](https://docs.baxpay.com/checkouts/), `POST /v1/checkouts`. There is a
[PHP library](https://packagist.org/packages/baxpay/baxpay_php_sdk) too.

In the app, this asks your server for it:

```swift
import Foundation

func createCheckout() async throws -> URL {
    struct Answer: Decodable { let url: URL }

    var request = URLRequest(url: URL(string: "https://shop.example/checkout")!)
    request.httpMethod = "POST"
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw URLError(.badServerResponse)
    }
    return try JSONDecoder().decode(Answer.self, from: data).url
}
```

## 2. In your app, with SwiftUI

The form opens when `checkout` gets an address. `baxpayCheckout` empties it at the end, and says how it ended.

```swift
import BaxPay
import SwiftUI

struct PayButton: View {
    /// Shows your thank-you screen.
    /// With `confirming`, it says that the payment is being confirmed.
    let onPaid: (_ confirming: Bool) -> Void

    @State private var checkout: URL?
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack {
            Button("Pay") {
                Task { await start() }
            }
            .disabled(busy)

            if let problem { Text(problem) }
        }
        .baxpayCheckout($checkout, options: .init(returnURL: "myshop://pay")) { result in
            busy = false
            switch result {
            case .paid:
                onPaid(false)
            case .processing:
                // Say that the payment is being confirmed, never "try again"
                onPaid(true)
            case .canceled:
                break // closed by the customer: the same checkout can be opened again
            case .failed(let error):
                print(error.code, error.message) // for you, in English
                problem = "This payment is not possible here."
            }
        }
    }

    private func start() async {
        busy = true
        problem = nil
        do {
            checkout = try await createCheckout()
        } catch {
            print(error) // your server did not answer
            problem = "Something went wrong. Please try again."
            busy = false
        }
    }
}
```

**Ship only when your server knows.** Anyone can change what an app says. Wait for the event
[`checkout.paid`](https://docs.baxpay.com/webhooks/), or read the checkout from your server.

## Or with UIKit

```swift
import BaxPay
import UIKit

final class CartViewController: UIViewController {
    @IBAction func pay(_ button: UIButton) {
        button.isEnabled = false
        Task {
            defer { button.isEnabled = true }
            do {
                let checkout = try await createCheckout()
                let result = await BaxPay.pay(
                    checkout,
                    from: self,
                    options: .init(returnURL: "myshop://pay")
                )
                show(result)
            } catch {
                print(error) // your server did not answer
            }
        }
    }

    private func show(_ result: BaxPayResult) {
        // Yours: the same four cases as above
    }
}
```

## The result

| `BaxPayResult` | What happened | What you do |
| --- | --- | --- |
| `.paid` | The payment succeeded | Show your thank-you screen |
| `.processing` | Paid, or on its way, and not confirmed yet | Show the same screen, and say that the payment is being confirmed. **Never "try again"**: the money may have left |
| `.canceled` | The customer closed the form | Nothing. The same checkout can be opened again |
| `.failed(error)` | It cannot be paid here | Read `error.code`, say it in your own words, and offer another way |

A declined card is not a result: the form says it, and the customer tries another card.

| `error.code` | Meaning |
| --- | --- |
| `INVALID_CHECKOUT_URL` | Give the `url` of a checkout, as BaxPay's API answered it |
| `CHECKOUT_CLOSED` | This checkout can no longer be paid: it was paid elsewhere, canceled, or it expired |
| `CARD_PAYMENT_UNAVAILABLE` | This business cannot take card payments yet |
| `ALREADY_OPEN` | A payment form is already open |
| `NETWORK` | BaxPay could not be reached |
| `PAYMENT_FAILED` | Something else went wrong: `error.message` says more |

The [API's own codes](https://docs.baxpay.com/errors/) come through too.

## Options

| `BaxPay.Options` | |
| --- | --- |
| `returnURL` | Your app's own address (`myshop://pay`), to come back from the bank's app |
| `applePay` | `.init(merchantID:country:)`: shows Apple Pay above the card fields |
| `color` | The colour of the "Pay" button. By default, the one of your payment page |

`country` is the country of your business, in two letters: `FR`.

```swift
let options = BaxPay.Options(
    returnURL: "myshop://pay",
    applePay: .init(merchantID: "merchant.com.example.shop", country: "FR"),
    color: .systemGreen
)
```

## Come back from the bank's app

Some banks check the payment in their own app. `returnURL` brings the customer back to yours.

1. In Xcode, open your target's **Info** tab and add your scheme (`myshop`) under **URL Types**.
2. Give BaxPay the addresses your app is opened with. `handle` answers `true` when it was the customer coming back.

With SwiftUI:

```swift
import BaxPay
import SwiftUI

@main
struct ShopApp: App {
    var body: some Scene {
        WindowGroup {
            CartView().onOpenURL { url in
                if BaxPay.handle(url) { return }
                // One of your own addresses
            }
        }
    }
}
```

With UIKit, in your scene delegate:

```swift
func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    for context in contexts where !BaxPay.handle(context.url) {
        // One of your own addresses
    }
}
```

## Apple Pay

1. In your Apple Developer account, make a **merchant ID**. It is yours.
2. It needs a certificate, made from a request file that only BaxPay can give: [write to us](https://baxpay.com/contact) before you start.
3. In Xcode, add the **Apple Pay** capability to your target, with this merchant ID.
4. Give it to the form, in `applePay`.

The button appears only on the phones that can use it. Apple Pay is for goods and services used outside the app. For digital
content, Apple asks for its own in-app purchase.

## Its look

The logo and the name at the top are yours, from your BaxPay account. The form follows the phone: light or dark, larger text,
and its language, among English, French, German, Spanish, Italian, Portuguese, Dutch, Polish, Romanian and Swedish. In any
other language, it is in English.

On a phone set to Canada, the United Kingdom or the United States, the form also asks for the card's postal code: banks check it there.

## Test it

Create the checkout with a **test key** (`bx_test_…`). The same form opens and says that no real money moves. It takes test
cards only, with any future date and any three-digit code. The simulator is enough.

| Card | Result |
| --- | --- |
| `4242 4242 4242 4242` | Paid |
| `4000 0025 0000 3155` | The bank asks for a check, then paid |
| `4000 0000 0000 9995` | Declined: the customer can try another card |

[All the test cards](https://docs.baxpay.com/sandbox/#test-cards).

## If something goes wrong

- **Xcode does not find the package.** Check the address, then **File > Packages > Reset Package Caches**.
- **The customer does not come back from the bank's app.** Check the scheme in Xcode, that `returnURL` starts with it, and
  that your app calls `BaxPay.handle`.
- **No Apple Pay button.** The phone needs a card in Wallet, and the app needs its capability and merchant ID.
- **The form closes at once.** Read `error.code` and `error.message`.

## Help

- The [guide](https://docs.baxpay.com/sdks/swift/), and the guides on [checkouts](https://docs.baxpay.com/checkouts/) and [events](https://docs.baxpay.com/webhooks/).
- A question? [Write to us](https://baxpay.com/contact).

MIT licence.
