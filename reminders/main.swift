import ArgumentParser
import Foundation

let parentWatch: any DispatchSourceProcess
do {
	parentWatch = try ResponsibleProcess.restartIfNeeded()
} catch {
	let failure = CommandFailure(error)
	printError(failure.text())
	exit(failure.exitCode)
}

do {
	var command = try Reminders.parseAsRoot()
	try command.run()
} catch let code as ExitCode {
	exit(code.rawValue)
} catch {
	let message = Reminders.fullMessage(for: error)
	if Reminders.exitCode(for: error).isSuccess {
		print(message)
		exit(0)
	}
	printError(message)
	exit(1)
}
