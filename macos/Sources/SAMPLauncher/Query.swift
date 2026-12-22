import Darwin
import Foundation

struct ServerInfo {
    var password: Bool
    var players: Int
    var maxPlayers: Int
    var name: String
    var mode: String
    var language: String
    var ping: Int
}

struct Player: Identifiable {
    let id: Int
    let name: String
    let score: Int
}

struct QueryError: Error {}

/// Разбор ответа сервера.
private struct Reader {
    let bytes: [UInt8]
    var index = 0

    mutating func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, index + n <= bytes.count else { throw QueryError() }
        defer { index += n }
        return Array(bytes[index..<index + n])
    }

    mutating func int(_ size: Int) throws -> Int {
        try take(size).reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    mutating func string(lengthBytes: Int) throws -> String {
        decode(try take(try int(lengthBytes)))
    }
}

private func decode(_ b: [UInt8]) -> String {
    if let s = String(bytes: b, encoding: .utf8) { return s }
    // русские названия — подряд идущие «высокие» байты (cp1251), одиночные — cp1252
    let highRun = zip(b, b.dropFirst()).contains { $0 >= 0xC0 && $1 >= 0xC0 }
    return String(bytes: b, encoding: highRun ? .windowsCP1251 : .windowsCP1252)
        ?? String(decoding: b, as: UTF8.self)
}

private func query(host: String, port: Int, opcode: Character) throws -> (data: [UInt8], ping: Int) {
    var hints = addrinfo()
    hints.ai_family = AF_INET
    hints.ai_socktype = SOCK_DGRAM
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, String(port), &hints, &result) == 0, let info = result else { throw QueryError() }
    defer { freeaddrinfo(result) }

    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { throw QueryError() }
    defer { close(fd) }
    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    guard connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else { throw QueryError() }

    let ip = info.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
    var packet = Array("SAMP".utf8)
    withUnsafeBytes(of: ip) { packet.append(contentsOf: $0) }
    packet.append(UInt8(port & 0xFF))
    packet.append(UInt8(port >> 8))
    packet.append(opcode.asciiValue!)

    let start = DispatchTime.now()
    guard send(fd, packet, packet.count, 0) == packet.count else { throw QueryError() }
    var buffer = [UInt8](repeating: 0, count: 65535)
    while DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds < 3_000_000_000 {
        let n = recv(fd, &buffer, buffer.count, 0)
        guard n > 0 else { break }
        if n >= 11, buffer[0..<4].elementsEqual("SAMP".utf8), buffer[10] == opcode.asciiValue! {
            let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            return (Array(buffer[11..<n]), Int(ms))
        }
    }
    throw QueryError()
}

private let queryQueue = DispatchQueue(label: "samp.query", attributes: .concurrent)

private func background<T>(_ work: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        queryQueue.async { continuation.resume(with: Result { try work() }) }
    }
}

func queryInfo(host: String, port: Int) async throws -> ServerInfo {
    try await background {
        let answer = try query(host: host, port: port, opcode: "i")
        var r = Reader(bytes: answer.data)
        let password = try r.int(1) != 0
        let players = try r.int(2)
        let maxPlayers = try r.int(2)
        let name = try r.string(lengthBytes: 4)
        let mode = try r.string(lengthBytes: 4)
        let language = try r.string(lengthBytes: 4)
        return ServerInfo(password: password, players: players, maxPlayers: maxPlayers,
                          name: name, mode: mode, language: language, ping: answer.ping)
    }
}

func queryPlayers(host: String, port: Int) async throws -> [Player] {
    try await background {
        var r = Reader(bytes: try query(host: host, port: port, opcode: "c").data)
        let count = try r.int(2)
        return try (0..<count).map { i in
            let name = try r.string(lengthBytes: 1)
            let score = Int(Int32(truncatingIfNeeded: try r.int(4)))
            return Player(id: i, name: name, score: score)
        }
    }
}
