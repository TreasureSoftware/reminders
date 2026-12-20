import Darwin
import Foundation
import Testing

struct StuckTool {
	let parent: pid_t
	let child: pid_t
	private let pipeEnds: [Int32]

	init(_ toolArguments: [String] = []) throws {
		var ends: [Int32] = [0, 0]
		try #require(pipe(&ends) == 0)
		pipeEnds = ends
		Self.fill(ends[1])

		var actions: posix_spawn_file_actions_t?
		posix_spawn_file_actions_init(&actions)
		defer { posix_spawn_file_actions_destroy(&actions) }
		posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
		posix_spawn_file_actions_adddup2(&actions, ends[1], STDOUT_FILENO)
		posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
		posix_spawn_file_actions_addclose(&actions, ends[0])

		var attributes: posix_spawnattr_t?
		posix_spawnattr_init(&attributes)
		defer { posix_spawnattr_destroy(&attributes) }
		var defaults = sigset_t()
		sigfillset(&defaults)
		var mask = sigset_t()
		sigemptyset(&mask)
		posix_spawnattr_setsigdefault(&attributes, &defaults)
		posix_spawnattr_setsigmask(&attributes, &mask)
		posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

		let arguments = ([BuiltTool.url.path] + toolArguments).map { strdup($0) } + [nil]
		defer { arguments.forEach { free($0) } }
		var spawned: pid_t = 0
		try #require(posix_spawn(&spawned, BuiltTool.url.path, &actions, &attributes, arguments, environ) == 0)
		parent = spawned

		var children: [pid_t] = [0, 0, 0, 0]
		let found = eventually {
			proc_listchildpids(spawned, &children, Int32(children.count * MemoryLayout<pid_t>.size)) > 0
		}
		try #require(found, "the tool did not restart itself")
		child = children[0]
		Thread.sleep(forTimeInterval: 0.5)
	}

	var childIsRunning: Bool { kill(child, 0) == 0 }

	func childEnds() -> Bool {
		eventually { !childIsRunning }
	}

	func parentOutcome() -> ProcessOutcome? {
		var status: Int32 = 0
		guard eventually({ waitpid(parent, &status, WNOHANG) == parent }) else { return nil }
		let signalNumber = status & 0x7f
		return signalNumber == 0 ? .exited((status >> 8) & 0xff) : .signaled(signalNumber)
	}

	func discard() {
		kill(child, SIGKILL)
		kill(parent, SIGKILL)
		var status: Int32 = 0
		waitpid(parent, &status, 0)
		pipeEnds.forEach { close($0) }
	}

	private static func fill(_ descriptor: Int32) {
		let flags = fcntl(descriptor, F_GETFL)
		_ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
		let block = [UInt8](repeating: 0, count: 4096)
		for size in [block.count, 1] {
			while write(descriptor, block, size) > 0 {}
		}
		_ = fcntl(descriptor, F_SETFL, flags)
	}
}

private func eventually(_ condition: () -> Bool) -> Bool {
	let end = Date().addingTimeInterval(5)
	while !condition() {
		guard Date() < end else { return false }
		Thread.sleep(forTimeInterval: 0.01)
	}
	return true
}

private struct SuspendedChild {
	private static let disposableParent = """
		import ctypes, os, sys
		tool = os.fsencode(sys.argv[1])
		libc = ctypes.CDLL(None)
		attributes = ctypes.c_void_p()
		libc.posix_spawnattr_init(ctypes.byref(attributes))
		libc.posix_spawnattr_setflags(ctypes.byref(attributes), ctypes.c_short(0x0080))
		if libc.responsibility_spawnattrs_setdisclaim(ctypes.byref(attributes), 1) != 0:
			sys.exit("the child cannot be disclaimed")
		environment = dict(os.environ, REMINDERS_RESTARTED_BY=str(os.getpid()))
		entries = [os.fsencode(name + "=" + value) for name, value in environment.items()]
		arguments = (ctypes.c_char_p * 3)(tool, b"--help", None)
		variables = (ctypes.c_char_p * (len(entries) + 1))(*entries, None)
		child = ctypes.c_int()
		if libc.posix_spawn(ctypes.byref(child), tool, None, ctypes.byref(attributes), arguments, variables) != 0:
			sys.exit("the child cannot be spawned")
		print(child.value, flush=True)
		_, status = os.waitpid(child.value, 0)
		print("status", status, flush=True)
		"""

	let parent: pid_t
	let child: pid_t
	private let output: Int32

