import ArgumentParser
import Foundation

func end(with failure: CommandFailure) -> Never {
	failure.report(asJSON: CommandWords.current.wantsJSON)
	exit(failure.exitCode)
}

let parentWatch: any DispatchSourceProcess
do {
	parentWatch = try ResponsibleProcess.restartIfNeeded()
} catch {
	end(with: CommandFailure(error))
}

if let failure = UsageFailure.unknownHelpTopic(in: .current) {
	end(with: failure)
}

if let failure = UsageFailure.optionTakenAsValue(in: .current) {
	end(with: failure)
}

do {
	var command = try Reminders.parseAsRoot()
	try command.run()
} catch let code as ExitCode {
	exit(code.rawValue)
} catch {
	if Reminders.exitCode(for: error).isSuccess {
		print(Reminders.fullMessage(for: error))
		exit(0)
	}
	end(with: UsageFailure.failure(for: error, in: .current))
}
