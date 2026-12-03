import Core

/// IBus のキーイベントを、Core が受け取る `KeyEventCore` に変換する。
///
/// Core は macOS の仮想キーコードで特殊キーを判定するため、X の keysym を対応する
/// macOS のキーコードに読み替える。文字キーは `characters` で渡す。
public enum KeyTranslator {
    /// IBus の修飾キーのビット
    public enum Modifier {
        public static let shift: UInt32 = 1 << 0
        public static let lock: UInt32 = 1 << 1
        public static let control: UInt32 = 1 << 2
        public static let mod1: UInt32 = 1 << 3  // Alt
        public static let mod4: UInt32 = 1 << 6  // Super
        public static let `super`: UInt32 = 1 << 26
        public static let hyper: UInt32 = 1 << 27
        public static let meta: UInt32 = 1 << 28
        public static let release: UInt32 = 1 << 30
    }

    /// X の keysym
    public enum Keysym {
        public static let space: UInt32 = 0x0020
        public static let backSpace: UInt32 = 0xff08
        public static let tab: UInt32 = 0xff09
        public static let isoLeftTab: UInt32 = 0xfe20
        public static let `return`: UInt32 = 0xff0d
        public static let escape: UInt32 = 0xff1b
        public static let delete: UInt32 = 0xffff
        public static let home: UInt32 = 0xff50
        public static let left: UInt32 = 0xff51
        public static let up: UInt32 = 0xff52
        public static let right: UInt32 = 0xff53
        public static let down: UInt32 = 0xff54
        public static let pageUp: UInt32 = 0xff55
        public static let pageDown: UInt32 = 0xff56
        public static let end: UInt32 = 0xff57
        public static let f6: UInt32 = 0xffc3
        public static let f7: UInt32 = 0xffc4
        public static let f8: UInt32 = 0xffc5
        public static let f9: UInt32 = 0xffc6
        public static let f10: UInt32 = 0xffc7
        public static let kpEnter: UInt32 = 0xff8d
        public static let kpSeparator: UInt32 = 0xffac
        public static let kpDecimal: UInt32 = 0xffae
        public static let kpDivide: UInt32 = 0xffaf
        public static let kp0: UInt32 = 0xffb0
        public static let kp9: UInt32 = 0xffb9
        public static let kanji: UInt32 = 0xff21
        public static let muhenkan: UInt32 = 0xff22
        public static let henkan: UInt32 = 0xff23
        public static let hiragana: UInt32 = 0xff25
        public static let katakana: UInt32 = 0xff26
        public static let hiraganaKatakana: UInt32 = 0xff27
        public static let zenkakuHankaku: UInt32 = 0xff2a
        public static let eisuToggle: UInt32 = 0xff30
        public static let hangul: UInt32 = 0xff31
        public static let hangulHanja: UInt32 = 0xff34
        public static let modifierRange: ClosedRange<UInt32> = 0xffe1...0xffee
    }

