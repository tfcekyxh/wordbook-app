import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: WordbookStore
    @State private var wordInput = ""
    @State private var reviewing: WordRecord?
    @State private var pickingTagsFor: WordRecord?
    @State private var exportURL: URL?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 12) {
                        if store.filteredWords.isEmpty {
                            EmptyStateView()
                                .padding(.top, 80)
                        } else {
                            ForEach(store.filteredWords) { record in
                                WordCard(
                                    record: record,
                                    onReview: { reviewing = $0 },
                                    onTags: { pickingTagsFor = $0 }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 110)
                }

                VStack(spacing: 8) {
                    if let status = store.status {
                        StatusToast(status: status)
                    }
                    composer
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle("单词本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        exportURL = store.makeBackupURL()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("exportBackupButton")
                    .accessibilityLabel("导出备份")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Text("\(store.words.count)")
                        .accessibilityIdentifier("wordCount")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color(uiColor: .systemGray6), in: Capsule())
                }
            }
            .searchable(text: $store.searchQuery, prompt: "搜索")
            .sheet(item: $reviewing) { record in
                ReviewSheet(record: record)
            }
            .sheet(item: $pickingTagsFor) { record in
                TagPickerSheet(record: record)
            }
            .sheet(isPresented: Binding(
                get: { exportURL != nil },
                set: { if !$0 { exportURL = nil } }
            )) {
                if let exportURL {
                    ShareSheet(items: [exportURL])
                }
            }
            .alert("数据错误", isPresented: Binding(
                get: { store.loadError != nil },
                set: { _ in }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(store.loadError ?? "")
            }
            .onAppear {
                let info = ProcessInfo.processInfo
                let seeded = info.environment["WORDBOOK_SCREENSHOT_SEED"] == "1"
                    || info.arguments.contains("-WordbookScreenshotSeed")
                guard seeded else { return }
                let sheet = info.environment["WORDBOOK_SCREENSHOT_SHEET"]
                    ?? info.arguments.first(where: { $0.hasPrefix("-WordbookScreenshotSheet=") })
                        .map { String($0.dropFirst("-WordbookScreenshotSheet=".count)) }
                switch sheet {
                case "tags": pickingTagsFor = store.words.first
                case "meaning": reviewing = store.words.first
                default: break
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("单词", text: $wordInput)
                .accessibilityIdentifier("wordInput")
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.done)
                .onSubmit(submit)

            Button(action: submit) {
                Image(systemName: "plus")
                    .font(.title3)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(white: 0.35))
            .accessibilityIdentifier("addWordButton")
            .accessibilityLabel("添加单词")
        }
    }

    private func submit() {
        let value = wordInput
        wordInput = ""
        guard let created = store.addWord(value) else { return }

        // 立即回填离线兜底，让卡片秒显释义；无兜底词则显示“翻译中”。
        let offline = TranslationService.offlineCandidate(for: created.word)
        if let offline {
            store.updateMeaning(
                id: created.id, meaning: offline, candidates: [offline], silent: true
            )
        } else {
            store.setTranslating(true, id: created.id)
        }

        Task {
            let results = await TranslationService.candidates(for: created.word)
            await MainActor.run {
                store.setTranslating(false, id: created.id)
                guard let current = store.words.first(where: { $0.id == created.id }) else { return }
                // 用户已手动改过释义则不覆盖；否则网络首个候选作为释义。
                let userEdited = !current.meaning.isEmpty && current.meaning != offline
                let nextMeaning = userEdited ? current.meaning : (results.first ?? current.meaning)
                let nextCandidates = results.isEmpty ? current.candidates : results
                store.updateMeaning(
                    id: created.id,
                    meaning: nextMeaning,
                    candidates: nextCandidates,
                    silent: true
                )
            }
        }
    }
}

private struct WordCard: View {
    @EnvironmentObject private var store: WordbookStore
    let record: WordRecord
    let onReview: (WordRecord) -> Void
    let onTags: (WordRecord) -> Void

    // nil = 跟随 store 的 record.meaning；非 nil = 用户正在编辑的草稿。
    @State private var meaningDraft: String?
    @FocusState private var meaningFocused: Bool
    @State private var showDelete = false

    init(
        record: WordRecord,
        onReview: @escaping (WordRecord) -> Void,
        onTags: @escaping (WordRecord) -> Void
    ) {
        self.record = record
        self.onReview = onReview
        self.onTags = onTags
    }

