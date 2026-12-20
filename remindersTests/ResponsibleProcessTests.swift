import Darwin
import Foundation
import Testing

@Suite(.serialized)
struct ResponsibleProcessTests {
	@Test func restartsUnlessItsOwnParentAlreadyRestartedIt() {
		let key = ResponsibleProcess.restartedByKey

		#expect(ResponsibleProcess.needsRestart(environment: [:], parent: 41))
		#expect(ResponsibleProcess.needsRestart(environment: [key: "1"], parent: 41))
		#expect(!ResponsibleProcess.needsRestart(environment: [key: "41"], parent: 41))
	}

	@Test func aRestartedToolWhoseParentIsGoneHasLostIt() {
		let key = ResponsibleProcess.restartedByKey

		#expect(ResponsibleProcess.lostItsParent(environment: [key: "41"], parent: 1))
		#expect(!ResponsibleProcess.lostItsParent(environment: [:], parent: 1))
		#expect(!ResponsibleProcess.lostItsParent(environment: [key: "1"], parent: 1))
		#expect(!ResponsibleProcess.lostItsParent(environment: [key: "41"], parent: 41))
	}

	@Test func aDisclaimedChildIsResponsibleForItself() throws {
		let responsibility = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid"))
		typealias ResponsiblePID = @convention(c) (pid_t) -> pid_t
		let responsiblePID = unsafeBitCast(responsibility, to: ResponsiblePID.self)

		let child = try ResponsibleProcess.spawn("/bin/sleep", arguments: ["sleep", "30"], environment: [:])
		defer {
			kill(child, SIGKILL)
			_ = ResponsibleProcess.wait(for: child)
		}

		#expect(responsiblePID(child) == child)
		#expect(responsiblePID(getpid()) != child)
	}

	@Test func passesOnTheExitCodeOfTheChild() throws {
		let child = try ResponsibleProcess.spawn("/bin/sh", arguments: ["sh", "-c", "exit 7"], environment: [:])

		#expect(ResponsibleProcess.wait(for: child) == .exited(7))
	}

	@Test func reportsTheSignalThatEndedTheChild() throws {
		let child = try ResponsibleProcess.spawn("/bin/sh", arguments: ["sh", "-c", "kill -KILL $$"], environment: [:])

		#expect(ResponsibleProcess.wait(for: child) == .signaled(SIGKILL))
	}

	@Test func passesTheEnvironmentToTheChild() throws {
		let child = try ResponsibleProcess.spawn("/bin/sh", arguments: ["sh", "-c", "exit $CODE"], environment: ["CODE": "5"])

		#expect(ResponsibleProcess.wait(for: child) == .exited(5))
	}

	@Test func aMissingProgramIsAnError() {
		#expect(throws: RestartError.self) {
			try ResponsibleProcess.spawn("/nonexistent", arguments: ["nonexistent"], environment: [:])
		}
	}
}
