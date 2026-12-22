import Foundation
import Testing

struct ToolRun {
	let status: Int32
	let reason: Process.TerminationReason
	let output: String
	let errorOutput: String
}

enum CaptureFailure: Error {
	case pipeUnavailable, readFailed, processDidNotStop, streamsStillOpen, notText
}

enum BuiltTool {
	private final class BundleLocator {}

	static var url: URL {
		Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent().appending(path: "reminders")
	}

	static var projectVersion: String? {
		Bundle(for: BundleLocator.self).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
	}

	static func run(
		_ arguments: [String],
		executable: URL = url,
		input: Any = FileHandle.nullDevice,
		timeLimit: TimeInterval = 10
	) throws -> ToolRun {
		let output = try CapturePipe()
		let errorOutput = try CapturePipe()

		let process = Process()
		process.executableURL = executable
		process.arguments = arguments
		process.standardInput = input
		process.standardOutput = output.writer
		process.standardError = errorOutput.writer

		let finished = DispatchSemaphore(value: 0)
		process.terminationHandler = { _ in finished.signal() }
		try process.run()
		output.closeWriter()
		errorOutput.closeWriter()

		try drain([output, errorOutput], of: process, finished: finished, timeLimit: timeLimit)

		return ToolRun(
			status: process.terminationStatus,
			reason: process.terminationReason,
			output: try output.text(),
			errorOutput: try errorOutput.text()
		)
	}

	private static func drain(
		_ pipes: [CapturePipe],
		of process: Process,
		finished: DispatchSemaphore,
		timeLimit: TimeInterval
	) throws {
		let grace: TimeInterval = 2
		var deadline = Date().addingTimeInterval(timeLimit)
		var askedToStop = false
		var exited = false
		defer {
			if !exited {
				kill(process.processIdentifier, SIGKILL)
			}
		}

		while !exited || pipes.contains(where: \.isOpen) {
			if !exited, finished.wait(timeout: .now()) == .success {
				exited = true
				deadline = Date().addingTimeInterval(grace)
			}
			if Date() > deadline {
				guard !exited else { throw CaptureFailure.streamsStillOpen }
				if askedToStop {
					kill(process.processIdentifier, SIGKILL)
					guard finished.wait(timeout: .now() + grace) == .success else { throw CaptureFailure.processDidNotStop }
					exited = true
				} else {
					Issue.record("the process ran longer than \(timeLimit) seconds")
					process.terminate()
					askedToStop = true
				}
				deadline = Date().addingTimeInterval(grace)
			}
			try CapturePipe.readReady(pipes, waitingMilliseconds: 10)
		}
	}
}

private final class CapturePipe {
	let writer: FileHandle
	private var reader: Int32?
	private var bytes = Data()

	var isOpen: Bool { reader != nil }

	init() throws {
		var ends: [Int32] = [0, 0]
		guard pipe(&ends) == 0 else { throw CaptureFailure.pipeUnavailable }
		ends.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
		reader = ends[0]
		writer = FileHandle(fileDescriptor: ends[1], closeOnDealloc: false)
	}

	deinit {
		closeReader()
		closeWriter()
	}

	func closeWriter() {
		try? writer.close()
	}

	func text() throws -> String {
		guard let text = String(data: bytes, encoding: .utf8) else { throw CaptureFailure.notText }
		return text
	}

	static func readReady(_ pipes: [CapturePipe], waitingMilliseconds: Int32) throws {
		var polled = pipes.map { pollfd(fd: $0.reader ?? -1, events: Int16(POLLIN), revents: 0) }
		guard poll(&polled, nfds_t(polled.count), waitingMilliseconds) >= 0 || errno == EINTR else {
			throw CaptureFailure.readFailed
		}
		for (pipe, result) in zip(pipes, polled) where result.revents != 0 {
			try pipe.readOnce()
		}
	}

	private func readOnce() throws {
		guard let reader else { return }
		var buffer = [UInt8](repeating: 0, count: 65_536)
		let count = read(reader, &buffer, buffer.count)
		if count > 0 {
			bytes.append(contentsOf: buffer[..<count])
		} else if count == 0 {
			closeReader()
		} else if errno != EINTR {
			throw CaptureFailure.readFailed
		}
	}

	private func closeReader() {
		if let reader {
			close(reader)
		}
		reader = nil
	}
}