	init() throws {
		var ends: [Int32] = [0, 0]
		try #require(pipe(&ends) == 0)
		ends.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
		output = ends[0]

		var actions: posix_spawn_file_actions_t?
		posix_spawn_file_actions_init(&actions)
		defer { posix_spawn_file_actions_destroy(&actions) }
		posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
		posix_spawn_file_actions_adddup2(&actions, ends[1], STDOUT_FILENO)
		posix_spawn_file_actions_adddup2(&actions, ends[1], STDERR_FILENO)

		var attributes: posix_spawnattr_t?
		posix_spawnattr_init(&attributes)
		defer { posix_spawnattr_destroy(&attributes) }
		posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

		let path = "/usr/bin/python3"
		let arguments = [path, "-I", "-c", Self.disposableParent, BuiltTool.url.path].map { strdup($0) } + [nil]
		defer { arguments.forEach { free($0) } }
		var spawned: pid_t = 0
		let result = posix_spawn(&spawned, path, &actions, &attributes, arguments, environ)
		close(ends[1])
		try #require(result == 0)
		parent = spawned

		let line = Self.read(ends[0], within: 30) { $0.hasSuffix("\n") }
		child = try #require(line.flatMap { pid_t($0.dropLast()) }, "the disposable parent gave no child: \(line ?? "nothing")")
	}

	var childIsRunning: Bool { kill(child, 0) == 0 }

	var childIsStopped: Bool { information?.pbi_status == UInt32(SSTOP) }

	var childParent: pid_t? { information.map { pid_t($0.pbi_ppid) } }

	private var information: proc_bsdinfo? {
		var information = proc_bsdinfo()
		let size = Int32(MemoryLayout<proc_bsdinfo>.size)
		guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &information, size) == size else { return nil }
		return information
	}

	func killParent() -> Bool {
		kill(parent, SIGKILL)
		var status: Int32 = 0
		return eventually { waitpid(parent, &status, WNOHANG) == parent } && status & 0x7f == SIGKILL
	}

	func resume() {
		kill(child, SIGCONT)
	}

	func outputUntilEveryWriterEnds() -> String? {
		Self.read(output, within: 10) { _ in false }
	}

	func discard() {
		if childIsRunning {
			kill(child, SIGKILL)
		}
		var status: Int32 = 0
		if waitpid(parent, &status, WNOHANG) == 0 {
			kill(parent, SIGKILL)
			waitpid(parent, &status, 0)
		}
		close(output)
	}

	private static func read(_ descriptor: Int32, within limit: TimeInterval, until isComplete: (String) -> Bool) -> String? {
		let end = Date().addingTimeInterval(limit)
		var bytes: [UInt8] = []
		while Date() < end {
			var waiting = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
			guard poll(&waiting, 1, Int32(end.timeIntervalSinceNow * 1000)) > 0 else { continue }
			var byte: UInt8 = 0
			guard Darwin.read(descriptor, &byte, 1) == 1 else { return String(decoding: bytes, as: UTF8.self) }
			bytes.append(byte)
			let text = String(decoding: bytes, as: UTF8.self)
			if isComplete(text) {
				return text
			}
		}
		return nil
	}
}

private func openFile(of process: pid_t, at descriptor: Int32) -> String? {
	var info = vnode_fdinfowithpath()
	let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
	guard proc_pidfdinfo(process, descriptor, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
	return withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

@Suite(.serialized)
struct ParentInterruptionTests {
	@Test func theStuckToolWritesNoErrorTextToTheTestLog() throws {
		let stuck = try StuckTool()
		defer { stuck.discard() }
		let silent = [stuck.parent, stuck.child].allSatisfy { openFile(of: $0, at: STDERR_FILENO) == "/dev/null" }
		#expect(silent)
	}

	@Test(arguments: [SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGKILL])
	func anInterruptedToolLeavesNoChildRunning(number: Int32) throws {
		let tool = try StuckTool()
		defer { tool.discard() }
		try #require(tool.childIsRunning)

		kill(tool.parent, number)

		#expect(tool.parentOutcome() == .signaled(number))
		#expect(tool.childEnds(), "the child still runs after signal \(number)")
	}

	@Test(arguments: [SIGINT, SIGTERM])
	func theToolEndsWithTheSignalThatEndedItsChild(number: Int32) throws {
		let tool = try StuckTool()
		defer { tool.discard() }
		try #require(tool.childIsRunning)

		kill(tool.child, number)

		#expect(tool.parentOutcome() == .signaled(number))
		#expect(tool.childEnds())
	}

	@Test func aSuspendedChildRunsOnceItsLivingParentResumesIt() throws {
		let launch = try SuspendedChild()
		defer { launch.discard() }
		try #require(launch.childIsStopped)
		#expect(launch.childParent == launch.parent)

		launch.resume()

		let output = try #require(launch.outputUntilEveryWriterEnds())
		#expect(output.contains("USAGE: reminders"), "\(output)")
		#expect(output.hasSuffix("status 0\n"), "\(output)")
	}

	@Test func aChildWhoseParentIsKilledBeforeItStartsEndsWithoutRestarting() throws {
		let launch = try SuspendedChild()
		defer { launch.discard() }
		try #require(launch.childIsStopped)

		try #require(launch.killParent())
		try #require(eventually { launch.childParent == 1 })
		try #require(launch.childIsStopped, "the child did not wait for the test to resume it")
		launch.resume()

		#expect(launch.outputUntilEveryWriterEnds() == "", "the orphan ran or restarted")
		#expect(eventually { !launch.childIsRunning })
	}
}
