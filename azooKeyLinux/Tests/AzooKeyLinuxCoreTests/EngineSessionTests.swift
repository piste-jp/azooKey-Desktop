@testable import AzooKeyLinuxCore
import Core
import Foundation
import Testing

@MainActor
final class MockClient: EngineClient {
    var committed: [String] = []
    var preedit = Preedit.empty
    var lookupTable: LookupTable?
    var auxiliaryText: String?
    var inputMode: InputLanguage?

    func commitText(_ text: String) {
        // IBus では、確定しても未確定文字列は消えない。エンジンが消すまで残る
        self.committed.append(text)
    }

    func updatePreedit(_ preedit: Preedit) {
        self.preedit = preedit
    }

    func updateLookupTable(_ table: LookupTable?) {
        self.lookupTable = table
    }

    func updateAuxiliaryText(_ text: String?) {
        self.auxiliaryText = text
    }

    func updateInputMode(_ language: InputLanguage) {
        self.inputMode = language
    }
}

@MainActor
@Suite(.serialized)
struct EngineSessionTests {
    private typealias Keysym = KeyTranslator.Keysym
    private typealias Modifier = KeyTranslator.Modifier

    /// 辞書の読み込みに時間がかかるので、変換器はテスト全体で共有する。学習データは一時ディレクトリに置く
    private static let host: ConverterHost = {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("azookey-linux-tests-\(UUID().uuidString)", isDirectory: true)
        // システムの辞書に左右されないように、英単語の辞書はテスト用のものを渡す
        let detector = EnglishWordDetector(
            words: [
                "apple", "code", "codeword", "codex", "file", "google", "hand", "made", "meet", "meeting", "meetings",
                "next", "point", "sake", "sent", "tenant", "test", "testing", "token",
            ],
            learnedWordsURL: directory.appendingPathComponent("english-words.txt", isDirectory: false)
        )
        return ConverterHost(dataDirectoryURL: directory, englishWordDetector: detector)
    }()

