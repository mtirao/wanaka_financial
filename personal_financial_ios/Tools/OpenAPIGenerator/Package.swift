// swift-tools-version: 6.0
import PackageDescription

// Pins the Swift OpenAPI Generator CLI used by ../../scripts/generate-api-client.sh (at repo root).
// Kept out of PersonalFinancialKit so the app never resolves the generator and its
// dependencies; only the small runtime libraries are linked into the app.
let package = Package(
    name: "OpenAPIGenerator",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.0.0")
    ],
    targets: []
)
