import Foundation

enum AttachmentFileError: Error, Equatable {
	case readDenied
	case unavailable
	case folderMissing(String)
	case notAFolder(String)
	case linkedFolder(String)
	case exists(String)
	case writeDenied(String)
	case writeFailed(String)

	static func reading(_ code: Int32) -> AttachmentFileError {
		code == EPERM ? .readDenied : .unavailable
	}

	static func writing(_ code: Int32, to path: String) -> AttachmentFileError {
		switch code {
		case EEXIST: .exists(path)
		case EPERM: .writeDenied(path)
		default: .writeFailed(path)
		}
	}
}

enum AttachmentFiles {
	private struct Destination {
		let folder: Int32
		let name: String
		let path: String
	}

	static func destination(for attachment: Attachment, in folder: String) throws -> String {
		try withDestination(for: attachment, in: folder) { $0.path }
	}

	static func save(_ attachment: Attachment, to folder: String) throws -> String {
		try withDestination(for: attachment, in: folder) { destination in
			try publish(try bytes(of: attachment), at: destination)
			return destination.path
		}
	}

	private static func withDestination<Value>(
		for attachment: Attachment,
		in folder: String,
		_ body: (Destination) throws -> Value
	) throws -> Value {
		let name = attachment.name
		guard !["", ".", ".."].contains(name), !name.contains("/"), !name.contains("\0") else {
			throw AttachmentFileError.unavailable
		}
		let folderURL = URL(filePath: folder, directoryHint: .notDirectory)
		let path = folderURL.appending(path: name, directoryHint: .notDirectory).path
		let descriptor = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
		guard descriptor >= 0 else {
			switch errno {
			case ENOENT: throw AttachmentFileError.folderMissing(folder)
			case ENOTDIR: throw AttachmentFileError.notAFolder(folder)
			case ELOOP: throw AttachmentFileError.linkedFolder(folder)
			default: throw AttachmentFileError.writing(errno, to: folder)
			}
		}
		defer { close(descriptor) }
		var status = stat()
		if fstatat(descriptor, name, &status, AT_SYMLINK_NOFOLLOW) == 0 {
			throw AttachmentFileError.exists(path)
		}
		guard errno == ENOENT else { throw AttachmentFileError.writing(errno, to: path) }
		return try body(Destination(folder: descriptor, name: name, path: path))
	}

	private static func bytes(of attachment: Attachment) throws -> Data {
		guard let file = attachment.file else { throw AttachmentFileError.unavailable }
		let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
		guard descriptor >= 0 else { throw AttachmentFileError.reading(errno) }
		defer { close(descriptor) }
		var status = stat()
		guard fstat(descriptor, &status) == 0 else { throw AttachmentFileError.reading(errno) }
		guard status.st_mode & S_IFMT == S_IFREG else { throw AttachmentFileError.unavailable }
		var data = Data()
		var buffer = [UInt8](repeating: 0, count: 65_536)
		while true {
			let count = read(descriptor, &buffer, buffer.count)
			guard count >= 0 else { throw AttachmentFileError.reading(errno) }
			guard count > 0 else { break }
			data.append(contentsOf: buffer[..<count])
		}
		guard data.count == attachment.size else { throw AttachmentFileError.unavailable }
		return data
	}

	private static func publish(_ data: Data, at destination: Destination) throws {
		let partial = ".reminders-\(UUID().uuidString).partial"
		let descriptor = openat(destination.folder, partial, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
		guard descriptor >= 0 else { throw AttachmentFileError.writing(errno, to: destination.path) }
		var published = false
		defer {
			close(descriptor)
			if !published {
				unlinkat(destination.folder, partial, 0)
			}
		}
		try data.withUnsafeBytes { bytes in
			var written = 0
			while written < bytes.count {
				let count = write(descriptor, bytes.baseAddress! + written, bytes.count - written)
				guard count > 0 else { throw AttachmentFileError.writing(errno, to: destination.path) }
				written += count
			}
		}
		guard fsync(descriptor) == 0,
			renameatx_np(destination.folder, partial, destination.folder, destination.name, UInt32(RENAME_EXCL)) == 0
		else { throw AttachmentFileError.writing(errno, to: destination.path) }
		published = true
	}
}
