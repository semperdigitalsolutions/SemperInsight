import Foundation

enum SessionState: String {
    case idle
    case listening
    case transcribing
    case analyzing
    case streaming

    var statusText: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening..."
        case .transcribing: "Transcribing..."
        case .analyzing: "Analyzing..."
        case .streaming: "AI is responding..."
        }
    }

    var iconName: String {
        switch self {
        case .idle: "mic"
        case .listening: "mic.fill"
        case .transcribing: "mic.fill"
        case .analyzing: "brain.head.profile"
        case .streaming: "brain.head.profile"
        }
    }

    var isActive: Bool {
        self != .idle
    }
}
