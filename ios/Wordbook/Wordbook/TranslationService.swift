import Foundation

enum TranslationService {
    private struct MyMemoryResponse: Decodable {
        struct ResponseData: Decodable {
            let translatedText: String?
        }

        struct Match: Decodable {
            let translation: String?
            let quality: Double?

            enum CodingKeys: String, CodingKey {
                case translation, quality
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                translation = try container.decodeIfPresent(String.self, forKey: .translation)
                if let number = try? container.decodeIfPresent(Double.self, forKey: .quality) {
                    quality = number
                } else if let text = try? container.decodeIfPresent(String.self, forKey: .quality) {
                    quality = Double(text)
                } else {
                    quality = nil
                }
            }
        }

        let responseData: ResponseData?
        let matches: [Match]?
    }

    // Same offline fallback as server.js: works when MyMemory is unreachable.
    private static let fallbackDictionary: [String: String] = [
        "apple": "苹果",
        "book": "书",
        "hello": "你好",
        "world": "世界",
        "computer": "计算机",
        "test": "测试",
        "word": "单词",
        "translation": "翻译",
        "language": "语言",
        "meaning": "含义",
        "study": "学习",
        "learn": "学习",
        "good": "好的",
        "morning": "早晨",
    ]

    /// 同步返回离线兜底候选，供新增单词时立即回填（不等网络）。
    static func offlineCandidate(for word: String) -> String? {
        if let fixture = ProcessInfo.processInfo.environment["WORDBOOK_TEST_CANDIDATES"] {
            return fixture
                .split(separator: "|")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
        }
        return fallbackDictionary[word.lowercased()]
    }

    static func candidates(for word: String) async -> [String] {
        // E2E only: deterministic candidates injected via launch environment.
        if let fixture = ProcessInfo.processInfo.environment["WORDBOOK_TEST_CANDIDATES"] {
            return fixture
                .split(separator: "|")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        let normalized = word.lowercased()
        var candidates: [String] = []
        var seen = Set<String>()

        func add(_ value: String?) {
            guard let value else { return }
            let text = decodeEntities(value)
            guard !text.isEmpty,
                  !text.contains("\u{FFFD}"),
                  text.lowercased() != normalized else { return }
            let key = text.lowercased()
            guard !seen.contains(key) else { return }
            seen.insert(key)
            candidates.append(text)
        }

        add(fallbackDictionary[normalized])

        let escaped = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let urlString = "https://api.mymemory.translated.net/get?q=\(escaped)&langpair=en%7Czh-CN"
        guard let url = URL(string: urlString) else { return Array(candidates.prefix(6)) }

        var request = URLRequest(url: url)
        request.timeoutInterval = 4

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
                return Array(candidates.prefix(6))
            }
            let decoded = try JSONDecoder().decode(MyMemoryResponse.self, from: data)
            add(decoded.responseData?.translatedText)
            let sorted = (decoded.matches ?? []).sorted {
                ($0.quality ?? 0) > ($1.quality ?? 0)
            }
            sorted.forEach { add($0.translation) }
        } catch {
            // Offline fallback candidates are still returned.
        }

        return Array(candidates.prefix(6))
    }

    private static func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
