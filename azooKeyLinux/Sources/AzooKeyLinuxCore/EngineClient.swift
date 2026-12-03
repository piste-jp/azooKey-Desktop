import Core

/// 未確定文字列の表示内容
public struct Preedit: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        case plain
        case unfocused
        case focused
    }

    public struct Span: Equatable, Sendable {
        /// 文字数 (Unicode スカラー) での位置。end は含まない
        public var start: Int
        public var end: Int
        public var style: Style

        public init(start: Int, end: Int, style: Style) {
            self.start = start
            self.end = end
            self.style = style
        }
    }

    public var text: String
    public var spans: [Span]
    /// 文字数 (Unicode スカラー) でのカーソル位置
    public var cursor: Int

    public init(text: String, spans: [Span], cursor: Int) {
        self.text = text
        self.spans = spans
        self.cursor = cursor
    }

    public static let empty = Preedit(text: "", spans: [], cursor: 0)

    public var isEmpty: Bool {
        self.text.isEmpty
    }
}

/// 候補ウィンドウに出す1ページ分の内容
public struct LookupTable: Equatable, Sendable {
    public var candidates: [String]
    /// 候補の左に出す番号。nil のときは番号を出さない
    public var labels: [String]?
    /// ページ内で選択中の行。nil のときは選択を表示しない
    public var cursor: Int?

    public init(candidates: [String], labels: [String]?, cursor: Int?) {
        self.candidates = candidates
        self.labels = labels
        self.cursor = cursor
    }
}

/// 入力先アプリの、カーソル前後の文字列
public struct SurroundingText: Equatable, Sendable {
    public var text: String
    /// 文字数 (Unicode スカラー) での位置
    public var cursor: Int
    public var anchor: Int

    public init(text: String, cursor: Int, anchor: Int) {
        self.text = text
        self.cursor = cursor
        self.anchor = anchor
    }
}

/// 入力先アプリへの出力。IBus への操作に対応する
@MainActor
public protocol EngineClient: AnyObject {
    func commitText(_ text: String)
    func updatePreedit(_ preedit: Preedit)
    /// nil のときは候補ウィンドウを隠す
    func updateLookupTable(_ table: LookupTable?)
    /// nil のときは補助テキストを隠す
    func updateAuxiliaryText(_ text: String?)
    func updateInputMode(_ language: InputLanguage)
}
