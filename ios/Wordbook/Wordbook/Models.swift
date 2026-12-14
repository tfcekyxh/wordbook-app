import Foundation

struct TagRecord: Identifiable, Equatable, Hashable {
    let id: Int64
    var name: String
    var isDefault: Bool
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