    private var meaningBinding: Binding<String> {
        Binding(
            get: { MeaningDisplay.display(draft: meaningDraft, stored: record.meaning) },
            set: { meaningDraft = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button { onTags(record) } label: {
                    Text(record.word)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wordText-\(record.id)")
                .accessibilityLabel("编辑 \(record.word) 标签")

                Spacer(minLength: 4)

                Text("#\(record.id)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)

                if record.candidates.count > 1 {
                    Button { onReview(record) } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("swapMeaning-\(record.id)")
                    .accessibilityLabel("替换 \(record.word) 的释义")
                }

                Button { showDelete = true } label: {
                    Image(systemName: "trash")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("deleteWord-\(record.id)")
                .accessibilityLabel("删除 \(record.word)")
            }

            if !record.tags.isEmpty {
                Button { onTags(record) } label: {
                    HStack(spacing: 6) {
                        ForEach(record.tags) { tag in
                            Text(tag.name)
                                .font(.caption)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color(uiColor: .systemGray6), in: Capsule())
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            ZStack(alignment: .leading) {
                TextField("释义", text: meaningBinding)
                    .accessibilityIdentifier("meaning-\(record.id)")
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled(true)
                    .focused($meaningFocused)
                    .onSubmit {
                        let value = MeaningDisplay.display(draft: meaningDraft, stored: record.meaning)
                        store.updateMeaning(id: record.id, meaning: value)
                        meaningDraft = nil
                    }
                    .onChange(of: record.meaning) { _ in
                        let discard = MeaningDisplay.shouldDiscardDraft(isFocused: meaningFocused)
                        if discard { meaningDraft = nil }
                    }
                    .accessibilityLabel("\(record.word) 的中文释义")

                if store.translatingIDs.contains(record.id)
                    && MeaningDisplay.display(draft: meaningDraft, stored: record.meaning).isEmpty {
                    Text("翻译中…")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("translating-\(record.id)")
                }
            }
            .onChange(of: store.translatingIDs.contains(record.id)) { translating in
                if !translating { meaningDraft = nil }
            }
        }
        .accessibilityIdentifier("wordCard-\(record.id)")
        .padding(14)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .confirmationDialog("删除 “\(record.word)”？", isPresented: $showDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                store.deleteWord(id: record.id)
            }
            Button("取消", role: .cancel) {}
        }
    }
}

private struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("A")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 64, height: 64)
                .background(Color(uiColor: .systemGray6), in: RoundedRectangle(cornerRadius: 14))
            Text("空")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct StatusToast: View {
    let status: WordbookStore.Status

    var body: some View {
        Text(status.text)
            .font(.footnote)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .transition(.opacity)
    }
}

private struct ReviewSheet: View {
    @EnvironmentObject private var store: WordbookStore
    @Environment(\.dismiss) private var dismiss
    let record: WordRecord
    @State private var custom: String

    init(record: WordRecord) {
        self.record = record
        _custom = State(initialValue: record.meaning)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("释义") {
                    ForEach(record.candidates, id: \.self) { candidate in
                        Button {
                            store.updateMeaning(id: record.id, meaning: candidate)
                            dismiss()
                        } label: {
                            Text(candidate)
                                .foregroundStyle(.primary)
                        }
                        .accessibilityIdentifier("candidate-\(candidate)")
                    }
                }

                Section("自定义") {
                    TextField("释义", text: $custom)
                        .accessibilityIdentifier("customMeaningInput")
                        .autocorrectionDisabled(true)
                    Button {
                        store.updateMeaning(id: record.id, meaning: custom)
                        dismiss()
                    } label: {
                        Label("保存", systemImage: "checkmark")
                    }
                    .accessibilityIdentifier("saveCustomMeaning")
                }
            }
            .navigationTitle("释义")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TagPickerSheet: View {
    @EnvironmentObject private var store: WordbookStore
    @Environment(\.dismiss) private var dismiss
    let record: WordRecord
    @State private var selected: Set<Int64> = []
    @State private var newTag = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    if store.tags.isEmpty {
                        Text("空")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.tags) { tag in
                            HStack(spacing: 10) {
                                Button {
                                    if selected.contains(tag.id) {
                                        selected.remove(tag.id)
                                    } else {
                                        selected.insert(tag.id)
                                    }
                                } label: {
                                    Image(systemName: selected.contains(tag.id)
                                          ? "checkmark.square.fill" : "square")
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("tagCheckbox-\(tag.name)")
                                .accessibilityLabel("选择 \(tag.name)")

                                Text(tag.name)
                                Spacer()

                                Button {
                                    store.setTagDefault(id: tag.id, isDefault: !tag.isDefault)
                                } label: {
                                    Image(systemName: tag.isDefault ? "star.fill" : "star")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(tag.isDefault ? Color(white: 0.35) : Color.secondary)
                                .accessibilityIdentifier("tagDefault-\(tag.name)")
                                .accessibilityLabel(tag.isDefault ? "取消默认" : "设为默认")
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("标签", text: $newTag)
                        .accessibilityIdentifier("newTagInput")
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled(true)
                        .onSubmit(createTag)

                    Button(action: createTag) {
                        Image(systemName: "plus")
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("addTagButton")
                    .accessibilityLabel("新建标签")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Button {
                    store.updateWordTags(id: record.id, tagIds: selected)
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(white: 0.35))
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .accessibilityIdentifier("saveWordTags")
                .accessibilityLabel("保存")
            }
            .navigationTitle("标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .onAppear { selected = Set(record.tags.map(\.id)) }
        }
        .presentationDetents([.medium, .large])
    }

    private func createTag() {
        let name = newTag
        newTag = ""
        store.createTag(name)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
