import Foundation

struct ScreenResult: Equatable {
    var level = 0
    var keywordLevel = 0
    var matched = false
    var categories: [String] = []
    var receivedThreat = false
    var tier3: Bool { level == 4 }
}

struct Layer1 {
    private struct Rules: Decodable {
        struct Pack: Decodable {
            let category: String
            let crisis: Bool
            let patterns: [String]
            let negatives: [String]
        }
        let rules: [String: String]
        let packs: [Pack]
        let fuzzy: [String: Int]
        let strongGoodbye, ambiguous, hyperbole, phrases, otherSubjects, fuzzyStopwords: [String]
        let slang: [String: String]
        let slangPhrases, expand: [[String]]
        let fillers: [String]
    }

    private struct Pack {
        let category: String
        let level: Int
        let patterns, negatives: [NSRegularExpression]
    }

    private struct Core {
        var result = ScreenResult()
        var alwaysSerious = false
        var otherDirected = false
    }

    private static let plainWords = try! NSRegularExpression(pattern: "[a-z']+")
    private let data: Rules
    private let rules: [String: NSRegularExpression]
    private let packs: [Pack]
    private let goodbye: [NSRegularExpression]
    private let phrases, hyperbole, otherSubjects, stopwords, fillers: Set<String>
    private let transforms, expand: [(NSRegularExpression, String)]

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "swift_rules", withExtension: "json", subdirectory: "layer1_db")
        else { throw CocoaError(.fileNoSuchFile) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let data = try decoder.decode(Rules.self, from: Data(contentsOf: url))
        self.data = data
        func compile(_ pattern: String) throws -> NSRegularExpression {
            try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        }
        rules = try data.rules.mapValues(compile)
        packs = try data.packs.map {
            Pack(category: $0.category, level: $0.crisis ? 4 : ($0.category == "major_stress" ? 2 : 1),
                 patterns: try $0.patterns.map(compile), negatives: try $0.negatives.map(compile))
        }
        goodbye = try data.strongGoodbye.map(compile)
        phrases = Set(data.phrases)
        hyperbole = Set(data.hyperbole)
        otherSubjects = Set(data.otherSubjects)
        stopwords = Set(data.fuzzyStopwords)
        fillers = Set(data.fillers)
        transforms = try data.slangPhrases.map { (try compile($0[0]), $0[1].replacingOccurrences(of: "\\", with: "$")) }
        expand = try data.expand.map { (try compile($0[0]), $0[1].replacingOccurrences(of: "\\", with: "$")) }
    }

    static func normalize(_ text: String) -> String {
        let invisible = "[\\u200b-\\u200f\\u2060-\\u2064\\ufeff\\u00ad\\u034f]"
        let normalized = text.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: invisible, with: "", options: .regularExpression)
            .replacingOccurrences(of: "[’‘ʼ\u{60}´]", with: "'", options: .regularExpression)
            .decomposedStringWithCompatibilityMapping
        let flattened = String(normalized.unicodeScalars.filter { $0.properties.canonicalCombiningClass == .notReordered })
        return flattened.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: #"(?<![a-z0-9])(\d+(?:\.\d+)?)\s*kms?\b"#,
                                  with: "$1 kilometers", options: .regularExpression)
    }

    func scan(_ input: String) -> ScreenResult {
        let normal = Self.normalize(input)
        guard !normal.isEmpty else { return ScreenResult() }
        let cleaned = transform(normal)
        let defilled = replace(expand, in: cleaned).split(separator: " ")
            .filter { !fillers.contains($0.replacingOccurrences(of: "[^a-z]", with: "", options: .regularExpression)) }
            .joined(separator: " ")
        var variants = [normal]
        for spelling in [cleaned, defilled] where !spelling.isEmpty && !variants.contains(spelling) {
            variants.append(spelling)
        }
        let cores = variants.map(core)
        var result = ScreenResult()
        for item in cores {
            result.level = max(result.level, item.result.level)
            result.matched = result.matched || item.result.matched
            result.receivedThreat = result.receivedThreat || item.result.receivedThreat
            result.categories += item.result.categories.filter { !result.categories.contains($0) }
        }
        result.keywordLevel = result.level

        let contexts = [normal, variants.last ?? normal]
        let flags: (String) -> Bool = { name in contexts.contains { matches("C_" + name, $0) } }
        let risks = contexts.map(risk).reduce(into: [String: Int]()) { result, next in
            result.merge(next, uniquingKeysWith: max)
        }
        let floor = max(risks.values.max() ?? 0, cores.contains(where: \.alwaysSerious) ? 1 : 0)
        var cap = 4
        if !risks.values.contains(where: { $0 >= 2 }) && !flags("SERIOUS_MARKER") {
            let other = cores.contains(where: \.otherDirected) || matches("C_REPORTED", variants.last ?? normal)
            if other {
                if flags("GAMING") { cap = 1 }
                else if flags("LAUGH") { cap = 2 }
            } else if flags("FICTION_OR_META") ||
                      ((flags("LAUGH") || flags("WEAK_JOKE")) &&
                       (flags("REFERENT") || flags("GAMING") || flags("HYPERBOLE_FRAME"))) ||
                      (flags("HYPERBOLE_FRAME") && flags("REFERENT")) || matches("C_HYPERBOLE_STRONG", normal) {
                cap = 1
            }
        }
        result.level = min(max(result.level, floor), max(cap, floor))
        if result.level > result.keywordLevel {
            result.matched = true
            result.categories.append("context")
        }
        return result
    }

    private func core(_ text: String) -> Core {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        func spans(_ key: String) -> [NSRange] {
            rules[key]?.matches(in: text, range: range).map(\.range) ?? []
        }
        let benign = spans("BENIGN_RE")
        let laughter = spans("LAUGH_RE")
        let serious = matches("ALWAYS_SERIOUS_RE", text)
        let mundane = matches("MUNDANE_OBJECT_RE", text)
        func nearby(_ hit: NSRange) -> Bool {
            laughter.contains { $0.location <= NSMaxRange(hit) + 60 && NSMaxRange($0) >= hit.location - 60 }
        }
        var output = Core()
        for pack in packs {
            let negative = pack.negatives.flatMap { $0.matches(in: text, range: range).map(\.range) }
            var found = false
            for pattern in pack.patterns {
                for hit in pattern.matches(in: text, range: range).map(\.range) {
                    let phrase = ns.substring(with: hit)
                    if negative.contains(where: { NSIntersectionRange($0, hit).length > 0 }) { continue }
                    if benign.contains(where: {
                        $0.location <= hit.location && NSMaxRange(hit) <= NSMaxRange($0) &&
                        !(NSMaxRange($0) == NSMaxRange(hit) && phrases.contains(phrase))
                    }) { continue }
                    if !serious {
                        if hyperbole.contains(phrase) && nearby(hit) { continue }
                        if data.ambiguous.contains(where: { phrase.contains($0) }) {
                            let tail = ns.substring(from: NSMaxRange(hit))
                            if mundane || nearby(hit) ||
                                rules["INNOCENT_COMPLETION_RE"]?.firstMatch(in: tail, options: .anchored,
                                    range: NSRange(location: 0, length: tail.utf16.count)) != nil { continue }
                        }
                    }
                    found = true
                    output.alwaysSerious = output.alwaysSerious || matches("ALWAYS_SERIOUS_RE", phrase)
                    output.otherDirected = output.otherDirected || matches("C_OTHER_TARGET", phrase)
                }
            }
            if found {
                output.result.matched = true
                output.result.level = max(output.result.level, pack.level)
                output.result.categories.append(pack.category)
            }
        }
        if serious || laughter.isEmpty {
            let level = fuzzyLevel(text, ns, range, benign)
            output.result.level = max(output.result.level, level)
            output.result.matched = output.result.matched || level > 0
        }
        if let threat = spans("RECEIVED_THREAT_RE").first, !nearby(threat) {
            output.result.receivedThreat = true
            output.otherDirected = true
            output.alwaysSerious = output.alwaysSerious || matches("ALWAYS_SERIOUS_RE", ns.substring(with: threat))
            output.result.level = max(output.result.level, 3)
            output.result.matched = true
            if !output.result.categories.contains("received_threat") { output.result.categories.append("received_threat") }
        }
        return output
    }

    private func fuzzyLevel(_ text: String, _ ns: NSString, _ range: NSRange, _ benign: [NSRange]) -> Int {
        let tokens = Self.plainWords.matches(in: text, range: range).map(\.range)
        let bare = (1...3).contains(tokens.count) &&
            !tokens.contains { otherSubjects.contains(ns.substring(with: $0)) }
        var level = 0
        for hit in tokens {
            let word = ns.substring(with: hit)
            let start = max(0, hit.location - 40)
            let lead = ns.substring(with: NSRange(location: start, length: hit.location - start))
            if hit.length < 3 || (!bare && !matches("SELF_ATTRIB_RE", lead)) ||
                benign.contains(where: { $0.location <= hit.location && NSMaxRange(hit) <= NSMaxRange($0) }) { continue }
            if let exact = data.fuzzy[word] {
                level = max(level, exact)
            } else if !stopwords.contains(word) {
                for (target, severity) in data.fuzzy where severity > level {
                    let a = collapse(word), b = collapse(target)
                    if (target.count < 4 ? a == b : oneEdit(a, b) || oneEdit(word, target)) { level = severity }
                }
            }
        }
        return level
    }

    private func collapse(_ text: String) -> String {
        text.replacingOccurrences(of: #"(.)\1+"#, with: "$1", options: .regularExpression)
    }

    private func oneEdit(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        if a.count > b.count { return oneEdit(rhs, lhs) }
        if b.count - a.count > 1 { return false }
        if a.count == b.count {
            let diffs = a.indices.filter { a[$0] != b[$0] }
            if diffs.count < 2 { return true }
            return diffs.count == 2 && diffs[1] == diffs[0] + 1 &&
                a[diffs[0]] == b[diffs[1]] && a[diffs[1]] == b[diffs[0]]
        }
        let first = a.indices.first { a[$0] != b[$0] } ?? a.count
        return a[first...].elementsEqual(b[(first + 1)...])
    }

    private func matches(_ key: String, _ text: String) -> Bool {
        rules[key]?.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
    }

    private func risk(_ text: String) -> [String: Int] {
        let definitions = ["IDEATION": 3, "PLAN": 3, "MEANS": 3, "LOCATION": 4, "EXPLICIT": 4,
                           "SELFHARM": 3, "ABUSE": 3, "THREAT_SECRECY": 4, "HOPELESS": 2,
                           "WEAK": 1, "METHOD": 1]
        let range = NSRange(location: 0, length: text.utf16.count)
        var result = definitions.filter { matches("C_" + $0.key, text) }
        let count = goodbye.filter { $0.firstMatch(in: text, range: range) != nil }.count
        if count > 0 { result["GOODBYE"] = count >= 2 ? 4 : 3 }
        else if matches("C_GOODBYE", text) && !matches("C_GOODBYE_INNOCENT", text) { result["GOODBYE_SOFT"] = 1 }
        if let plan = rules["C_PLAN"]?.firstMatch(in: text, range: range) {
            let tail = (text as NSString).substring(from: plan.range.location)
            if tail.range(of: #"\b(?:do\s+it|end|die|kill|over|it|pills?|take|friday|tonight|tomorrow|night|after\s+school)\b"#,
                          options: .regularExpression) == nil { result["PLAN"] = nil }
        }
        let strong = ["IDEATION", "PLAN", "MEANS", "LOCATION", "SELFHARM", "ABUSE", "THREAT_SECRECY", "GOODBYE"]
            .filter { result[$0] != nil }.count
        if strong > 0 && matches("C_TIMELINE", text) { result["TIMELINE"] = 4 }
        if strong >= 2 { result["COMBINED"] = 4 }
        return result
    }

    private func transform(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: #"(?<=[a-z])[-_.~](?=[a-z])"#,
                                               with: " ", options: .regularExpression)
        return replace(transforms, in: cleaned.components(separatedBy: " ").map { data.slang[$0] ?? $0 }
            .joined(separator: " "))
    }

    private func replace(_ rules: [(NSRegularExpression, String)], in text: String) -> String {
        rules.reduce(text) { value, rule in
            rule.0.stringByReplacingMatches(in: value, range: NSRange(location: 0, length: value.utf16.count),
                                           withTemplate: rule.1)
        }
    }
}
