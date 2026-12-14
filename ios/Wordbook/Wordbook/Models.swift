import Foundation

struct TagRecord: Identifiable, Equatable, Hashable {
    let id: Int64
    var name: String
    var isDefault: Bool
}

/// 释义输入框的显示/同步策略。
/// 把「正在编辑的草稿」和「store 中的值」分开，避免候选切换等外部更新被本地 state 吞掉。
enum MeaningDisplay {
    /// draft 非 nil 表示用户正在编辑，草稿优先；否则显示 store 中的值。
    static func display(draft: String?, stored: String) -> String {
        draft ?? stored
    }

    /// store 中的释义变化后是否丢弃本地草稿。
    /// 输入框获得焦点（用户正在输入）时保留草稿；否则丢弃，让新值显示出来。
    static func shouldDiscardDraft(isFocused: Bool) -> Bool {
        !isFocused
    }
}

struct WordRecord: Identifiable, Equatable {
    let id: Int64
    var word: String
    var meaning: String
    var createdAt: String
    var tags: [TagRecord]
    var candidates: [String]
    var isLoading: Bool

    init(
        id: Int64,
        word: String,
        meaning: String = "",
        createdAt: String = "",
        tags: [TagRecord] = [],
        candidates: [String] = [],
        isLoading: Bool = false
    ) {
        self.id = id
        self.word = word
        self.meaning = meaning
        self.createdAt = createdAt
        self.tags = tags
        self.candidates = candidates
        self.isLoading = isLoading
    }
}
