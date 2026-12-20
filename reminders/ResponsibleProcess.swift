import Darwin
import Foundation

struct RestartError: Error, Equatable {
	let detail: String
}

enum ProcessOutcome: Equatable {
	case exited(Int32)
	case signaled(Int32)
}

enum ResponsibleProcess {
	static let restartedByKey = "REMINDERS_RESTARTED_BY"

	static func restartIfNeeded() throws {
		var environment = ProcessInfo.processInfo.environment
		guard needsRestart(environment: environment, parent: getppid()) else {
			unsetenv(restartedByKey)
			return
		}
		guard let path = Bundle.main.executablePath else {
			throw RestartError(detail: "the path of the tool is unknown")
		}
		environment[restartedByKey] = String(getpid())
		let child = try spawn(path, arguments: CommandLine.arguments, environment: environment)
		switch wait(for: child) {
		case .exited(let code):
			exit(code)
		case .signaled(let number):
			signal(number, SIG_DFL)
			raise(number)
			exit(128 + number)
		}
	}

	static func needsRestart(environment: [String: String], parent: pid_t) -> Bool {
		environment[restartedByKey] != String(parent)
	}

	static func spawn(_ path: String, arguments: [String], environment: [String: String]) throws -> pid_t {
		typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
		guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") else {
			throw RestartError(detail: "this version of macOS cannot give the tool its own permission")
		}

		var attributes: posix_spawnattr_t?
		posix_spawnattr_init(&attributes)
		defer { posix_spawnattr_destroy(&attributes) }
		let disclaimed = unsafeBitCast(symbol, to: SetDisclaim.self)(&attributes, 1)
		guard disclaimed == 0 else {
			throw RestartError(detail: String(cString: strerror(disclaimed)))
		}

		let argumentPointers = arguments.map { strdup($0) } + [nil]
		let environmentPointers = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
		defer { (argumentPointers + environmentPointers).forEach { free($0) } }

		var child: pid_t = 0
		let result = posix_spawn(&child, path, nil, &attributes, argumentPointers, environmentPointers)
		guard result == 0 else {
			throw RestartError(detail: String(cString: strerror(result)))
		}
		return child
	}

	static func wait(for child: pid_t) -> ProcessOutcome {
		var status: Int32 = 0
		while waitpid(child, &status, 0) == -1 && errno == EINTR {}
		let signalNumber = status & 0x7f
		return signalNumber == 0 ? .exited((status >> 8) & 0xff) : .signaled(signalNumber)
	}
}
