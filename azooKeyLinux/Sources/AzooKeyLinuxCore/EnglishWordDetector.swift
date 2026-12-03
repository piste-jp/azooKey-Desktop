import Foundation

/// ローマ字入力で打った小文字の並びが、英単語かどうかを見分ける。
///
/// 本家にはない Ubuntu 版だけの機能。打った文字がまるごと 1 つの英単語のときだけを扱い、
/// 日本語の文の途中に混ざった英単語は扱わない。
///
/// 英単語とみなすのは、次の両方を満たすとき。
/// - 英単語の辞書か、利用者が英字に直した語の記録にある
/// - ローマ字として読み切れない (`RomajiReadability`)
///
/// 「sake」「made」「token」のようにローマ字として読める語は、辞書にあっても日本語のままにする。
public final class EnglishWordDetector {
    /// 判定する語の最短の長さ
    static let minimumLength = 3
    /// 末尾の子音だけが余っている語 (「めえちんg」) を英単語とみなす最短の長さ。
    /// 短い語は日本語を打っている途中と区別できない (「hand」は「判断」の途中)
    static let minimumLengthForPendingTail = 5

    /// 辞書の語。小文字にして、文字コードの順に並べてある
    private let words: [String]
    /// 利用者が F10 で英字に直した語
    public private(set) var learnedWords: Set<String>
    private let learnedWordsURL: URL?

    /// - Parameters:
    ///   - words: 英単語の辞書
    ///   - learnedWordsURL: 利用者が英字に直した語を保存するファイル。1 行に 1 語
    public init(words: Set<String>, learnedWordsURL: URL? = nil) {
        self.words = words.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        self.learnedWordsURL = learnedWordsURL
        self.learnedWords = learnedWordsURL.map(Self.loadWords(at:)) ?? []
    }

    /// システムの英単語辞書を読み込む。辞書がなければ、利用者が直した語だけで判定する
    public convenience init(dataDirectoryURL: URL) {
        let systemDictionaryPaths = ["/usr/share/dict/american-english", "/usr/share/dict/words"]
        let words = systemDictionaryPaths.lazy
            .map { Self.loadWords(at: URL(fileURLWithPath: $0)) }
            .first { !$0.isEmpty } ?? []
        self.init(
            words: words,
            learnedWordsURL: dataDirectoryURL.appendingPathComponent("english-words.txt", isDirectory: false)
        )
    }

    /// 打った小文字の並びを、英字のまま入れるべきか
    public func isEnglishWord(_ typed: String) -> Bool {
        guard typed.count >= Self.minimumLength else {
            return false
        }
        let isLearned = self.learnedWords.contains(typed)
        guard isLearned || self.firstWord(notBefore: typed) == typed else {
            return false
        }
        switch RomajiReadability.analyze(typed) {
        case .readable:
            return false
        case .pendingTail:
            return isLearned || typed.count >= Self.minimumLengthForPendingTail
        case .unreadable:
            return true
        }
    }

    /// `typed` で始まる、`typed` より長い語があるか。
    ///
    /// 「testing」を打っている途中の「testi」のように、英単語の書きかけかどうかを調べるのに使う
    public func hasLongerWord(startingWith typed: String) -> Bool {
        if self.learnedWords.contains(where: { $0.count > typed.count && $0.hasPrefix(typed) }) {
            return true
        }
        guard let index = self.firstIndex(notBefore: typed) else {
            return false
        }
        // 並べた順では、`typed` で始まる語は `typed` 自身のすぐ後ろに続く
        return self.words[index...].prefix(2).contains { $0.count > typed.count && $0.hasPrefix(typed) }
    }

