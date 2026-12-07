// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WaalDeck",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "WaalDeckCore", targets: ["WaalDeckCore"]),
        .executable(name: "WaalDeck", targets: ["WaalDeck"]),
        .executable(name: "WaalDeckVerify", targets: ["WaalDeckVerify"])
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.2.0")
    ],
    targets: [
        .target(
            name: "WaalDeckCore",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Sources/WaalDeckCore"
        ),
        .executableTarget(
            name: "WaalDeck",
            dependencies: [
                "WaalDeckCore",
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Sources/WaalDeck"
        ),
        .executableTarget(
            name: "WaalDeckVerify",
            dependencies: ["WaalDeckCore"],
            path: "Sources/WaalDeckVerify"
        )
    ]
)
