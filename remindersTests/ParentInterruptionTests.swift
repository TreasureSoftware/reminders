import Darwin
import Foundation
import Testing

private struct StuckTool {
	let parent: pid_t
	let child: pid_t
	private let pipeEnds: [Int32]

	init() throws {
		var ends: [Int32] = [0, 0]
		try #require(pipe(&ends) == 0)
		pipeEnds = ends
		Self.fill(ends[1])

		var actions: posix_spawn_file_actions_t?
		posix_spawn_file_actions_init(&actions)
		defer { posix_spawn_file_actions_destroy(&actions) }
		posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
		posix_spawn_file_actions_adddup2(&actions, ends[1], STDOUT_FILENO)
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

		let arguments = [strdup(BuiltTool.url.path), nil]
		defer { arguments.forEach { free($0) } }
		var spawned: pid_t = 0
		try #require(posix_spawn(&spawned, BuiltTool.url.path, &actions, &attributes, arguments, environ) == 0)
		parent = spawned

		var children: [pid_t] = [0, 0, 0, 0]
		let found = Self.eventually {
			proc_listchildpids(spawned, &children, Int32(children.count * MemoryLayout<pid_t>.size)) > 0
		}
		try #require(found, "the tool did not restart itself")
		child = children[0]
		Thread.sleep(forTimeInterval: 0.5)
	}

	var childIsRunning: Bool { kill(child, 0) == 0 }

	func childEnds() -> Bool {
		Self.eventually { !childIsRunning }
	}

	func parentOutcome() -> ProcessOutcome? {
		var status: Int32 = 0
		guard Self.eventually({ waitpid(parent, &status, WNOHANG) == parent }) else { return nil }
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

	private static func eventually(_ condition: () -> Bool) -> Bool {
		let end = Date().addingTimeInterval(5)
		while !condition() {
			guard Date() < end else { return false }
			Thread.sleep(forTimeInterval: 0.01)
		}
		return true
	}
}

@Suite(.serialized)
struct ParentInterruptionTests {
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
}
