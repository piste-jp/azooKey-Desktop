@testable import AzooKeyLinuxCore
import Core
import Foundation
import Testing

enum ZenzaiTestSupport {
    /// `<パッケージ>/.build/zenz`
    static let modelDirectoryURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent(".build/zenz", isDirectory: true)

    static var modelExists: Bool {
        ProcessInfo.processInfo.environment["AZK_LINUX_ZENZAI"] != "0"
            && FileManager.default.fileExists(
                atPath: Self.modelDirectoryURL.appendingPathComponent(ConverterHost.zenzaiWeightFileName).path
            )
    }
}

/// Zenzai (ニューラルかな漢字変換) を通した変換のテスト。
///
/// モデルは `Tools/fetch-model.sh` で `.build/zenz` に取得する。モデルがないとき、
/// または `AZK_LINUX_ZENZAI=0` でビルドしたときは実行しない。
@MainActor
@Suite(.serialized, .enabled(if: ZenzaiTestSupport.modelExists))
struct ZenzaiTests {
    private typealias Keysym = KeyTranslator.Keysym

    private static let host: ConverterHost = {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("azookey-linux-zenzai-tests-\(UUID().uuidString)", isDirectory: true)
        return ConverterHost(dataDirectoryURL: directory, resourcesDirectoryURL: ZenzaiTestSupport.modelDirectoryURL)
    }()

    /// `leftContext` をカーソルの左にある文字列として渡したうえで、`input` を打ったときの未確定文字列
    private func convert(_ input: String, leftContext: String? = nil) -> String {
        let client = MockClient()
        let session = EngineSession(host: Self.host, client: client)
        session.enable()
        session.focusIn()
        if let leftContext {
            let count = leftContext.unicodeScalars.count
            session.setSurroundingText(SurroundingText(text: leftContext, cursor: count, anchor: count))
        }
        for scalar in input.unicodeScalars {
            // 大文字は Shift を押しながら打つ
            let isUpper = (0x41...0x5a).contains(scalar.value)
            let state = isUpper ? KeyTranslator.Modifier.shift : 0
            _ = session.processKeyEvent(keyval: scalar.value, keycode: 0, state: state)
        }
        let result = client.preedit.text
        _ = session.processKeyEvent(keyval: Keysym.escape, keycode: 0, state: 0)
        return result
    }

    @Test func モデルを読み込める() {
        #expect(Self.host.zenzaiWeightExists)
    }

    @Test func 大文字で打ち始めた英単語を書き換えない() {
        #expect(self.convert("Apple") == "Apple")
        #expect(self.convert("Claude") == "Claude")
        #expect(self.convert("kyouhaFable") == "今日はFable")
    }

    @Test func 離れた語を手掛かりに同音異義語を選ぶ() {
        // 「歯」から「歯科医」「診て」を選ぶ。隣の語とのつながりだけでは決まらない
        #expect(self.convert("hagaitainodesikainimitemoratta") == "歯が痛いので歯科医に診てもらった")
    }

    @Test func カーソルの左の文によって変換が変わる() {
        let painting = self.convert("kakituduketeiru", leftContext: "彼の今回の絵はどうやら超大作のようだ。もう何日も")
        let novel = self.convert("kakituduketeiru", leftContext: "彼の今回の小説はどうやら超大作のようだ。もう何日も")
        #expect(painting.hasPrefix("描き"))
        #expect(novel.hasPrefix("書き"))
    }
}
