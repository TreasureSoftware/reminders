import ArgumentParser

enum UsageFailure {
	private static let reminderVerbs: Set = ["complete", "delete", "edit", "move", "open", "show", "uncomplete"]

	private static let longestTypo = 2

	static func unknownHelpTopic(in line: CommandWords) -> CommandFailure? {
		guard line.words.first == "help", line.words.count > 1, line.words[1] != "help" else { return nil }
		let topics = line.words.dropFirst()
		let known = path(of: topics)
		guard let parent = known.last else { return unknownCommand(topics[topics.startIndex], under: nil) }
		guard !parent.configuration.subcommands.isEmpty, let stray = topics.dropFirst(known.count).first else { return nil }
		return unknownCommand(stray, under: parent)
	}

	static func optionTakenAsValue(in line: CommandWords) -> CommandFailure? {
		let accepted = options(of: path(of: line.words).last ?? Reminders.self)
		guard let taken = line.valuesTakenFromNextWord.first(where: { accepted.contains($0.value) }) else { return nil }
		return .usage(
			"\(taken.option) needs a value, and the next word is the option \(taken.value).",
			hint: "Give \(taken.option) its value, or write \(taken.option)=\(taken.value) for that text."
		)
	}

	static func failure(for error: any Error, in line: CommandWords) -> CommandFailure {
		let verb = line.words.first
		if verb == "add", line.words.count > 2 {
			return .usage(
				"add takes one title, and --list names the list.",
				hint: "reminders add TITLE --list LIST"
			)
		}
		if let verb, reminderVerbs.contains(verb), line.words.dropFirst().contains(where: isNumberInList) {
			return .usage(
				"\(verb) needs the ID of the reminder, not its number in a list.",
				hint: "reminders show LIST prints each reminder with its ID."
			)
		}
		if let verb, verb != "help", command(named: verb) == nil {
			return unknownCommand(verb, under: nil)
		}
		let words = line.words.drop { $0 == "help" }
		let known = path(of: words)
		let named = known.last
		let subcommands = named?.configuration.subcommands ?? []
		let stray = subcommands.isEmpty ? nil : words.dropFirst(known.count).first
		if let stray, distance(stray, nearest(to: stray, in: subcommands.map { $0._commandName })) <= longestTypo {
			return unknownCommand(stray, under: named)
		}
		if let failure = misplacedOption(in: line, before: named) ?? unknownOption(in: line, of: named) {
			return failure
		}
		if let stray {
			return unknownCommand(stray, under: named)
		}
		let help = "Run '\(spelling(of: named)) --help' to see the correct command."
		return .usage(
			Reminders.message(for: error),
			hint: line.hasWrongFormat ? "Use --json or --format json. \(help)" : help
		)
	}

	private static func unknownCommand(_ word: String, under parent: ParsableCommand.Type?) -> CommandFailure {
		let subcommands = (parent ?? Reminders.self).configuration.subcommands
		let nearest = nearest(to: word, in: subcommands.map { $0._commandName })
		return .usage(
			"\(spelling(of: parent)) has no command '\(word)'.",
			hint: "The nearest command is '\(spelling(of: parent)) \(nearest)'. Run '\(spelling(of: parent)) --help' to see all commands."
		)
	}

	private static func path(of words: some Sequence<String>) -> [ParsableCommand.Type] {
		var path: [ParsableCommand.Type] = []
		var parent: ParsableCommand.Type = Reminders.self
		for word in words {
			guard let next = parent.configuration.subcommands.first(where: { $0._commandName == word }) else { break }
			path.append(next)
			parent = next
		}
		return path
	}

	private static func misplacedOption(in line: CommandWords, before named: ParsableCommand.Type?) -> CommandFailure? {
		let rootOptions = options(of: Reminders.self)
		for option in line.leadingOptions where !rootOptions.contains(option) {
			let candidates = named.map { [$0] } ?? Reminders.configuration.subcommands
			guard let target = candidates.first(where: { options(of: $0).contains(option) }) else { continue }
			return .usage(
				"\(option) comes after the command.",
				hint: "\(spelling(of: target)) \(spelling(ofOption: option))"
			)
		}
		return nil
	}

	private static func unknownOption(in line: CommandWords, of named: ParsableCommand.Type?) -> CommandFailure? {
		let accepted = options(of: named ?? Reminders.self)
		guard let option = (line.leadingOptions + line.trailingOptions).first(where: { !accepted.contains($0) }) else {
			return nil
		}
		if named == SmartLists.Create.self, SmartLists.Create.refusedOptions.contains(option) {
			return SmartLists.Create.refusal
		}
		let elsewhere = named == nil ? Reminders.configuration.subcommands.flatMap(options) : []
		let nearest = nearest(to: option, in: (accepted + elsewhere).filter { $0.hasPrefix("--") })
		let owner = accepted.contains(nearest)
			? named
			: Reminders.configuration.subcommands.first { options(of: $0).contains(nearest) }
		return .usage(
			"\(spelling(of: named)) has no option \(option). The nearest option is \(nearest).",
			hint: "\(spelling(of: owner)) \(spelling(ofOption: nearest))"
		)
	}

	private static func command(named name: String) -> ParsableCommand.Type? {
		Reminders.configuration.subcommands.first { $0._commandName == name }
	}

	private static func spelling(of command: ParsableCommand.Type?) -> String {
		(["reminders"] + (command.flatMap { names(to: $0, from: Reminders.self) } ?? [])).joined(separator: " ")
	}

	private static func names(to command: ParsableCommand.Type, from parent: ParsableCommand.Type) -> [String]? {
		for child in parent.configuration.subcommands {
			if child == command {
				return [child._commandName]
			}
			if let rest = names(to: command, from: child) {
				return [child._commandName] + rest
			}
		}
		return nil
	}

	private static func spelling(ofOption option: String) -> String {
		option == "--format" ? "--format json" : option
	}

	static func isNumberInList(_ word: String) -> Bool {
		!word.isEmpty && word.count < 8 && word.allSatisfy { $0.isASCII && $0.isNumber }
	}

	private static func options(of command: ParsableCommand.Type) -> [String] {
		let inherited = command.configuration.defaultSubcommand.map(options) ?? []
		return inherited + Reminders.helpMessage(for: command, columns: 200)
			.split(separator: "\n")
			.map { $0.drop(while: \.isWhitespace) }
			.filter { $0.hasPrefix("-") }
			.flatMap { line in
				line.split(separator: " ")
					.prefix { $0.hasPrefix("-") }
					.map { String($0.prefix { $0 != "," }) }
			}
	}

	private static func nearest(to word: String, in candidates: [String]) -> String {
		if let last = word.split(separator: "-").last.map(String.init), candidates.contains(last) {
			return last
		}
		return candidates.min { (distance(word, $0), $0) < (distance(word, $1), $1) } ?? "--help"
	}

	private static func distance(_ first: String, _ second: String) -> Int {
		let target = Array(second)
		var row = Array(0...target.count)
		for (index, character) in first.enumerated() {
			var diagonal = row[0]
			row[0] = index + 1
			for column in target.indices {
				let above = row[column + 1]
				row[column + 1] = min(above + 1, row[column] + 1, diagonal + (character == target[column] ? 0 : 1))
				diagonal = above
			}
		}
		return row[target.count]
	}
}
