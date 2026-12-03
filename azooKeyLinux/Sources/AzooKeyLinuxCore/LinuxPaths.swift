import Foundation

/// データの保存先。XDG Base Directory の規則に従う。
///
/// macOS 版の `AppGroup` (App Group のコンテナ) に相当する。
public enum LinuxPaths {
    /// `$XDG_DATA_HOME/azooKey`。既定では `~/.local/share/azooKey`
    public static func dataDirectoryURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL {
        let base: URL
        if let xdgDataHome = environment["XDG_DATA_HOME"], xdgDataHome.hasPrefix("/") {
            base = URL(fileURLWithPath: xdgDataHome, isDirectory: true)
        } else {
            base = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent(".local", isDirectory: true)
                .appendingPathComponent("share", isDirectory: true)
        }
        return base.appendingPathComponent("azooKey", isDirectory: true)
    }

    /// 学習データとユーザー辞書の保存先
    public static func memoryDirectoryURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL {
        Self.dataDirectoryURL(environment: environment, fileManager: fileManager)
            .appendingPathComponent("memory", isDirectory: true)
    }

    /// Zenzai のモデルなど、変換に使うリソースの置き場所。次の順で、`fileName` があるディレクトリを選ぶ。
    ///
    /// 1. 環境変数 `AZOOKEY_RESOURCES_DIR` (開発とテスト用)
    /// 2. 実行ファイルと同じディレクトリ (インストールしたとき。macOS 版のアプリ内リソースに相当)
    /// 3. `$XDG_DATA_HOME/azooKey/resources` (利用者が自分で置くとき)
    ///
    /// どこにもなければ 3 を返す。
    public static func resourcesDirectoryURL(
        containing fileName: String,
        dataDirectoryURL: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL {
        let userDirectory = dataDirectoryURL.appendingPathComponent("resources", isDirectory: true)
        var candidates: [URL] = []
        if let override = environment["AZOOKEY_RESOURCES_DIR"], override.hasPrefix("/") {
            candidates.append(URL(fileURLWithPath: override, isDirectory: true))
        }
        candidates.append(Bundle.main.bundleURL)
        candidates.append(userDirectory)
        return candidates.first {
            fileManager.fileExists(atPath: $0.appendingPathComponent(fileName, isDirectory: false).path)
        } ?? userDirectory
    }
}
