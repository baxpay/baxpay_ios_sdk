import PassKit
import StripePaymentsUI
import SwiftUI

/// The card form, drawn as BaxPay's payment page on a phone.
struct FormView: View {
    @ObservedObject var model: FormModel
    let partner: Partner
    let asked: UIColor?

    @State private var fields: STPCardFormView?
    @State private var complete = false

    private var color: UIColor { asked ?? UIColor(hex: model.checkout?.branding?.primaryColor ?? "") ?? Look.purple }

    var body: some View {
        VStack(spacing: 0) {
            top
            if let checkout = model.checkout {
                ScrollViewReader { page in
                    ScrollView { content(checkout).padding(20) }
                        // Under the fields: out of sight on a small phone.
                        .onChange(of: model.problem) { if $0 != nil { withAnimation { page.scrollTo("problem", anchor: .bottom) } } }
                }
                // Made once the partner's key is known: it tells if the choice of the card's network is due.
                .onAppear { if fields == nil { fields = STPCardFormView(style: .borderless) } }
                bottom(checkout)
            } else {
                Spacer()
                ProgressView(Look.say("loading")).tint(Color(color)).foregroundColor(Color(Look.quiet))
                Spacer()
            }
        }
        .background(Color(Look.page).ignoresSafeArea())
        .foregroundColor(Color(Look.text))
        .task { await model.load { partner.borrow($0) } }
        .alert(Look.say("bank_title"), isPresented: .constant(model.bankCheck != nil)) {
            Button(Look.say("bank_approve")) { Task { await model.answerTestBank(approved: true) } }
            Button(Look.say("bank_refuse"), role: .cancel) { Task { await model.answerTestBank(approved: false) } }
        } message: {
            Text(Look.say("bank_body"))
        }
    }

    private var top: some View {
        VStack(spacing: 18) {
            HStack {
                Image("baxpay-logo", bundle: Look.texts).resizable().scaledToFit().frame(height: 24).accessibilityLabel("BaxPay")
                Spacer()
                Button(action: model.close) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36)
                        .background(Color(Look.field), in: Circle()).overlay(Circle().stroke(Color(Look.line)))
                }
                .foregroundColor(Color(Look.quiet)).disabled(!model.canClose).accessibilityLabel(Look.say("close"))
            }
            if let checkout = model.checkout {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        label("amount")
                        Text(price(checkout)).font(.system(size: 38, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 6) {
                        if let logo = checkout.branding?.logoUrl.flatMap(URL.init(string:)) {
                            AsyncImage(url: logo) { $0.resizable().scaledToFit() } placeholder: { Color.clear }.frame(maxWidth: 96, maxHeight: 36, alignment: .trailing)
                        }
                        label("requested_by").multilineTextAlignment(.trailing)
                        Text(checkout.sellerName).font(.callout.weight(.semibold)).multilineTextAlignment(.trailing).lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(
            RadialGradient(colors: [Color(color).opacity(0.2), .clear], center: .topLeading, startRadius: 0, endRadius: 320).ignoresSafeArea()
        )
        .overlay(Rectangle().fill(Color(Look.line)).frame(height: 1), alignment: .bottom)
    }

    @ViewBuilder
    private func content(_ checkout: API.Checkout) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.isTest {
                notice("test_card_required", title: "test_title", icon: "testtube.2", color: Look.warm)
            } else if partner.hasApplePay {
                ApplePayButton { Task { await model.pay { await partner.applePay($0, checkout) } } }
                    .frame(height: Look.button).disabled(model.busy)
                HStack(spacing: 12) {
                    Rectangle().fill(Color(Look.line)).frame(height: 1)
                    Text(Look.say("card")).font(.footnote.weight(.medium)).foregroundColor(Color(Look.quiet)).fixedSize()
                    Rectangle().fill(Color(Look.line)).frame(height: 1)
                }
            }
            if let fields {
                CardFields(form: fields, enabled: !model.busy, complete: $complete).fixedSize(horizontal: false, vertical: true)
            }
            if let problem = model.problem {
                notice(problem, icon: "exclamationmark.circle", color: Look.bad).id("problem")
            }
        }
    }

    private func bottom(_ checkout: API.Checkout) -> some View {
        VStack(spacing: 12) {
            Button(action: pay) {
                HStack(spacing: 8) {
                    if model.busy { ProgressView().tint(Color(color.readable)) } else { Image(systemName: "lock.fill").font(.footnote) }
                    Text(String(format: Look.say("pay"), price(checkout))).fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: Look.button)
                .foregroundColor(Color(color.readable))
                .background(Color(color), in: Capsule())
                .opacity(complete || model.busy ? 1 : 0.45)
            }
            .disabled(!complete || model.busy)
            Text(Look.say("secured_by")).multilineTextAlignment(.center).font(.caption).foregroundColor(Color(Look.quiet))
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .overlay(Rectangle().fill(Color(Look.line)).frame(height: 1), alignment: .top)
    }

    private func pay() {
        guard let params = fields.flatMap(CardFields.read), let card = params.card else { return }
        _ = fields?.resignFirstResponder()
        Task {
            if model.isTest {
                await model.payTestCard(number: card.number ?? "", month: card.expMonth?.intValue ?? 0, year: 2000 + (card.expYear?.intValue ?? 0) % 100, cvc: card.cvc ?? "")
            } else {
                await model.pay { await partner.pay($0, with: params, color: color) }
            }
        }
    }

    private func label(_ name: String) -> some View {
        Text(Look.say(name)).kerning(1.4).font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundColor(Color(Look.quiet))
    }

    private func notice(_ name: String, title: String? = nil, icon: String, color: UIColor) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundColor(Color(color)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(Look.say(title)).font(.subheadline.weight(.semibold)) }
                Text(Look.say(name)).font(.footnote).foregroundColor(title == nil ? Color(color) : Color(Look.quiet))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(color).opacity(0.1), in: RoundedRectangle(cornerRadius: Look.corner))
        .overlay(RoundedRectangle(cornerRadius: Look.corner).stroke(Color(color).opacity(0.35)))
        .accessibilityElement(children: .combine)
    }

    private func price(_ checkout: API.Checkout) -> String { checkout.amount.value.formatted(.currency(code: checkout.currency)) }
}

/// Apple's own button: it may not be drawn another way.
private struct ApplePayButton: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> PKPaymentButton {
        let button = PKPaymentButton(paymentButtonType: .plain, paymentButtonStyle: .automatic)
        button.cornerRadius = Look.button / 2
        button.addAction(UIAction { _ in context.coordinator.action() }, for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: PKPaymentButton, context: Context) {
        context.coordinator.action = action
        button.isEnabled = context.environment.isEnabled
    }

    func makeCoordinator() -> Coordinator { Coordinator(action) }
    final class Coordinator {
        var action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
    }
}
