import Foundation
import Testing

struct ToolRun {
	let status: Int32
	let reason: Process.TerminationReason
	let output: String
	let errorOutput: String
}

enum BuiltTool {
	private final class BundleLocator {}

	static var url: URL {
		Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent().appending(path: "reminders")
	}

	static func run(_ arguments: [String], input: Any = FileHandle.nullDevice, timeLimit: TimeInterval = 10) throws -> ToolRun {
		let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }

		let outputURL = folder.appending(path: "stdout")
		let errorURL = folder.appending(path: "stderr")
		try Data().write(to: outputURL)
		try Data().write(to: errorURL)

		let process = Process()
		process.executableURL = url
		process.arguments = arguments
		process.standardInput = input
		process.standardOutput = try FileHandle(forWritingTo: outputURL)
		process.standardError = try FileHandle(forWritingTo: errorURL)

		let finished = DispatchSemaphore(value: 0)
		process.terminationHandler = { _ in finished.signal() }
		try process.run()
		if finished.wait(timeout: .now() + timeLimit) == .timedOut {
			process.terminate()
			Issue.record("reminders \(arguments.joined(separator: " ")) ran longer than \(timeLimit) seconds")
			finished.wait()
		}

		return ToolRun(
			status: process.terminationStatus,
			reason: process.terminationReason,
			output: try String(contentsOf: outputURL, encoding: .utf8),
			errorOutput: try String(contentsOf: errorURL, encoding: .utf8)
		)
	}
}
