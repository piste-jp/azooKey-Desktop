// swift-tools-version: 6.1

import Foundation
import PackageDescription

// Zenzai (ニューラルかな漢字変換) を組み込むか。組み込むには、先に Tools/build-llama.sh で
// llama.cpp をビルドしておく。AZK_LINUX_ZENZAI=0 を付けると、llama.cpp なしでビルドできる。
let zenzaiEnabled = ProcessInfo.processInfo.environment["AZK_LINUX_ZENZAI"] != "0"

// Core は Linux では Zenzai を切って変換エンジンに依存している。trait は依存元どうしで足し合わされるので、
// ここで指定すれば Core に手を入れずに有効にできる。
let kanaKanjiConverterTraits: Set<Package.Dependency.Trait> = zenzaiEnabled ? ["Zenzai"] : []

// 変換エンジンは libllama をリンクする。Tools/build-llama.sh の出力先を探す場所に加える
let llamaLibraryDirectory = "\(Context.packageDirectory)/.build/llama/lib"
let llamaLinkerSettings: [LinkerSetting] = zenzaiEnabled
    ? [.unsafeFlags(["-L\(llamaLibraryDirectory)", "-Xlinker", "-rpath=\(llamaLibraryDirectory)"])]
    : []

let swiftSettings: [SwiftSetting] = [.interoperabilityMode(.Cxx), .swiftLanguageMode(.v5)]

let package = Package(
    name: "azooKeyLinux",
    dependencies: [
        .package(path: "../Core"),
        // Core/Package.swift と同じ revision を指定する
        .package(
            url: "https://github.com/azooKey/AzooKeyKanaKanjiConverter",
            revision: "6da817432df43103904332a237a424a1ff015d14",
            traits: kanaKanjiConverterTraits
        )
    ],
    targets: [
        .systemLibrary(
            name: "CIBus",
            pkgConfig: "ibus-1.0",
            providers: [.apt(["libibus-1.0-dev"])]
        ),
        // IBusEngine の GObject サブクラスと、Swift から呼ぶ薄い C API
        .target(
            name: "CAzooKeyIBus",
            dependencies: ["CIBus"]
        ),
        // IBus に依存しない入力処理。azooKeyMac の InputController に相当する
        .target(
            name: "AzooKeyLinuxCore",
            dependencies: [
                .product(name: "Core", package: "Core"),
                .product(name: "KanaKanjiConverterModuleWithDefaultDictionary", package: "AzooKeyKanaKanjiConverter")
            ],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "ibus-engine-azookey",
            dependencies: [
                "AzooKeyLinuxCore",
                "CAzooKeyIBus"
            ],
            swiftSettings: swiftSettings,
            linkerSettings: llamaLinkerSettings
        ),
        .testTarget(
            name: "AzooKeyLinuxCoreTests",
            dependencies: ["AzooKeyLinuxCore"],
            swiftSettings: swiftSettings,
            linkerSettings: llamaLinkerSettings
        )
    ]
)
