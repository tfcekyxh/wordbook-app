import Foundation

// Host-side E2E harness. Compiles the real Store/SQLite sources with swiftc
// and exercises the same data flows the iOS UI drives, without Xcode.
// Usage: see scripts/run-store-e2e.sh

struct Check {
    static var passed = 0
    static var failed = 0

    static func equal<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
        if actual == expected {
            passed += 1
            print("PASS  \(label)")
        } else {
            failed += 1
            print("FAIL  \(label): got \(actual), expected \(expected)")
        }
    }

    static func ok(_ condition: Bool, _ label: String) {
        equal(condition, true, label)
    }
}

func runStoreE2E() async {
    let directory = NSTemporaryDirectory() + "wordbook-e2e-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let dbPath = (directory as NSString).appendingPathComponent("wordbook.db")

    do {
        let store = try await MainActor.run { () throws -> WordbookStore in
            try WordbookStore(dbPath: dbPath)
        }

        await MainActor.run {
            Check.equal(store.words.count, 0, "冷启动为空")
        }

        // Add + async-style meaning fill with candidates.
        let first = await MainActor.run { store.addWord("apple") }
        Check.ok(first != nil, "新增单词成功")
        await MainActor.run {
            store.updateMeaning(id: 1, meaning: "苹果", candidates: ["苹果", "苹果果", "Apple fruit"], silent: true)
            Check.equal(store.words.count, 1, "新增后列表计数")
            Check.equal(store.words[0].candidates.count, 3, "候选释义已持久化")
            Check.equal(store.words[0].meaning, "苹果", "默认使用首个候选")
        }

        // Duplicate is case-insensitive.
        _ = await MainActor.run { store.addWord("Apple") }
        await MainActor.run {
            Check.equal(store.words.count, 1, "重复单词（忽略大小写）被拒绝")
        }

        // Candidate switch persists.
        await MainActor.run {
            store.updateMeaning(id: 1, meaning: "苹果果")
            Check.equal(store.words[0].meaning, "苹果果", "切换候选后释义更新")
        }

        // Tag creation, default flag, auto assignment.
        await MainActor.run {
            store.createTag("考研")
            Check.equal(store.tags.count, 1, "标签创建")
            store.createTag("考研")
            Check.equal(store.tags.count, 1, "重复标签被拒绝")
            store.setTagDefault(id: 1, isDefault: true)
            Check.equal(store.tags[0].isDefault, true, "默认标签切换")
        }

        _ = await MainActor.run { store.addWord("book") }
        await MainActor.run {
            Check.equal(store.words.count, 2, "第二个单词添加")
            Check.equal(store.words[1].tags.count, 1, "默认标签自动套用")
            Check.equal(store.words[1].tags[0].name, "考研", "自动套用标签名正确")
        }

        // Tag assignment via set semantics.
        await MainActor.run {
            store.updateWordTags(id: 1, tagIds: [1])
            Check.equal(store.words[0].tags.count, 1, "单词标签分配")
            store.updateWordTags(id: 1, tagIds: [])
            Check.equal(store.words[0].tags.count, 0, "取消单词标签")
        }

        // Search filters by word / meaning / tag.
        await MainActor.run {
            store.searchQuery = "book"
            Check.equal(store.filteredWords.count, 1, "按单词搜索")
            Check.equal(store.filteredWords[0].word, "book", "搜索结果正确")
            store.searchQuery = "苹果果"
            Check.equal(store.filteredWords.count, 1, "按释义搜索")
            store.searchQuery = "考研"
            Check.equal(store.filteredWords.count, 1, "按标签搜索")
            store.searchQuery = "nothing"
            Check.equal(store.filteredWords.count, 0, "无匹配返回空")
            store.searchQuery = ""
        }

        // Backup snapshot is created.
        let backup = await MainActor.run { store.makeBackupURL() }
        Check.ok(backup != nil, "VACUUM INTO 备份生成")
        if let backup {
            Check.ok(FileManager.default.fileExists(atPath: backup.path), "备份文件存在")
        }

        // Relaunch: persistence across store instances.
        let reopened = try await MainActor.run { () throws -> WordbookStore in
            try WordbookStore(dbPath: dbPath)
        }
        await MainActor.run {
            Check.equal(reopened.words.count, 2, "冷重启后单词保留")
            Check.equal(reopened.words[0].meaning, "苹果果", "冷重启后释义保留")
            Check.equal(reopened.tags.count, 1, "冷重启后标签保留")
        }

        // Meaning field sync policy (regression: candidate switch must not be swallowed by local draft).
        Check.equal(
            MeaningDisplay.display(draft: nil, stored: "苹果果"),
            "苹果果",
            "无草稿时输入框显示 store 新值（候选切换后可见）"
        )
        Check.equal(
            MeaningDisplay.display(draft: "用户草稿", stored: "苹果果"),
            "用户草稿",
            "编辑中草稿优先"
        )
        Check.equal(MeaningDisplay.shouldDiscardDraft(isFocused: false), true, "非编辑态外部更新丢弃草稿")
        Check.equal(MeaningDisplay.shouldDiscardDraft(isFocused: true), false, "编辑态外部更新保留草稿")

        // Candidate tap must save immediately: selecting a candidate writes meaning to DB.
        await MainActor.run {
            store.updateMeaning(id: 1, meaning: "Apple fruit")
            Check.equal(store.words[0].meaning, "Apple fruit", "选中候选后立即更新内存释义")
            Check.equal(store.words[0].candidates.count, 3, "选中候选后候选列表保留")
        }
        let reloadedAfterTap = try await MainActor.run { () throws -> WordbookStore in
            try WordbookStore(dbPath: dbPath)
        }
        await MainActor.run {
            Check.equal(reloadedAfterTap.words[0].meaning, "Apple fruit", "选中候选后释义已落库（冷启动可读）")
            Check.equal(reloadedAfterTap.words[0].candidates.count, 3, "冷启动后候选列表仍在")
        }

        // Delete + cascade.
        await MainActor.run {
            store.deleteWord(id: 1)
            Check.equal(store.words.count, 1, "删除单词")
            Check.equal(store.words[0].word, "book", "剩余记录正确")
        }

        try? FileManager.default.removeItem(atPath: directory)
    } catch {
        Check.failed += 1
        print("FAIL  初始化失败: \(error)")
    }
}

@main
struct StoreE2E {
    static func main() async {
        await runStoreE2E()
        print("---")
        print("E2E result: \(Check.passed) passed, \(Check.failed) failed")
        exit(Check.failed == 0 ? 0 : 1)
    }
}
