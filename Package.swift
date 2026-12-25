// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HackerRankMCP",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "HackerRankMCP", targets: ["HackerRankMCP"]),
        .executable(name: "hackerrank-mcp", targets: ["hackerrank-mcp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0"),
        .package(
            url: "https://github.com/adamtheturtle/MCPKit.git",
            from: "0.7.0"
        ),
        .package(url: "https://github.com/adamtheturtle/HackerRankKit.git", revision: "82f0a2c09b7705c50583bd47ef180a8fa2136a8e"),
    ],
    targets: [
        .target(
            name: "HackerRankMCP",
            dependencies: [
                .product(name: "HackerRankKit", package: "HackerRankKit"),
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "MCPKit", package: "MCPKit"),
            ]
        ),
        .executableTarget(
            name: "hackerrank-mcp",
            dependencies: [
                "HackerRankMCP",
                .product(name: "HackerRankKit", package: "HackerRankKit"),
                .product(name: "MCP", package: "swift-sdk"),
            ]
        ),
        .testTarget(
            name: "HackerRankMCPTests",
            dependencies: [
                "HackerRankMCP",
                .product(name: "HackerRankKitMock", package: "HackerRankKit"),
            ]
        ),
    ]
)
