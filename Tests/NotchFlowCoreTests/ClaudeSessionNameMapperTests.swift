import XCTest
@testable import NotchFlowCore

final class ClaudeSessionNameMapperTests: XCTestCase {
    private func file(_ json: String) -> Data { Data(json.utf8) }

    func testNameIsKeyedBySessionId() {
        let names = ClaudeSessionNameMapper.names(fromFiles: [file(
            #"{"pid":45473,"sessionId":"a7a5-1","cwd":"/tmp","name":"notchflow","updatedAt":1785148872723}"#
        )])
        XCTAssertEqual(names, ["a7a5-1": "notchflow"])
    }

    func testEntriesWithoutAUsableNameAreSkipped() {
        let names = ClaudeSessionNameMapper.names(fromFiles: [
            file(#"{"sessionId":"no-name"}"#),
            file(#"{"sessionId":"empty","name":""}"#),
            file(#"{"sessionId":"blank","name":"   \n\t "}"#),
            file(#"{"name":"orphan-without-session-id"}"#),
            file(#"{"sessionId":123,"name":"wrong-type-session-id"}"#),
            file(#"{"sessionId":"numeric-name","name":42}"#)
        ])
        XCTAssertTrue(names.isEmpty, "a blank or absent name must add no label segment")
    }

    func testMalformedFilesAreIgnoredWithoutLosingTheGoodOnes() {
        let names = ClaudeSessionNameMapper.names(fromFiles: [
            file("not json at all"),
            file("[1,2,3]"),
            Data(),
            file(#"{"sessionId":"good","name":"leader"}"#)
        ])
        XCTAssertEqual(names, ["good": "leader"])
    }

    func testControlCharactersAreStrippedAndTrimmed() {
        let names = ClaudeSessionNameMapper.names(fromFiles: [file(
            "{\"sessionId\":\"s\",\"name\":\"  two\\nlines\u{07}  \"}"
        )])
        XCTAssertEqual(names["s"], "two lines")
    }

    func testOverLongNameIsBounded() {
        let long = String(repeating: "a", count: 200)
        let names = ClaudeSessionNameMapper.names(fromFiles: [file(
            #"{"sessionId":"s","name":"\#(long)"}"#
        )])
        let name = names["s"]
        XCTAssertEqual(name?.count, ClaudeSessionNameMapper.maxNameLength)
        XCTAssertEqual(name?.last, "…")
    }

    func testDuplicateSessionIdResolvesByUpdatedAt() {
        let stale = #"{"sessionId":"dup","name":"stale","startedAt":1,"updatedAt":100}"#
        let live = #"{"sessionId":"dup","name":"live","startedAt":2,"updatedAt":900}"#
        XCTAssertEqual(
            ClaudeSessionNameMapper.names(fromFiles: [file(stale), file(live)])["dup"],
            "live"
        )
        XCTAssertEqual(
            ClaudeSessionNameMapper.names(fromFiles: [file(live), file(stale)])["dup"],
            "live",
            "resolution must not depend on directory order"
        )
    }

    func testDuplicateSessionIdFallsBackToStartedAtWhenUpdatedAtIsMissing() {
        let older = #"{"sessionId":"dup","name":"older","startedAt":100}"#
        let newer = #"{"sessionId":"dup","name":"newer","startedAt":900}"#
        XCTAssertEqual(
            ClaudeSessionNameMapper.names(fromFiles: [file(newer), file(older)])["dup"],
            "newer"
        )
    }
}
