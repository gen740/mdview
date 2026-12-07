import Darwin
import Foundation

typealias Object = [String: Any]

struct ViewError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum IPC {
    // A short path in a per-user temp directory, not a network listener.
    static let directory: String = {
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(1, count))
        let found = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        let base = found > 0 ? String(cString: buffer) : NSTemporaryDirectory()
        return URL(fileURLWithPath: base).appendingPathComponent("mdview-ipc").path
    }()
    static let path = directory + "/view.sock"
    static let limit = 1_048_576

    static func address<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        var address = sockaddr_un()
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path)
        else { throw ViewError("Local socket path is too long.") }
        address.sun_family = sa_family_t(AF_UNIX)
        let length = MemoryLayout<sockaddr_un>.offset(of: \.sun_path)! + bytes.count
        address.sun_len = UInt8(length)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes.map(UInt8.init(bitPattern:))) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(length)) }
        }
    }

    static func tune(_ fd: Int32) {
        var enabled: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        for option in [SO_RCVTIMEO, SO_SNDTIMEO] {
            setsockopt(fd, SOL_SOCKET, option, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
        }
    }

    static func readMessage(_ fd: Int32) throws -> Object {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while data.count < limit {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { break }
            let bytes = buffer.prefix(count)
            if let newline = bytes.firstIndex(of: 10) {
                data.append(contentsOf: bytes.prefix(upTo: newline))
                guard data.count <= limit,
                      let object = try JSONSerialization.jsonObject(with: data) as? Object
                else { break }
                return object
            }
            data.append(contentsOf: bytes)
        }
        throw ViewError("Invalid or incomplete local message.")
    }

    static func writeMessage(_ object: Object, to fd: Int32) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(10)
        guard data.count <= limit else { throw ViewError("Local message is too large.") }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw ViewError("Local socket closed while writing.") }
                offset += count
            }
        }
    }

    static func connect() throws -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ViewError("Cannot create local socket.") }
        tune(fd)
        var connected = false
        defer { if !connected { Darwin.close(fd) } }
        if try address({ Darwin.connect(fd, $0, $1) }) == 0 {
            connected = true
            return fd
        }
        let error = errno
        if error == ENOENT || error == ECONNREFUSED { return nil }
        throw ViewError("Cannot connect to mdview: \(String(cString: strerror(error))).")
    }

    static func call(_ name: String, _ arguments: Object) throws -> Object {
        var fd = try connect()
        if fd == nil, name == "open_document" {
            try launchViewer([])
            for _ in 0..<50 {
                usleep(80_000)
                fd = try connect()
                if fd != nil { break }
            }
        }
        guard let fd else {
            if name == "list_documents" { return ["documents": [Object]()] }
            throw ViewError("mdview is not running.")
        }
        defer { Darwin.close(fd) }
        try writeMessage(["name": name, "arguments": arguments], to: fd)
        let response = try readMessage(fd)
        if let error = response["error"] as? String { throw ViewError(error) }
        return response
    }
}

final class SocketServer {
    private let queue = DispatchQueue(label: "mdview.socket")
    private var source: DispatchSourceRead?

    init(_ handle: @escaping (Object) -> Object) throws {
        if mkdir(IPC.directory, 0o700) < 0 && errno != EEXIST {
            throw ViewError("Cannot create local socket directory.")
        }
        var info = stat()
        guard lstat(IPC.directory, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o777 == 0o700
        else { throw ViewError("Local socket directory is not private.") }
        let lock = open(IPC.directory + "/lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw ViewError("Cannot open local socket lock.") }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(lock)
            throw ViewError("Another mdview process already owns the local socket.")
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { Darwin.close(lock); throw ViewError("Cannot create local socket.") }
        do {
            // We hold the lifetime lock; an endpoint left after a crash can't be active.
            unlink(IPC.path)
            guard try IPC.address({ bind(fd, $0, $1) }) == 0,
                  chmod(IPC.path, 0o600) == 0, listen(fd, 8) == 0
            else { throw ViewError("Cannot bind mdview's local socket.") }
        } catch {
            unlink(IPC.path)
            Darwin.close(fd)
            Darwin.close(lock)
            throw error
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            defer { Darwin.close(client) }
            IPC.tune(client)
            do {
                let request = try IPC.readMessage(client)
                let response = DispatchQueue.main.sync { handle(request) }
                try IPC.writeMessage(response, to: client)
            } catch {
                try? IPC.writeMessage(["error": error.localizedDescription], to: client)
            }
        }
        source.setCancelHandler {
            unlink(IPC.path)
            Darwin.close(fd)
            Darwin.close(lock)
        }
        self.source = source
        source.resume()
    }

    deinit { source?.cancel() }
}
