import Foundation

struct ResponseParser {
    /// Parse AI response text into a structured AIResponse
    static func parse(_ rawText: String) -> AIResponse {
        let lines = rawText
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        var topic = ""
        var talkingPoints: [String] = []
        var collectingPoints = false

        for line in lines {
            let uppercased = line.uppercased()

            // Look for topic/question markers
            if topic.isEmpty {
                if uppercased.hasPrefix("TOPIC:") || uppercased.hasPrefix("**TOPIC") {
                    topic = extractContent(from: line, prefix: "TOPIC")
                    collectingPoints = true
                    continue
                }
                if uppercased.hasPrefix("QUESTION:") || uppercased.hasPrefix("**QUESTION") {
                    topic = extractContent(from: line, prefix: "QUESTION")
                    collectingPoints = true
                    continue
                }
                if uppercased.hasPrefix("CURRENT TOPIC:") || uppercased.hasPrefix("**CURRENT TOPIC") {
                    topic = extractContent(from: line, prefix: "CURRENT TOPIC")
                    collectingPoints = true
                    continue
                }
            }

            // Look for talking points (numbered or bulleted)
            if let point = extractTalkingPoint(from: line) {
                talkingPoints.append(point)
                collectingPoints = true
                continue
            }

            // Skip headers like "TALKING POINTS:", "KEY POINTS:", etc.
            if uppercased.hasPrefix("TALKING POINTS") || uppercased.hasPrefix("KEY POINTS") ||
               uppercased.hasPrefix("SUGGESTED RESPONSE") || uppercased.hasPrefix("KEY INSIGHTS") {
                collectingPoints = true
                continue
            }

            // If we're collecting points and hit a non-empty, non-header line, it might be a continuation
            if collectingPoints && !line.isEmpty && !talkingPoints.isEmpty {
                // Append to the last talking point if it looks like a continuation
                if !line.hasPrefix("#") && !line.hasPrefix("*") && !line.hasPrefix("-") {
                    talkingPoints[talkingPoints.count - 1] += " " + line
                }
            }
        }

        // Fallback: if no structured format found
        if topic.isEmpty && talkingPoints.isEmpty {
            return parseFallback(rawText)
        }

        if topic.isEmpty {
            topic = "Discussion Point"
        }

        // Limit to 10 points
        let limitedPoints = Array(talkingPoints.prefix(10))

        return AIResponse(
            topic: cleanMarkdown(topic),
            talkingPoints: limitedPoints.map { cleanMarkdown($0) },
            timestamp: Date(),
            rawText: rawText
        )
    }

    // MARK: - Private Helpers

    private static func extractContent(from line: String, prefix: String) -> String {
        // Remove the prefix (case-insensitive), colons, bold markers
        var content = line
        if let range = content.range(of: prefix, options: .caseInsensitive) {
            content = String(content[range.upperBound...])
        }
        content = content.trimmingCharacters(in: CharacterSet(charactersIn: ":* "))
        return content
    }

    private static func extractTalkingPoint(from line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Numbered: "1.", "1)", "1:"
        let numberedPattern = /^(\d+)[.):\-]\s+(.+)/
        if let match = trimmed.firstMatch(of: numberedPattern) {
            return String(match.2).trimmingCharacters(in: .whitespaces)
        }

        // Bulleted: "- ", "* ", "• "
        let bulletPattern = /^[-*•]\s+(.+)/
        if let match = trimmed.firstMatch(of: bulletPattern) {
            return String(match.1).trimmingCharacters(in: .whitespaces)
        }

        return nil
    }

    private static func parseFallback(_ rawText: String) -> AIResponse {
        let sentences = rawText
            .split(separator: ".", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) + "." }
            .filter { $0.count > 5 }

        let topic = sentences.first ?? "Discussion Point"
        let points = Array(sentences.dropFirst().prefix(10))

        return AIResponse(
            topic: cleanMarkdown(topic),
            talkingPoints: points.isEmpty ? [cleanMarkdown(rawText)] : points.map { cleanMarkdown($0) },
            timestamp: Date(),
            rawText: rawText
        )
    }

    private static func cleanMarkdown(_ text: String) -> String {
        text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
