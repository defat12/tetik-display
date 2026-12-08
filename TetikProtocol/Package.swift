// swift-tools-version: 6.0
//
//  TetikProtocol
//  Mac (TetikDisplay) ve iPad (TetikDisplayPad) uygulamalarının paylaştığı
//  paket biçimi. İki uygulama da bu paketi yerel bağımlılık olarak kullanır.
//

import PackageDescription

let package = Package(
    name: "TetikProtocol",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "TetikProtocol", targets: ["TetikProtocol"]),
    ],
    targets: [
        .target(name: "TetikProtocol"),
        .testTarget(name: "TetikProtocolTests", dependencies: ["TetikProtocol"]),
    ]
)
