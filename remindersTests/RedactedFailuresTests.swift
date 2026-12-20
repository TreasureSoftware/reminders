import Testing
import os

private let sentinel = "synthetic-sentinel"

private struct SentinelError: Error {
	let text = sentinel
}

struct RedactedFailuresTests {
	enum Failure: CaseIterable {
		case comparison, comment, requirement, thrownError, recordedError

		func raise() throws {
			switch self {
			case .comparison:
				#expect(sentinel == "")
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
			var everyField = ""
			dump(issue, to: &everyField)
			reports.withLock { [everyField] in $0.append(everyField) }
			return nil
		}
		let test = try #require(Test.current)
		let testCase = Test.Case.current

		var escaped = false
		do {
			try await collector.provideScope(for: test, testCase: testCase) {
				try await RedactedFailures(gate: WriteGate()).provideScope(for: test, testCase: testCase) {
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

	@Test(arguments: [true, false])
	func aFailedCheckStopsTheLaterWritesAtOnce(fails: Bool) async throws {
		let gate = WriteGate()
		let stoppedInTheBody = OSAllocatedUnfairLock(initialState: false)
		let silence: IssueHandlingTrait = .compactMapIssues { _ in nil }
		let test = try #require(Test.current)
		let testCase = Test.Case.current

		try await silence.provideScope(for: test, testCase: testCase) {
			try await RedactedFailures(gate: gate).provideScope(for: test, testCase: testCase) {
				#expect(!fails)
				stoppedInTheBody.withLock { $0 = gate.isStopped }
			}
		}

		#expect(stoppedInTheBody.withLock { $0 } == fails)
		#expect(gate.isStopped == fails)
	}
}
