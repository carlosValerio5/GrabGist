import Foundation

/// Cleans model output so the clipboard gets only the text the user asked for.
public enum OutputSanitizer {
    public static func clean(_ text: String, mode: ExtractionMode) -> String {
        var output = removeThinking(text)
        output = output.trimmingCharacters(in: .whitespacesAndNewlines)
        output = removePreamble(output)
        output = unwrapFence(output, mode: mode)
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reasoning models (qwen3, deepseek) may emit `<think>...</think>` before the answer.
    /// Some templates open the block in the prompt, so only `</think>` shows up:
    /// then everything up to it is reasoning.
    static func removeThinking(_ text: String) -> String {
        let closed = text.replacingOccurrences(
            of: #"(?is)<think>.*?</think>"#,
            with: "",
            options: .regularExpression
        )
        if let end = closed.range(of: "</think>", options: [.backwards, .caseInsensitive]) {
            return String(closed[end.upperBound...])
        }
        return closed
    }

    /// Drops one chatty opening line such as "Here is the extracted text:".
    static func removePreamble(_ text: String) -> String {
        guard let newline = text.firstIndex(of: "\n") else { return text }
        let firstLine = text[..<newline].trimmingCharacters(in: .whitespaces)
        let pattern = #"(?i)^(sure|certainly|okay|ok)?[,!.\s]*(here('s| is| are)|below is|the (extracted|transcribed) text)\b.*:$"#
        guard firstLine.range(of: pattern, options: .regularExpression) != nil else { return text }
        return String(text[text.index(after: newline)...])
    }

    /// Removes a code fence that wraps the whole answer. In Markdown mode only a
    /// ```markdown / ```md wrapper is removed, since a code block can be the real content.
    static func unwrapFence(_ text: String, mode: ExtractionMode) -> String {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2,
              let first = lines.first?.trimmingCharacters(in: .whitespaces),
              let last = lines.last?.trimmingCharacters(in: .whitespaces),
              first.hasPrefix("```"), last == "```"
        else { return text }

        let inner = lines.dropFirst().dropLast()
        // Another fence inside means the outer ones are not a single wrapper.
        if inner.contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }) {
            return text
        }
        let language = first.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
        if mode == .markdown, !["markdown", "md"].contains(language) {
            return text
        }
        return inner.joined(separator: "\n")
    }
}
