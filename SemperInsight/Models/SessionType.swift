import Foundation

enum SessionType: String, CaseIterable, Codable, Identifiable {
    case interview = "interview"
    case phoneCall = "phone-call"
    case meeting = "meeting"
    case general = "general"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .interview: "Interview"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting"
        case .general: "General"
        }
    }

    var iconName: String {
        switch self {
        case .interview: "person.2.fill"
        case .phoneCall: "phone.fill"
        case .meeting: "rectangle.3.group.bubble.fill"
        case .general: "sparkles"
        }
    }

    var defaultPromptId: String {
        switch self {
        case .interview: "expert-coach"
        case .phoneCall: "phone-assistant"
        case .meeting: "meeting-assistant"
        case .general: "general-assistant"
        }
    }

    var sessionLabel: String {
        switch self {
        case .interview: "Interview Session"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting"
        case .general: "Session"
        }
    }

    var exportTitle: String {
        switch self {
        case .interview: "Interview Session"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting Notes"
        case .general: "Session"
        }
    }
}
