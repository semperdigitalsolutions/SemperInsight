import OSLog

enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.semperdigitalsolutions.SemperInsight"

    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let transcription = Logger(subsystem: subsystem, category: "transcription")
    static let ai = Logger(subsystem: subsystem, category: "ai")
    static let ui = Logger(subsystem: subsystem, category: "ui")
    static let general = Logger(subsystem: subsystem, category: "general")
}
