import Testing
import os

private let sentinel = "synthetic-sentinel"

private struct SentinelError: Error {
	let text = sentinel
}

struct RedactedFailuresTests {
	enum Failure: CaseIterable {
		case expectation, comment, requirement, thrownError, recordedError

		func raise() throws {
			switch self {
			case .expectation:
				#expect(sentinel.isEmpty)
			case .comment:
				#expect(Bool(false), "\(sentinel)")
			case .requirement:
				_ = try #require(Int(sentinel), "\(sentinel)")
			case .thrownError:
				throw SentinelError()
			case .recordedError:
				Issue.record(SentinelError(), "\(sentinel)")
			}
		}
	}

	@Test(arguments: Failure.allCases)
	func aFailureIsReportedWithNoValue(_ failure: Failure) async throws {
		let reports = OSAllocatedUnfairLock(initialState: [String]())
		let collector: IssueHandlingTrait = .compactMapIssues { issue in
			reports.withLock { $0.append(String(reflecting: issue)) }
			return nil
		}
		let test = try #require(Test.current)
		let testCase = Test.Case.current

		var escaped = false
		do {
			try await collector.provideScope(for: test, testCase: testCase) {
				try await RedactedFailures().provideScope(for: test, testCase: testCase) {
					try failure.raise()
				}
			}
		} catch {
			escaped = true
		}

		let seen = reports.withLock { $0 }
		#expect(!escaped)
		#expect(seen.count == 1)
		#expect(seen.allSatisfy { $0.contains("details withheld") })
		#expect(seen.allSatisfy { !$0.contains(sentinel) })
	}
}
