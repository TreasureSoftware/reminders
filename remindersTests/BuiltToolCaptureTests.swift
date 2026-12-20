import Foundation
import Testing

private let python = URL(filePath: "/usr/bin/python3")

private func synthetic(_ script: String, _ extra: [String] = [], timeLimit: TimeInterval = 30) throws -> ToolRun {
	try BuiltTool.run(["-I", "-c", script] + extra, executable: python, timeLimit: timeLimit)
}

@Suite(.serialized)
struct BuiltToolCaptureTests {
	@Test func bothStreamsOfTheChildArePipes() throws {
		let run = try synthetic("""
			import os, stat
			for descriptor in (1, 2):
				os.write(descriptor, b"pipe" if stat.S_ISFIFO(os.fstat(descriptor).st_mode) else b"other")
			""")
		#expect(run.output == "pipe")
		#expect(run.errorOutput == "pipe")
	}

	@Test func outputLargerThanAPipeArrivesWholeOnBothStreamsWithTheExitStatus() throws {
		let run = try synthetic("""
			import sys
			block = "synthetic-\\u00e9\\n".encode() * 100000
			sys.stderr.buffer.write(block)
			sys.stderr.flush()
			sys.stdout.buffer.write(block)
			sys.exit(3)
			""")
		let expected = String(repeating: "synthetic-é\n", count: 100_000)
		let wholeOutput = run.output.utf8.elementsEqual(expected.utf8)
		let wholeErrorOutput = run.errorOutput.utf8.elementsEqual(expected.utf8)
		#expect(wholeOutput)
		#expect(wholeErrorOutput)
		#expect(run.status == 3)
		#expect(run.reason == .exit)
	}

	@Test func anInterruptedChildKeepsWhatItWroteBeforeTheSignal() throws {
		let run = try synthetic("""
			import os, signal
			os.write(1, b"synthetic-output")
			os.write(2, b"synthetic-error")
			os.kill(os.getpid(), signal.SIGTERM)
			""")
		#expect(run.output == "synthetic-output")
		#expect(run.errorOutput == "synthetic-error")
		#expect(run.status == SIGTERM)
		#expect(run.reason == .uncaughtSignal)
	}

	@Test func aChildThatIgnoresTerminationIsKilledAndTheReportNamesNoArgument() throws {
		var result: ToolRun?
		try withKnownIssue {
			result = try synthetic(
				"""
				import os, signal, time
				signal.signal(signal.SIGTERM, signal.SIG_IGN)
				os.write(1, b"synthetic-output")
				time.sleep(12)
				""",
				["synthetic-argument"],
				timeLimit: 3
			)
		} matching: { issue in
			!issue.comments.contains { $0.rawValue.contains("synthetic-argument") }
		}
		let run = try #require(result)
		#expect(run.output == "synthetic-output")
		#expect(run.status == SIGKILL)
		#expect(run.reason == .uncaughtSignal)
	}

	@Test func aStreamThatStaysOpenAfterTheExitFailsInsteadOfGivingPartOfTheOutput() {
		#expect(throws: CaptureFailure.streamsStillOpen) {
			try synthetic("""
				import os, subprocess
				os.write(1, b"synthetic-output")
				subprocess.Popen(["/bin/sleep", "8"])
				""")
		}
	}

	@Test func outputThatIsNotTextFails() {
		#expect(throws: CaptureFailure.notText) {
			try synthetic("import os\nos.write(1, b'\\xff')")
		}
	}
}