    /// macOS の仮想キーコード。Core の `UserAction.getUserAction` が参照する値
    enum MacKeyCode {
        static let `return`: UInt16 = 0x24
        static let tab: UInt16 = 48
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let numpadPeriod: UInt16 = 0x41
        static let numpadSlash: UInt16 = 0x4B
        static let numpadEnter: UInt16 = 0x4C
        static let numpadComma: UInt16 = 0x5F
        static let f6: UInt16 = 97
        static let f7: UInt16 = 98
        static let f8: UInt16 = 100
        static let f9: UInt16 = 101
        static let f10: UInt16 = 109
        static let eisu: UInt16 = 102
        static let kana: UInt16 = 104
        static let home: UInt16 = 0x73
        static let pageUp: UInt16 = 0x74
        static let forwardDelete: UInt16 = 0x75
        static let end: UInt16 = 0x77
        static let pageDown: UInt16 = 0x79
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
        /// 数字キー 0〜9
        static let digits: [UInt16] = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]
        /// どの特殊キーでもないことを表す。Core では文字として扱われる
        static let character: UInt16 = 0xFFFF
    }

    /// キーを離したイベントか
    public static func isRelease(state: UInt32) -> Bool {
        state & Modifier.release != 0
    }

    /// Shift や Control など、修飾キーそのもののイベントか
    public static func isModifierKey(keyval: UInt32) -> Bool {
        Keysym.modifierRange.contains(keyval)
    }

    /// 日本語と英数を切り替えるキーか。「半角/全角」と Ctrl+Space が当たる。
    ///
    /// US 配列のキーボードには「半角/全角」「無変換」「変換」がないので、Ctrl+Space でも切り替えられるようにする。
    public static func isLanguageToggleKey(keyval: UInt32, state: UInt32) -> Bool {
        if keyval == Keysym.zenkakuHankaku || keyval == Keysym.kanji {
            return true
        }
        return keyval == Keysym.space && Self.modifierFlags(state: state) == [.control]
    }

    public static func modifierFlags(state: UInt32) -> KeyEventCore.ModifierFlag {
        var flags: KeyEventCore.ModifierFlag = []
        if state & Modifier.shift != 0 {
            flags.insert(.shift)
        }
        if state & Modifier.control != 0 {
            flags.insert(.control)
        }
        // Alt と Super を使う操作はアプリやデスクトップのショートカットなので、IME では扱わない。
        // Core は command 付きのキーを必ず素通しするため、command として渡す。
        if state & (Modifier.mod1 | Modifier.mod4 | Modifier.super | Modifier.hyper | Modifier.meta) != 0 {
            flags.insert(.command)
        }
        return flags
    }

    /// - Parameter inputLanguage: 「半角/全角」キーを、今の言語と逆の言語への切り替えに読み替えるために使う
    public static func translate(keyval: UInt32, state: UInt32, inputLanguage: InputLanguage) -> KeyEventCore {
        if Self.isLanguageToggleKey(keyval: keyval, state: state) {
            // Core には、今の言語と逆の言語のキー (英数 / かな) が押されたものとして渡す。
            // Control が付いたままだと Core は未定義のショートカットとして扱うので、修飾キーは外す
            return KeyEventCore(
                modifierFlags: [],
                characters: nil,
                charactersIgnoringModifiers: nil,
                keyCode: inputLanguage == .japanese ? MacKeyCode.eisu : MacKeyCode.kana
            )
        }
        let characters = Self.characters(keyval: keyval)
        return KeyEventCore(
            modifierFlags: Self.modifierFlags(state: state),
            characters: characters,
            charactersIgnoringModifiers: characters,
            keyCode: Self.macKeyCode(keyval: keyval, inputLanguage: inputLanguage)
        )
    }

    static func macKeyCode(keyval: UInt32, inputLanguage: InputLanguage) -> UInt16 {
        switch keyval {
        case Keysym.return: MacKeyCode.return
        case Keysym.kpEnter: MacKeyCode.numpadEnter
        case Keysym.tab, Keysym.isoLeftTab: MacKeyCode.tab
        case Keysym.space: MacKeyCode.space
        case Keysym.backSpace: MacKeyCode.delete
        case Keysym.escape: MacKeyCode.escape
        case Keysym.delete: MacKeyCode.forwardDelete
        case Keysym.home: MacKeyCode.home
        case Keysym.end: MacKeyCode.end
        case Keysym.pageUp: MacKeyCode.pageUp
        case Keysym.pageDown: MacKeyCode.pageDown
        case Keysym.left: MacKeyCode.left
        case Keysym.right: MacKeyCode.right
        case Keysym.down: MacKeyCode.down
        case Keysym.up: MacKeyCode.up
        case Keysym.f6: MacKeyCode.f6
        case Keysym.f7: MacKeyCode.f7
        case Keysym.f8: MacKeyCode.f8
        case Keysym.f9: MacKeyCode.f9
        case Keysym.f10: MacKeyCode.f10
        case Keysym.kpDivide: MacKeyCode.numpadSlash
        case Keysym.kpSeparator: MacKeyCode.numpadComma
        case Keysym.kpDecimal: MacKeyCode.numpadPeriod
        // 「無変換」は Mac の JIS キーボードの「英数」と同じ位置にある
        case Keysym.muhenkan, Keysym.eisuToggle, Keysym.hangulHanja: MacKeyCode.eisu
        case Keysym.henkan, Keysym.hiragana, Keysym.katakana, Keysym.hiraganaKatakana, Keysym.hangul: MacKeyCode.kana
        case Keysym.zenkakuHankaku, Keysym.kanji:
            inputLanguage == .japanese ? MacKeyCode.eisu : MacKeyCode.kana
        case 0x30...0x39:
            MacKeyCode.digits[Int(keyval - 0x30)]
        default:
            MacKeyCode.character
        }
    }

    /// keysym が表す文字。文字を持たないキーは nil
    static func characters(keyval: UInt32) -> String? {
        let scalarValue: UInt32
        switch keyval {
        case 0x20...0x7e, 0xa0...0xff:
            // Latin-1 の範囲は keysym と Unicode が一致する
            scalarValue = keyval
        case Keysym.kp0...Keysym.kp9:
            scalarValue = 0x30 + (keyval - Keysym.kp0)
        case 0x0100_0000...0x0110_ffff:
            // Unicode を直接表す keysym
            scalarValue = keyval & 0x00ff_ffff
        default:
            return nil
        }
        return Unicode.Scalar(scalarValue).map { String(Character($0)) }
    }
}
