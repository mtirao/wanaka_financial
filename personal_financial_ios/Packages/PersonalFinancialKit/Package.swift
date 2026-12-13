// swift-tools-version: 6.0
import PackageDescription

// UI-free core of the app: backend client, models and expense math.
// Also builds for macOS so `swift test` runs on the Mac without a simulator.
//
// - WanakaAPI: the client generated from the backend's OpenAPI spec (openapi/openapi.json) by
//   scripts/generate-api-client.sh at the repository root. Committed, never edited by hand.
// - PersonalFinancialKit: the app-facing layer (BFFAPI facade, APIError, models, outbox).
let package = Package(
    name: "PersonalFinancialKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PersonalFinancialKit", targets: ["PersonalFinancialKit"]),
        .library(name: "WanakaAPI", targets: ["WanakaAPI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.8.0"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.1.0"),
    ],
    targets: [
        .target(
            name: "WanakaAPI",
            dependencies: [.product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")]
        ),
        .target(
            name: "PersonalFinancialKit",
            dependencies: [
                "WanakaAPI",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ]
        ),
        .testTarget(name: "PersonalFinancialKitTests", dependencies: ["PersonalFinancialKit", "WanakaAPI"]),
    ]
)
