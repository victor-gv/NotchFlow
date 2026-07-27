import XCTest
@testable import NotchFlowCore

final class SessionLabelTests: XCTestCase {
    private func session(cwd: String? = nil, prompt: String? = nil) -> AgentSession {
        AgentSession(id: "s", agent: .claude, cwd: cwd, prompt: prompt)
    }

    func testProjectHeadlineAndNameJoinIntoThreeSegments() {
        let label = SessionLabel.titleLine(
            session: session(cwd: "/Users/toni/Developer/fluxput-app", prompt: "leader\nmore"),
            name: "notchflow"
        )
        XCTAssertEqual(label, "fluxput-app · leader · notchflow")
    }

    func testNameIsAppendedEvenWithoutAHeadline() {
        let label = SessionLabel.titleLine(
            session: session(cwd: "/Users/toni/Developer/fluxput-app"),
            name: "notchflow"
        )
        XCTAssertEqual(label, "fluxput-app · notchflow")
    }

    func testLabelIsUnchangedWhenNoNameResolves() {
        let unnamed = session(cwd: "/tmp/repo", prompt: "leader")
        XCTAssertEqual(SessionLabel.titleLine(session: unnamed), "repo · leader")
        XCTAssertEqual(SessionLabel.titleLine(session: unnamed, name: "   "), "repo · leader")
    }

    func testAgentNameStandsInForAMissingCwd() {
        XCTAssertEqual(SessionLabel.titleLine(session: session()), AgentKind.claude.displayName)
    }

    func testEmptyHeadlineAddsNoSeparator() {
        XCTAssertEqual(
            SessionLabel.titleLine(session: session(cwd: "/tmp/repo", prompt: ""), name: "run"),
            "repo · run"
        )
    }
}
