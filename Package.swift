// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BaxPay",
    defaultLocalization: "en",
    platforms: [.iOS(.v15)],
    products: [.library(name: "BaxPay", targets: ["BaxPay"])],
    dependencies: [.package(url: "https://github.com/stripe/stripe-ios-spm", from: "27.0.0")],
    targets: [
        .target(
            name: "BaxPay",
            dependencies: [
                .product(name: "StripePayments", package: "stripe-ios-spm"),
                .product(name: "StripePaymentsUI", package: "stripe-ios-spm"),
                .product(name: "StripeApplePay", package: "stripe-ios-spm"),
            ],
            resources: [.process("Resources")]
        ),
    ]
)
