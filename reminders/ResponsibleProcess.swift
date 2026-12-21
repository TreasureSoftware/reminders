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

	private static var forwardedChild: pid_t = 0

	static func restartIfNeeded() throws -> any DispatchSourceProcess {
		var environment = ProcessInfo.processInfo.environment
		let parent = getppid()
		if lostItsParent(environment: environment, parent: parent) {
			exit(128 + SIGHUP)
		}
		guard needsRestart(environment: environment, parent: parent) else {
			unsetenv(restartedByKey)
			return endWithParent(parent)
		}
		guard let path = Bundle.main.executablePath else {
			throw RestartError(detail: "the path of the tool is unknown")
		}
		environment[restartedByKey] = String(getpid())
		let child = try spawn(path, arguments: CommandLine.arguments, environment: environment)
		forwardSignals(to: child)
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

	static func lostItsParent(environment: [String: String], parent: pid_t) -> Bool {
		parent == 1 && environment[restartedByKey] != nil && needsRestart(environment: environment, parent: parent)
	}

	private static func forwardSignals(to child: pid_t) {
		forwardedChild = child
		let ignored = unsafeBitCast(SIG_IGN, to: Int.self)
		for number in [SIGHUP, SIGINT, SIGQUIT, SIGTERM] {
			let previous = signal(number) { kill(ResponsibleProcess.forwardedChild, $0) }
			if unsafeBitCast(previous, to: Int.self) == ignored {
				signal(number, SIG_IGN)
			}
		}
	}

	private static func endWithParent(_ parent: pid_t) -> any DispatchSourceProcess {
		let watch = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
		watch.setEventHandler { _exit(128 + SIGHUP) }
		watch.activate()
		if getppid() != parent {
			_exit(128 + SIGHUP)
		}
		return watch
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
