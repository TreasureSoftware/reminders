import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ImageFile: Equatable {
	let name: String
	let data: Data
	let uti: String
	let width: Int
	let height: Int

	init(path: String) throws {
		let data = try Self.bytes(at: path)
		guard let source = CGImageSourceCreateWithData(data as CFData, nil),
			let uti = CGImageSourceGetType(source) as String?,
			UTType(uti)?.conforms(to: .image) == true,
			CGImageSourceCreateImageAtIndex(source, 0, nil)?.dataProvider?.data != nil,
			let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			let width = properties[kCGImagePropertyPixelWidth] as? Int,
			let height = properties[kCGImagePropertyPixelHeight] as? Int
		else { throw ImageFileError.notAnImage(path) }
		name = URL(filePath: path).lastPathComponent
		self.data = data
		self.uti = uti
		self.width = width
		self.height = height
	}

	private static func bytes(at path: String) throws -> Data {
		let descriptor = open(path, O_RDONLY | O_NONBLOCK)
		guard descriptor >= 0 else { throw failure(errno, at: path) }
		let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
		var status = stat()
		guard fstat(descriptor, &status) == 0 else { throw failure(errno, at: path) }
		guard status.st_mode & S_IFMT == S_IFREG else { throw ImageFileError.notAnImage(path) }
		do {
			return try handle.readToEnd() ?? Data()
		} catch {
			throw ImageFileError.unreadable(path)
		}
	}

	private static func failure(_ code: Int32, at path: String) -> ImageFileError {
		switch code {
		case ENOENT, ENOTDIR: .missing(path)
		case EPERM: .denied(path)
		default: .unreadable(path)
		}
	}
}

enum ImageFileError: Error, Equatable {
	case missing(String)
	case notAnImage(String)
	case denied(String)
	case unreadable(String)
}
