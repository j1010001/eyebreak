// swift-tools-version:5.9
// Builds the EyeBreak executable. scripts/build.sh wraps it into EyeBreak.app.
import PackageDescription

let package = Package(
    name: "EyeBreak",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "EyeBreak", path: "Sources/EyeBreak")
    ]
)
