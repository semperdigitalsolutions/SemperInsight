import XCTest
@testable import SemperInsight

final class SSEParserTests: XCTestCase {

    /// Helper: create a URLSession.AsyncBytes from raw string data via a local data URL.
    private func makeBytes(from rawSSE: String) async throws -> URLSession.AsyncBytes {
        let data = Data(rawSSE.utf8)
        let url = URL(string: "data:text/event-stream;base64,\(data.base64EncodedString())")!
        let (bytes, _) = try await URLSession.shared.bytes(from: url)
        return bytes
    }

    func testParsesBasicEvent() async throws {
        let raw = "data: {\"content\":\"hello\"}\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].data, "{\"content\":\"hello\"}")
        XCTAssertNil(events[0].event)
    }

    func testParsesEventType() async throws {
        let raw = "event: content_block_delta\ndata: {\"text\":\"hi\"}\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].event, "content_block_delta")
        XCTAssertEqual(events[0].data, "{\"text\":\"hi\"}")
    }

    func testDoneTerminatesStream() async throws {
        let raw = "data: {\"token\":\"a\"}\n\ndata: [DONE]\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1, "Should only yield the event before [DONE]")
        XCTAssertEqual(events[0].data, "{\"token\":\"a\"}")
    }

    func testMultipleConsecutiveEvents() async throws {
        let raw = "data: first\n\ndata: second\n\ndata: third\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(events[0].data, "first")
        XCTAssertEqual(events[1].data, "second")
        XCTAssertEqual(events[2].data, "third")
    }

    func testIgnoresSSEComments() async throws {
        let raw = ": this is a comment\ndata: real-data\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].data, "real-data")
    }

    func testStreamEndFlushesRemainingData() async throws {
        // No trailing blank line — stream ends mid-event
        let raw = "data: unflushed"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1, "Should flush remaining data when stream ends")
        XCTAssertEqual(events[0].data, "unflushed")
    }

    func testMultiLineDataConcatenatesWithNewline() async throws {
        let raw = "data: line1\ndata: line2\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].data, "line1\nline2", "Multi-line data fields should be joined with newline")
    }

    func testConsecutiveJSONDataLinesSplitIntoSeparateEvents() async throws {
        // MiniMax sends multiple JSON objects as consecutive data: lines without blank line separators
        let raw = "data: {\"id\":\"1\",\"content\":\"hello\"}\ndata: {\"id\":\"2\",\"content\":\"world\"}\n\n"
        let bytes = try await makeBytes(from: raw)

        var events: [SSEParser.SSEEvent] = []
        for try await event in SSEParser.events(from: bytes) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 2, "Consecutive JSON data: lines should yield separate events")
        XCTAssertEqual(events[0].data, "{\"id\":\"1\",\"content\":\"hello\"}")
        XCTAssertEqual(events[1].data, "{\"id\":\"2\",\"content\":\"world\"}")
    }
}