    private func containsLatinLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x61...0x7a).contains($0.value) }
    }

    private func makeSession() -> (EngineSession, MockClient) {
        // 入力モードは変換器のホストが覚えているので、テストごとに日本語へ戻す
        Self.host.inputLanguage = .japanese
        let client = MockClient()
        let session = EngineSession(host: Self.host, client: client)
        session.enable()
        session.focusIn()
        return (session, client)
    }

    @discardableResult
    private func press(_ session: EngineSession, _ keyval: UInt32, state: UInt32 = 0) -> Bool {
        session.processKeyEvent(keyval: keyval, keycode: 0, state: state)
    }

    private func type(_ session: EngineSession, _ string: String) {
        for scalar in string.unicodeScalars {
            #expect(self.press(session, scalar.value))
        }
    }

    @Test func ライブ変換した結果をEnterで確定できる() {
        let (session, client) = self.makeSession()
        self.type(session, "nihongo")
        #expect(session.inputState == .composing)
        #expect(client.preedit.text == "日本語")
        #expect(client.preedit.cursor == 3)
        #expect(client.committed.isEmpty)

        #expect(self.press(session, Keysym.return))
        #expect(client.committed == ["日本語"])
        #expect(client.preedit.isEmpty)
        #expect(session.inputState == .none)
    }

    @Test func 一文字だけのときはひらがなのまま表示する() {
        let (session, client) = self.makeSession()
        self.type(session, "ka")
        #expect(client.preedit.text == "か")
        #expect(client.preedit.spans == [.init(start: 0, end: 1, style: .plain)])
    }

    @Test func スペースで候補を選んで確定できる() throws {
        let (session, client) = self.makeSession()
        self.type(session, "kanji")
        #expect(self.press(session, Keysym.space))
        #expect(session.inputState == .selecting)
        let firstPage = try #require(client.lookupTable)
        #expect(firstPage.cursor == 0)
        #expect(firstPage.labels?.first == "1")
        #expect(firstPage.candidates.count > 1)
        #expect(firstPage.candidates.count <= 9)
        // 選択中の候補が、変換対象の文節として表示される
        #expect(client.preedit.spans.first?.style == .focused)

        #expect(self.press(session, Keysym.space))
        let moved = try #require(client.lookupTable)
        #expect(moved.cursor == 1)
        #expect(client.preedit.text == moved.candidates[1])

        #expect(self.press(session, Keysym.return))
        #expect(client.committed == [moved.candidates[1]])
        #expect(client.lookupTable == nil)
        #expect(session.inputState == .none)
    }

    @Test func 数字キーで表示中の候補を確定できる() throws {
        let (session, client) = self.makeSession()
        self.type(session, "kanji")
        #expect(self.press(session, Keysym.space))
        let table = try #require(client.lookupTable)
        #expect(table.candidates.count >= 3)

        #expect(self.press(session, 0x33))  // 3
        #expect(client.committed == [table.candidates[2]])
        #expect(session.inputState == .none)
    }

    @Test func 候補が10件以上あるとき表示範囲が選択行に追従する() throws {
        let (session, client) = self.makeSession()
        self.type(session, "kou")
        #expect(self.press(session, Keysym.space))
        for _ in 0..<9 {
            #expect(self.press(session, Keysym.down))
        }
        let table = try #require(client.lookupTable)
        // 10 件目を選ぶと、表示範囲が 1 行ずれて末尾が選択行になる
        #expect(table.candidates.count == 9)
        #expect(table.cursor == 8)
        #expect(table.labels == (1...9).map(String.init))
    }

    @Test func バックスペースで消し切ると入力していない状態に戻る() {
        let (session, client) = self.makeSession()
        self.type(session, "ka")
        #expect(self.press(session, Keysym.backSpace))
        #expect(client.preedit.isEmpty)
        #expect(session.inputState == .none)
        // 未確定文字列がないときのバックスペースはアプリに渡す
        #expect(!self.press(session, Keysym.backSpace))
    }

    @Test func Escapeで入力を取り消せる() {
        let (session, client) = self.makeSession()
        self.type(session, "nihongo")
        #expect(self.press(session, Keysym.escape))
        #expect(client.preedit.isEmpty)
        #expect(client.committed.isEmpty)
        #expect(session.inputState == .none)
    }

    @Test func F7でカタカナにして確定できる() {
        let (session, client) = self.makeSession()
        self.type(session, "azuki")
        #expect(self.press(session, Keysym.f7))
        #expect(client.committed == ["アズキ"])
        #expect(session.inputState == .none)
    }

    @Test func 英数モードでは文字をアプリに直接入力させる() {
        let (session, client) = self.makeSession()
        #expect(self.press(session, Keysym.muhenkan))
        #expect(session.inputLanguage == .english)
        #expect(client.inputMode == .english)
        #expect(!self.press(session, 0x61))  // a
        #expect(!self.press(session, Keysym.space))
        #expect(!self.press(session, 0x31))  // 1
        #expect(client.committed.isEmpty)

        #expect(self.press(session, Keysym.henkan))
        #expect(session.inputLanguage == .japanese)
        #expect(client.inputMode == .japanese)
        self.type(session, "a")
        #expect(client.preedit.text == "あ")
    }

    @Test func 半角全角キーで日本語と英数を切り替える() {
        let (session, _) = self.makeSession()
        #expect(session.inputLanguage == .japanese)
        #expect(self.press(session, Keysym.zenkakuHankaku))
        #expect(session.inputLanguage == .english)
        #expect(self.press(session, Keysym.zenkakuHankaku))
        #expect(session.inputLanguage == .japanese)
    }

    @Test func ControlとSpaceで日本語と英数を切り替える() {
        let (session, client) = self.makeSession()
        #expect(self.press(session, Keysym.space, state: Modifier.control))
        #expect(session.inputLanguage == .english)
        #expect(client.inputMode == .english)
        #expect(!self.press(session, 0x61))  // a はアプリに渡る
        #expect(client.committed.isEmpty)

        #expect(self.press(session, Keysym.space, state: Modifier.control))
        #expect(session.inputLanguage == .japanese)
        #expect(client.inputMode == .japanese)
        self.type(session, "a")
        #expect(client.preedit.text == "あ")
    }

    @Test func Shiftも押したControlとSpaceは切り替えに使わない() {
        let (session, _) = self.makeSession()
        _ = self.press(session, Keysym.space, state: Modifier.control | Modifier.shift)
        #expect(session.inputLanguage == .japanese)
    }

    @Test func 切り替えた入力モードを別の入力先でも引き継ぐ() {
        let (first, _) = self.makeSession()
        #expect(self.press(first, Keysym.space, state: Modifier.control))
        #expect(first.inputLanguage == .english)

        // 新しく作られた入力先
        let secondClient = MockClient()
        let second = EngineSession(host: Self.host, client: secondClient)
        second.enable()
        second.focusIn()
        #expect(second.inputLanguage == .english)
        #expect(secondClient.inputMode == .english)

        // 既にある入力先に戻ったとき
        #expect(self.press(second, Keysym.space, state: Modifier.control))
        first.focusIn()
        #expect(first.inputLanguage == .japanese)
    }

    @Test func 入力中に英数へ切り替えると未確定文字列を保ったまま英字を足せる() {
        let (session, client) = self.makeSession()
        self.type(session, "ka")
        #expect(self.press(session, Keysym.muhenkan))
        #expect(session.inputLanguage == .english)
        #expect(self.press(session, 0x61))  // a
        #expect(client.preedit.text.hasSuffix("a"))
        #expect(client.committed.isEmpty)
    }

    @Test func 入力していないときのショートカットはアプリに渡す() {
        let (session, client) = self.makeSession()
        #expect(!self.press(session, 0x63, state: Modifier.control))  // Ctrl+C
        #expect(!self.press(session, 0x66, state: Modifier.mod1))  // Alt+F
        #expect(!self.press(session, 0x6c, state: Modifier.mod4 | Modifier.super))  // Super+L
        #expect(!self.press(session, Keysym.return))
        #expect(!self.press(session, Keysym.left))
        #expect(client.committed.isEmpty)
        #expect(client.preedit.isEmpty)
    }

    @Test func 矢印キーは未確定文字列があるあいだだけ受け取る() {
        let (session, client) = self.makeSession()
        let arrows = [Keysym.up, Keysym.down, Keysym.left, Keysym.right]
        for arrow in arrows {
            #expect(!self.press(session, arrow))
        }

        // 入力中は macOS 版と同じく、上・左・右は何もせずに受け取り、下は候補の選択に入る
        self.type(session, "tenki")
        #expect(self.press(session, Keysym.up))
        #expect(self.press(session, Keysym.left))
        #expect(self.press(session, Keysym.right))
        #expect(client.lookupTable == nil)
        #expect(self.press(session, Keysym.down))
        #expect(session.inputState == .selecting)
        #expect(client.lookupTable != nil)

        // 確定したあとは、またアプリに渡す
        #expect(self.press(session, Keysym.return))
        #expect(session.inputState == .none)
        #expect(client.lookupTable == nil)
        for arrow in arrows {
            #expect(!self.press(session, arrow))
        }
    }

    @Test func F10で英字に戻した語は次から自動で英字になる() throws {
        let (session, client) = self.makeSession()
        self.type(session, "kubectl")
        #expect(client.preedit.text != "kubectl")
        #expect(self.press(session, Keysym.f10))
        #expect(client.committed == ["kubectl"])
        #expect(client.preedit.isEmpty)

        self.type(session, "kubectl")
        #expect(client.preedit.text == "kubectl")
        #expect(self.press(session, Keysym.return))
        #expect(client.committed == ["kubectl", "kubectl"])

        let saved = try String(
            contentsOf: Self.host.dataDirectoryURL.appendingPathComponent("english-words.txt"),
            encoding: .utf8
        )
        #expect(saved.split(separator: "\n").contains("kubectl"))

        // US 配列では Ctrl+' が F10 の代わりになる
        self.type(session, "nvme")
        #expect(self.press(session, 0x27, state: Modifier.control))
        #expect(client.committed.last == "nvme")
    }

    @Test func 小文字で打った英単語は英字のまま入る() {
        let (session, client) = self.makeSession()
        for word in ["codex", "meeting", "apple", "google", "test", "testing", "code", "file", "next"] {
            self.type(session, word)
            #expect(client.preedit.text == word)
            #expect(self.press(session, Keysym.return))
            #expect(client.committed.last == word)
        }
        #expect(session.inputLanguage == .japanese)
    }

    @Test func ローマ字として読める語と短い書きかけは日本語のままにする() {
        let (session, client) = self.makeSession()
        // 「sake」「made」「token」は辞書にあっても、ローマ字として読める
        // 「hand」「sent」は「判断」「洗濯」を打っている途中と区別できない
        for word in ["sake", "made", "token", "hand", "sent", "meet"] {
            self.type(session, word)
            #expect(client.preedit.text != word)
            #expect(self.press(session, Keysym.escape))
        }
        self.type(session, "handann")
        #expect(!self.containsLatinLetter(client.preedit.text))
    }

    @Test func 英単語のあとに続けた日本語はローマ字として入る() {
        let (session, client) = self.makeSession()
        self.type(session, "meetingwotsuika")
        #expect(client.preedit.text.hasPrefix("meeting"))
        #expect(!self.containsLatinLetter(String(client.preedit.text.dropFirst("meeting".count))))
        #expect(self.press(session, Keysym.escape))

        // 「codeword」の書きかけに見えるあいだは英字のまま進み、外れたところで分け直す
        self.type(session, "codewo")
        #expect(client.preedit.text == "codewo")
        self.type(session, "kaku")
        #expect(client.preedit.text.hasPrefix("code"))
        #expect(!self.containsLatinLetter(String(client.preedit.text.dropFirst("code".count))))
        #expect(self.press(session, Keysym.escape))

        // 書きかけのまま確定しようとしたときも分け直す
        self.type(session, "codewo")
        #expect(self.press(session, Keysym.return))
        #expect(client.committed == ["codeを"])
    }

    @Test func 英単語に見えても母音が続けば日本語に戻す() {
        let (session, client) = self.makeSession()
        // 「ポイント」「テナント」を打っている途中で、いったん英単語になる
        self.type(session, "point")
        #expect(client.preedit.text == "point")
        self.type(session, "o")
        #expect(!self.containsLatinLetter(client.preedit.text))
        #expect(self.press(session, Keysym.escape))

        self.type(session, "tenanto")
        #expect(!self.containsLatinLetter(client.preedit.text))
    }

    @Test func 英字のまま入れた語をバックスペースで消せる() {
        let (session, client) = self.makeSession()
        self.type(session, "testing")
        #expect(self.press(session, Keysym.backSpace))
        #expect(client.preedit.text == "testin")
        self.type(session, "g")
        #expect(client.preedit.text == "testing")
        #expect(self.press(session, Keysym.escape))

        // 英単語でなくなったら、ローマ字としての表示に戻す
        self.type(session, "meeting")
        #expect(self.press(session, Keysym.backSpace))
        #expect(!client.preedit.text.hasPrefix("meet"))
        self.type(session, "g")
        #expect(client.preedit.text == "meeting")
        #expect(self.press(session, Keysym.escape))
        #expect(client.preedit.isEmpty)
        #expect(session.inputState == .none)
    }

    @Test func ローマ字として読めるかを見分ける() {
        let readable = ["sake", "made", "token", "kanji", "shinbun", "konnnichiha", "matcha", "kyou", "kitte"]
        for typed in readable {
            #expect(RomajiReadability.analyze(typed) == .readable, "\(typed)")
        }
        let pendingTail = ["meeting", "hand", "sent", "point", "kansh", "jadd", "github"]
        for typed in pendingTail {
            #expect(RomajiReadability.analyze(typed) == .pendingTail, "\(typed)")
        }
        let unreadable = ["codex", "apple", "google", "test", "code", "file", "next", "claude", "print"]
        for typed in unreadable {
            #expect(RomajiReadability.analyze(typed) == .unreadable, "\(typed)")
        }
    }

    /// 大文字は Shift を押しながら、それ以外はそのまま打つ
    private func typeWithShift(_ session: EngineSession, _ string: String) {
        for scalar in string.unicodeScalars {
            let isUpper = (0x41...0x5a).contains(scalar.value)
            #expect(self.press(session, scalar.value, state: isUpper ? Modifier.shift : 0))
        }
    }

    @Test func 大文字で打ち始めた語は確定するまで英字のまま入る() {
        let (session, client) = self.makeSession()
        for word in ["Fable", "Claude", "Codex", "Apple", "GitHub", "Node.js"] {
            self.typeWithShift(session, word)
            #expect(client.preedit.text == word)
            #expect(self.press(session, Keysym.return))
            #expect(client.committed.last == word)
        }
        // 入力モードは日本語のままで、確定したあとは日本語に戻る
        #expect(session.inputLanguage == .japanese)
        #expect(client.inputMode == .japanese)
        self.type(session, "ka")
        #expect(client.preedit.text == "か")
    }

    @Test func 英字のあいだのスペースは空白として入る() {
        let (session, client) = self.makeSession()
        self.typeWithShift(session, "Claude")
        #expect(self.press(session, Keysym.space))
        self.typeWithShift(session, "Code")
        #expect(client.preedit.text == "Claude Code")
        #expect(self.press(session, Keysym.return))
        #expect(client.committed == ["Claude Code"])
    }

    @Test func 大文字が続いたあとの小文字は日本語に戻る() {
        let (session, client) = self.makeSession()
        self.typeWithShift(session, "AIga")
        #expect(client.preedit.text == "AIが")
        #expect(self.press(session, Keysym.return))

        // 日本語の途中からでも英字にできる
        self.typeWithShift(session, "kyouhaApple")
        #expect(client.preedit.text.hasSuffix("Apple"))
        #expect(!client.preedit.text.contains("kyou"))
    }

    @Test func 英字の途中でControlとSpaceを押すと日本語に戻る() {
        let (session, client) = self.makeSession()
        self.typeWithShift(session, "Apple")
        #expect(self.press(session, Keysym.space, state: Modifier.control))
        #expect(session.inputLanguage == .japanese)
        self.type(session, "wokatta")
        #expect(client.preedit.text.hasPrefix("Apple"))
        #expect(!client.preedit.text.contains("wo"))
        #expect(client.committed.isEmpty)

        // 英字を入れていないときの Ctrl+Space は、これまでどおり英数に切り替える
        #expect(self.press(session, Keysym.return))
        #expect(self.press(session, Keysym.space, state: Modifier.control))
        #expect(session.inputLanguage == .english)
    }

    @Test func キーを離したイベントと修飾キーは扱わない() {
        let (session, client) = self.makeSession()
        #expect(!self.press(session, 0x61, state: Modifier.release))
        #expect(!self.press(session, 0xffe1))  // Shift_L
        #expect(client.preedit.isEmpty)
    }

    @Test func フォーカスが外れたら状態だけ片付けて自分では確定しない() {
        let (session, client) = self.makeSession()
        self.type(session, "nihongo")
        session.focusOut()
        // 表示中の未確定文字列は IBus 側が確定するので、エンジンからは確定を送らない
        #expect(client.committed.isEmpty)
        #expect(session.inputState == .none)
        #expect(client.lookupTable == nil)

        session.focusIn()
        self.type(session, "ka")
        #expect(client.preedit.text == "か")
    }

    @Test func 日本語モードのスペースは全角スペースを入力する() {
        let (session, client) = self.makeSession()
        #expect(self.press(session, Keysym.space))
        #expect(client.committed == ["　"])
    }

    @Test func 左側の文脈をCoreに渡せる() {
        let store = SurroundingTextStore()
        #expect(store.getLeftSideContext(maxCount: 10) == nil)
        store.set(SurroundingText(text: "今日は良い天気ですね", cursor: 5, anchor: 5))
        #expect(store.getLeftSideContext(maxCount: 3) == "は良い")
        #expect(store.getLeftSideContext(maxCount: 30) == "今日は良い")
        #expect(store.getRightSideContext(maxCount: 2) == "天気")
        store.set(SurroundingText(text: "あいう", cursor: 3, anchor: 3))
        #expect(store.getRightSideContext(maxCount: 5) == nil)
    }
}

