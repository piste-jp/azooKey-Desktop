import Core

/// 候補ウィンドウの選択行と表示範囲。
///
/// azooKeyMac の `CandidatesViewController` と同じ規則で、9行の表示範囲を選択行に合わせて動かす。
/// IBus には表示範囲の候補だけを1ページとして渡す。
struct CandidateListState {
    private static let pageRows = 9

    private(set) var candidates: [CandidatePresentation] = []
    private(set) var currentSelectedRow = -1
    private(set) var showedRows: ClosedRange<Int> = 0...(CandidateListState.pageRows - 1)
    private(set) var isVisible = false
    var showCandidateIndex = false

    var numberOfVisibleRows: Int {
        min(Self.pageRows, self.candidates.count)
    }

    mutating func update(_ candidates: [CandidatePresentation], selectionIndex: Int?) {
        if selectionIndex == nil {
            self.showedRows = 0...(Self.pageRows - 1)
        }
        self.candidates = candidates
        self.currentSelectedRow = selectionIndex ?? -1
        self.isVisible = true
        self.updateSelection(to: selectionIndex ?? -1)
    }

    private mutating func updateSelection(to row: Int) {
        if row == -1 {
            return
        }
        self.currentSelectedRow = row
        if !self.showedRows.contains(row) {
            if row < self.showedRows.lowerBound {
                self.showedRows = row...(row + Self.pageRows - 1)
            } else {
                self.showedRows = (row - Self.pageRows + 1)...row
            }
        }
    }

    /// ページ単位で選択行を動かし、新しい選択行を返す
    mutating func selectCandidatePage(_ count: Int) -> Int? {
        guard !self.candidates.isEmpty else {
            return nil
        }
        let pageSize = self.numberOfVisibleRows
        let row = min(max(0, self.currentSelectedRow + count * pageSize), self.candidates.count - 1)
        guard row != self.currentSelectedRow else {
            return row
        }
        let firstRow = min(max(0, self.showedRows.lowerBound + count * pageSize), self.candidates.count - pageSize)
        self.showedRows = firstRow...(firstRow + pageSize - 1)
        self.updateSelection(to: row)
        return row
    }

    /// 表示中の `num` 番目 (1始まり) の候補の行
    func getNumberCandidate(num: Int) -> Int {
        self.showedRows.lowerBound + num - 1
    }

    mutating func hide() {
        self.candidates = []
        self.currentSelectedRow = -1
        self.showedRows = 0...(Self.pageRows - 1)
        self.isVisible = false
    }

    /// IBus に渡す1ページ分の内容。隠すときは nil
    var lookupTable: LookupTable? {
        guard self.isVisible, !self.candidates.isEmpty else {
            return nil
        }
        let lower = max(0, min(self.showedRows.lowerBound, self.candidates.count - 1))
        let upper = max(lower, min(self.showedRows.upperBound, self.candidates.count - 1))
        let rows = lower...upper
        let texts = rows.map { row in
            let presentation = self.candidates[row]
            if let annotation = presentation.displayContext.annotationText, !annotation.isEmpty {
                return "\(presentation.candidate.text)  \(annotation)"
            }
            return presentation.candidate.text
        }
        let labels = self.showCandidateIndex ? rows.map { "\($0 - lower + 1)" } : nil
        let cursor = rows.contains(self.currentSelectedRow) ? self.currentSelectedRow - lower : nil
        return LookupTable(candidates: texts, labels: labels, cursor: cursor)
    }
}
