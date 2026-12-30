import Foundation

/// 100% offline Persian text normalizer: inserts standard ZWNJ (نیم‌فاصله),
/// normalizes Arabic ي/ك to Persian ی/ک, and adds smart commas (،) & end punctuation (؟ / .).
enum PersianTextNormalizer {
    private static let zwnj = "\u{200C}"

    private static let nonJoinedAfterMi: Set<String> = [
        "است", "که", "و", "را", "به", "در", "از", "با", "یا", "تا", "برای", "هم", "این", "آن",
    ]

    private static let pluralSuffixes = [
        "هایشان", "هایتان", "هایمان", "هایی", "هایش", "هایم", "هایت", "هاش", "هام", "هات", "های", "ها",
    ]

    private static let comparativeSuffixes = ["ترین", "تری", "تر"]

    private static let postHeClitics = ["ایم", "اید", "اند", "ای", "ام", "ات", "اش"]

    private static let clauseConnectors: Set<String> = [
        "ولی", "اما", "چون", "البته", "بنابراین", "یعنی", "هرچند", "اگرچه", "بلکه",
    ]

    private static let questionWords: Set<String> = [
        "آیا", "چرا", "چطور", "چطوری", "چگونه", "کجا", "کجاست", "کی", "چقدر", "چند", "کدوم", "کدام", "چی", "چیه", "مگه", "مگر",
    ]

    private static let trailingPunct: Set<Character> = [".", "،", "؟", "?", "!", ":", "؛"]

    static func containsPersian(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x0600 && scalar.value <= 0x06FF {
                return true
            }
        }
        return false
    }

    static func joinWordsWithPauses(_ words: [TinyWord], smartPersian: Bool, isFinal: Bool) -> String {
        var out = ""
        var prevWord: TinyWord?

        for w in words {
            let t = w.text
            if t.isEmpty { continue }

            if smartPersian,
               let prev = prevWord,
               let pEnd = prev.end,
               let nStart = w.start,
               w.join != true,
               t != "\n", t != "\n\n",
               !out.isEmpty,
               !out.hasSuffix("\n"),
               let lastCh = out.last,
               !trailingPunct.contains(lastCh),
               containsPersian(prev.text) || containsPersian(t) {
                let gap = nStart - pEnd
                if gap >= 1.45 {
                    out += isClauseInterrogative(out) ? "؟" : "."
                } else if gap >= 0.55 {
                    out += "،"
                }
            }

            if w.join == true || out.isEmpty || t == "\n" || t == "\n\n" || out.hasSuffix("\n") {
                out += t
            } else {
                out += " " + t
            }
            prevWord = w
        }

        if smartPersian {
            return normalize(out, isFinal: isFinal)
        }
        return out
    }

    static func normalize(_ text: String, isFinal: Bool) -> String {
        guard containsPersian(text) else { return text }

        // 1. Arabic ي/ك -> Persian ی/ک
        var s = text
            .replacingOccurrences(of: "\u{064A}", with: "\u{06CC}")
            .replacingOccurrences(of: "\u{0643}", with: "\u{06A9}")

        // 2. Process line by line to preserve intentional newlines
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var outLines: [String] = []
        outLines.reserveCapacity(lines.count)

        for (lineIdx, line) in lines.enumerated() {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if tokens.isEmpty {
                outLines.append("")
                continue
            }

            var merged: [String] = []
            var i = 0
            while i < tokens.count {
                let cur = tokens[i]
                if (cur == "می" || cur == "نمی"), i + 1 < tokens.count {
                    let next = tokens[i + 1]
                    if containsPersian(next), !nonJoinedAfterMi.contains(next) {
                        merged.append(cur + zwnj + next)
                        i += 2
                        continue
                    }
                }

                if i + 1 < tokens.count {
                    let next = tokens[i + 1]
                    let cleanCur = cur.trimmingCharacters(in: .punctuationCharacters)
                    if containsPersian(cleanCur), !cur.hasSuffix(zwnj) {
                        if pluralSuffixes.contains(next) || comparativeSuffixes.contains(next) {
                            merged.append(cur + zwnj + next)
                            i += 2
                            continue
                        }
                        if cleanCur.hasSuffix("ه") && postHeClitics.contains(next) {
                            merged.append(cur + zwnj + next)
                            i += 2
                            continue
                        }
                    }
                }

                // Syntactic comma before clause connectors after >= 2 words
                if clauseConnectors.contains(cur), merged.count >= 2, let prev = merged.last,
                   let lastCh = prev.last, !trailingPunct.contains(lastCh) {
                    merged[merged.count - 1] = prev + "،"
                }

                merged.append(cur)
                i += 1
            }

            var rebuilt = merged.joined(separator: " ")
            // Clean spacing before punctuation
            for p in ["،", ".", "؟", "!", ":"] {
                rebuilt = rebuilt.replacingOccurrences(of: " \(p)", with: p)
            }

            if isFinal && lineIdx == lines.count - 1 && merged.count >= 3 {
                if let lastCh = rebuilt.last, !trailingPunct.contains(lastCh) {
                    rebuilt += isClauseInterrogative(rebuilt) ? "؟" : "."
                }
            }
            outLines.append(rebuilt)
        }

        s = outLines.joined(separator: "\n")
        return s
    }

    private static func isClauseInterrogative(_ text: String) -> Bool {
        let lastSentence = text.split(whereSeparator: { $0 == "." || $0 == "؟" || $0 == "\n" }).last.map(String.init) ?? text
        let words = lastSentence.split(whereSeparator: { $0 == " " || $0 == "،" }).map(String.init)
        for w in words {
            if questionWords.contains(w) { return true }
        }
        return false
    }
}
