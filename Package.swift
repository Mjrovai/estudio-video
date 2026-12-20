// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Estudio",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Estudio", targets: ["Estudio"]),
        .executable(name: "estudio-cli", targets: ["estudio-cli"]),
        .library(name: "EstudioCore", targets: ["EstudioCore"]),
    ],
    targets: [
        // modelo do projeto, montagem (AVFoundation) e exportação: usado pelo app e pela linha de comando
        .target(name: "EstudioCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // o app (SwiftUI)
        .executableTarget(name: "Estudio", dependencies: ["EstudioCore"], path: "Sources/App", swiftSettings: [.swiftLanguageMode(.v5)]),
        // linha de comando: conferir e exportar um projeto sem abrir o app
        .executableTarget(name: "estudio-cli", dependencies: ["EstudioCore"], path: "Sources/LinhaDeComando", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
