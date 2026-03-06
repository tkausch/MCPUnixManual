// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MCPUnixManual",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .executable(name: "mcp-unix-manual", targets: ["MCPUnixManual"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk", from: "0.11.0"),
    ],
    targets: [
        .executableTarget(
            name: "MCPUnixManual", dependencies: [
                .product(name: "MCP", package: "swift-sdk")
        ])
    ]
)