@Suite
struct KeyTranslatorTests {
    @Test func 特殊キーをmacOSのキーコードに読み替える() {
        #expect(KeyTranslator.macKeyCode(keyval: KeyTranslator.Keysym.return, inputLanguage: .japanese) == 0x24)
        #expect(KeyTranslator.macKeyCode(keyval: KeyTranslator.Keysym.backSpace, inputLanguage: .japanese) == 51)
        #expect(KeyTranslator.macKeyCode(keyval: KeyTranslator.Keysym.pageDown, inputLanguage: .japanese) == 0x79)
        #expect(KeyTranslator.macKeyCode(keyval: 0x30, inputLanguage: .japanese) == 29)
        #expect(KeyTranslator.macKeyCode(keyval: 0x31, inputLanguage: .japanese) == 18)
        #expect(KeyTranslator.macKeyCode(keyval: 0x61, inputLanguage: .japanese) == 0xFFFF)
    }

    @Test func keysymから文字を得る() {
        #expect(KeyTranslator.characters(keyval: 0x61) == "a")
        #expect(KeyTranslator.characters(keyval: 0xa5) == "¥")
        #expect(KeyTranslator.characters(keyval: KeyTranslator.Keysym.kp0 + 7) == "7")
        #expect(KeyTranslator.characters(keyval: 0x0100_3042) == "あ")
        #expect(KeyTranslator.characters(keyval: KeyTranslator.Keysym.return) == nil)
    }

    @Test func AltとSuperはcommandとして渡す() {
        #expect(KeyTranslator.modifierFlags(state: KeyTranslator.Modifier.mod1) == [.command])
        #expect(KeyTranslator.modifierFlags(state: KeyTranslator.Modifier.shift | KeyTranslator.Modifier.control) == [.shift, .control])
        #expect(KeyTranslator.modifierFlags(state: KeyTranslator.Modifier.lock).isEmpty)
    }
}
