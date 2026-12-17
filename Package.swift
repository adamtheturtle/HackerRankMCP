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
            revision: "61fb72921c29403f232c5272b0f37f8cda8efcbe"
        ),
        .package(url: "https://github.com/adamtheturtle/HackerRankKit.git", exact: "0.12.1"),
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
