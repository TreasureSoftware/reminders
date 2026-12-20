import Testing

struct RedactedFailures: TestTrait, SuiteTrait, TestScoping {
	var isRecursive: Bool { true }

	func provideScope(
		for test: Test,
		testCase: Test.Case?,
		performing function: @concurrent @Sendable () async throws -> Void
	) async throws {
		let withhold: IssueHandlingTrait = .compactMapIssues { issue in
			let cause = issue.error.map { " \(type(of: $0))" } ?? ""
			Issue.record("details withheld\(cause)", sourceLocation: issue.sourceLocation ?? #_sourceLocation)
			return nil
		}
		try await withhold.provideScope(for: test, testCase: testCase) {
			do {
				try await function()
			} catch is ExpectationFailedError {
			} catch {
				Issue.record(error)
			}
		}
	}
}

extension Trait where Self == RedactedFailures {
	static var redactedFailures: Self { Self() }
}
