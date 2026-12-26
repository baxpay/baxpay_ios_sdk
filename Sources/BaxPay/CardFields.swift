import StripePaymentsUI
import SwiftUI
import UIKit

/// The payment partner's own text fields (they read the number, the app never does), drawn as BaxPay's payment page:
/// one rounded box each. If a later version of theirs is built another way, they keep their own look and still work.
struct CardFields: UIViewRepresentable {
    let form: STPCardFormView
    let enabled: Bool
    @Binding var complete: Bool

    func makeUIView(context: Context) -> Box { Box(form) { complete = $0 } }
    func updateUIView(_ box: Box, context: Context) { form.isUserInteractionEnabled = enabled }

    /// Banks check the postal code in these countries only. Elsewhere it is not asked, nor the country guessed.
    static let asksPostalCode = ["US", "CA", "GB"].contains(Locale.current.regionCode ?? "")

    /// What was typed, once complete.
    static func read(_ form: STPCardFormView) -> STPPaymentMethodParams? {
        let card = form.cardParams
        if !asksPostalCode { card?.billingDetails = nil }
        return card
    }

    final class Box: UIView, STPCardFormViewDelegate {
        private let form: STPCardFormView
        private let changed: (Bool) -> Void
        private var height: CGFloat = 0

        init(_ form: STPCardFormView, changed: @escaping (Bool) -> Void) {
            self.form = form
            self.changed = changed
            super.init(frame: .zero)
            form.delegate = self
            form.backgroundColor = .clear
            form.tintColor = Look.text
            form.translatesAutoresizingMaskIntoConstraints = false
            addSubview(form)
            NSLayoutConstraint.activate([
                form.topAnchor.constraint(equalTo: topAnchor),
                form.leadingAnchor.constraint(equalTo: leadingAnchor), form.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
            dress()
            measure()
        }

        required init?(coder: NSCoder) { fatalError("Made in code only.") }

        func cardFormView(_ form: STPCardFormView, didChangeToStateComplete complete: Bool) { changed(complete) }

        override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: height) }

        override func layoutSubviews() {
            super.layoutSubviews()
            form.layoutIfNeeded()
            dress()
            measure()
        }

        override func traitCollectionDidChange(_ previous: UITraitCollection?) {
            super.traitCollectionDidChange(previous)
            dress()
        }

        private func measure() {
            let size = CGSize(width: bounds.width > 0 ? bounds.width : 320, height: UIView.layoutFittingCompressedSize.height)
            let now = form.systemLayoutSizeFitting(size, withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
            guard abs(now - height) > 0.5 else { return }
            height = now
            invalidateIntrinsicContentSize()
        }

        private func dress() {
            let fields = Self.fields(in: form)
            var rows: [UIStackView] = []
            for field in fields {
                field.backgroundColor = Look.field
                field.layer.cornerRadius = Look.corner
                field.layer.borderWidth = 1
                field.layer.borderColor = Look.line.resolvedColor(with: traitCollection).cgColor
                if let row = field.superview as? UIStackView, !rows.contains(row) { rows.append(row) }
            }
            for stack in rows + rows.prefix(1).compactMap({ $0.superview as? UIStackView }) {
                if stack.spacing != 12 { stack.spacing = 12 }
                // The lines the partner draws between its fields.
                stack.layer.sublayers?.filter { $0 is CAShapeLayer }.forEach { $0.isHidden = true }
            }
            for row in rows where row.constraints.allSatisfy({ $0.identifier != "baxpay" }) {
                let height = row.heightAnchor.constraint(greaterThanOrEqualToConstant: 56)
                height.identifier = "baxpay"
                height.priority = .init(999) // A hidden row has none.
                height.isActive = true
            }
            // Number, expiry, security code, then country and postal code. A hidden postal code is not required.
            // Some countries have none (Ireland): the partner hides it by itself, and leaves the country.
            if !CardFields.asksPostalCode, fields.count == 5, rows.count == 4, rows.dropFirst(2).contains(where: { !$0.isHidden }) {
                fields[4].isHidden = true
                rows.dropFirst(2).forEach { $0.isHidden = true }
            }
        }

        private static func fields(in view: UIView) -> [UITextField] {
            view.subviews.flatMap { ($0 as? UITextField).map { [$0] } ?? fields(in: $0) }
        }
    }
}
