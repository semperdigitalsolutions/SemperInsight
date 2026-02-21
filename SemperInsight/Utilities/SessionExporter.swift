import AppKit
import UniformTypeIdentifiers

struct SessionExporter {
    /// Export session as Markdown string
    static func exportAsMarkdown(
        transcript: String,
        responses: [AIResponse],
        sessionDate: Date,
        sessionType: SessionType = .interview,
        preSessionContext: String = ""
    ) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let dateString = formatter.string(from: sessionDate)

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"

        var md = "# \(sessionType.exportTitle) \u{2014} \(dateString)\n\n"

        // Pre-session context (if provided)
        let trimmedContext = preSessionContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            md += "## Background Context\n\n"
            md += trimmedContext + "\n\n"
        }

        // Transcript section
        md += "## Transcript\n\n"
        if transcript.isEmpty {
            md += "_No transcript recorded._\n\n"
        } else {
            md += transcript.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n"
        }

        // AI Responses section — heading varies by session type
        switch sessionType {
        case .meeting:
            md += "## Meeting Notes & Insights\n\n"
        case .phoneCall:
            md += "## Call Notes\n\n"
        case .interview:
            md += "## AI Coaching Responses\n\n"
        case .general:
            md += "## AI Responses\n\n"
        }

        if responses.isEmpty {
            md += "_No AI responses generated._\n\n"
        } else {
            for (index, response) in responses.enumerated() {
                let timestamp = timeFormatter.string(from: response.timestamp)
                md += "### Response \(index + 1) [\(timestamp)]\n\n"
                md += "**Topic:** \(response.topic)\n\n"
                for (i, point) in response.talkingPoints.enumerated() {
                    md += "\(i + 1). \(point)\n"
                }
                md += "\n---\n\n"
            }
        }

        return md
    }

    /// Auto-save session to the configured directory
    static func autoSave(
        transcript: String,
        responses: [AIResponse],
        sessionDate: Date,
        directory: String,
        sessionType: SessionType = .interview,
        preSessionContext: String = ""
    ) {
        let expandedPath = NSString(string: directory).expandingTildeInPath
        let dirURL = URL(fileURLWithPath: expandedPath)

        // Ensure directory exists
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let filename = "\(formatter.string(from: sessionDate))_\(sessionType.rawValue)_session.md"

        let fileURL = dirURL.appendingPathComponent(filename)
        let markdown = exportAsMarkdown(
            transcript: transcript,
            responses: responses,
            sessionDate: sessionDate,
            sessionType: sessionType,
            preSessionContext: preSessionContext
        )

        try? markdown.write(to: fileURL, atomically: true, encoding: .utf8)
        Log.general.info("Session auto-saved to \(fileURL.path)")
    }

    /// Export as Markdown and let user choose save location
    @MainActor
    static func exportWithSavePanel(
        transcript: String,
        responses: [AIResponse],
        sessionDate: Date,
        sessionType: SessionType = .interview,
        preSessionContext: String = ""
    ) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.plainText]
        panel.nameFieldStringValue = "\(sessionType.exportTitle.replacingOccurrences(of: " ", with: "_")).md"
        panel.title = "Export \(sessionType.sessionLabel)"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let markdown = exportAsMarkdown(
            transcript: transcript,
            responses: responses,
            sessionDate: sessionDate,
            sessionType: sessionType,
            preSessionContext: preSessionContext
        )
        try? markdown.write(to: url, atomically: true, encoding: .utf8)
    }
}