    /// 並べた順で `typed` 以降にある最初の語の位置
    private func firstIndex(notBefore typed: String) -> Int? {
        var low = 0
        var high = self.words.count
        while low < high {
            let middle = (low + high) / 2
            if self.words[middle].utf8.lexicographicallyPrecedes(typed.utf8) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < self.words.count ? low : nil
    }

    private func firstWord(notBefore typed: String) -> String? {
        self.firstIndex(notBefore: typed).map { self.words[$0] }
    }

    /// 利用者が英字に直した語を覚える
    public func learn(_ typed: String) {
        guard typed.count >= Self.minimumLength,
              typed.unicodeScalars.allSatisfy({ (0x61...0x7a).contains($0.value) }),
              self.learnedWords.insert(typed).inserted,
              let learnedWordsURL else {
            return
        }
        let content = self.learnedWords.sorted().joined(separator: "\n") + "\n"
        try? FileManager.default.createDirectory(
            at: learnedWordsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? content.write(to: learnedWordsURL, atomically: true, encoding: .utf8)
    }

    /// 1 行に 1 語のファイルから、英字だけでできた語を小文字にして読む
    private static func loadWords(at url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        var words = Set<String>()
        for line in data.split(separator: UInt8(ascii: "\n")) where line.count >= Self.minimumLength {
            var bytes = [UInt8]()
            bytes.reserveCapacity(line.count)
            var isWord = true
            for byte in line {
                switch byte {
                case UInt8(ascii: "a")...UInt8(ascii: "z"):
                    bytes.append(byte)
                case UInt8(ascii: "A")...UInt8(ascii: "Z"):
                    bytes.append(byte + 0x20)
                default:
                    isWord = false
                }
                if !isWord {
                    break
                }
            }
            if isWord {
                words.insert(String(decoding: bytes, as: UTF8.self))
            }
        }
        return words
    }
}

/// 小文字の並びがローマ字として読めるかを調べる。
///
/// 変換そのものは Core が行う。ここでは英単語との見分けに使うだけなので、対応表は厳しめにしてある。
/// 小書きの「l」「x」、「ch」以外の「c」、「q」「v」はローマ字として扱わない。
/// これらを含む並びが英単語の辞書にも載っていることは、日本語の入力ではほぼ起きない。
public enum RomajiReadability: Equatable {
    /// 最後までかなとして読める (「sake」「token」)
    case readable
    /// 途中までは読めて、末尾に次のかなの書きかけが残っている (「meeting」の g)
    case pendingTail
    /// 途中に読めない並びがある (「codex」の x、「test」の st)
    case unreadable

    private static let vowels: Set<UInt8> = Set("aiueo".utf8)
    /// 母音の前に置ける子音の並び
    private static let onsets: Set<String> = [
        "k", "s", "t", "n", "h", "m", "y", "r", "w", "g", "z", "d", "b", "p", "f", "j",
        "ky", "sh", "sy", "ch", "ty", "ts", "ny", "hy", "my", "ry", "gy", "zy", "jy", "dy", "by", "py", "th", "dh"
    ]
    /// `onsets` のどれかの書きかけになる並び
    private static let onsetPrefixes: Set<String> = {
        var prefixes = Set<String>()
        for onset in onsets {
            for length in 1...onset.utf8.count {
                prefixes.insert(String(onset.prefix(length)))
            }
        }
        // 「ch」の書きかけ
        prefixes.insert("c")
        return prefixes
    }()

    public static func analyze(_ typed: String) -> RomajiReadability {
        let bytes = Array(typed.utf8)
        var index = 0
        while index < bytes.count {
            if Self.vowels.contains(bytes[index]) {
                index += 1
                continue
            }
            // 子音が続く範囲
            var end = index
            while end < bytes.count, !Self.vowels.contains(bytes[end]) {
                end += 1
            }
            let cluster = String(decoding: bytes[index..<end], as: UTF8.self)
            if end == bytes.count {
                return Self.analyzeTail(cluster)
            }
            guard Self.isReadableBeforeVowel(cluster) else {
                return .unreadable
            }
            index = end + 1
        }
        return .readable
    }

    /// 母音の直前にある子音の並びが読めるか。「ん」と「っ」を前から取り除いて調べる
    private static func isReadableBeforeVowel(_ cluster: String) -> Bool {
        var rest = Substring(cluster)
        while true {
            if Self.onsets.contains(String(rest)) {
                return true
            }
            guard let first = rest.first, rest.count >= 2 else {
                return false
            }
            let second = rest[rest.index(after: rest.startIndex)]
            if first == "n" {
                // 「ん」。「nn」と打った場合は 2 文字で「ん」
                rest = rest.dropFirst(second == "n" && rest.count >= 3 ? 2 : 1)
            } else if first == second || (first == "t" && second == "c") {
                // 「っ」(「kk」「tch」)
                rest = rest.dropFirst()
            } else {
                return false
            }
        }
    }

    /// 末尾に残った子音の並びを調べる
    private static func analyzeTail(_ cluster: String) -> RomajiReadability {
        var rest = Substring(cluster)
        while let first = rest.first {
            if rest == "n" || rest == "nn" {
                // 末尾の「n」は「ん」として読める
                return .readable
            }
            if Self.onsetPrefixes.contains(String(rest)) {
                return .pendingTail
            }
            guard rest.count >= 2 else {
                return .unreadable
            }
            let second = rest[rest.index(after: rest.startIndex)]
            if first == "n" {
                rest = rest.dropFirst(second == "n" && rest.count >= 3 ? 2 : 1)
            } else if first == second || (first == "t" && second == "c") {
                rest = rest.dropFirst()
            } else {
                return .unreadable
            }
        }
        return .readable
    }
}
