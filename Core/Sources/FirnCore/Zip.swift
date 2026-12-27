import Foundation

/// Reads ZIP archives. Small and without dependencies, because the core also runs where Apple's Compression does not.
public enum Zip {
    public struct Entry { public let name: String; let method: Int; let start: Int; let packed: Int; let size: Int }
    public enum Failure: Error { case damaged }
    /// Nothing a ski day needs is larger; guards against archives that unpack without end.
    static let limit = 200_000_000

    public static func entries(_ d: [UInt8]) throws -> [Entry] {
        func u16(_ o: Int) throws -> Int { guard o >= 0, o + 2 <= d.count else { throw Failure.damaged }; return Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32(_ o: Int) throws -> Int { try u16(o) | u16(o + 2) << 16 }
        guard d.count >= 22 else { throw Failure.damaged }
        var e = d.count - 22
        while e >= 0 && !(d[e] == 0x50 && d[e + 1] == 0x4b && d[e + 2] == 5 && d[e + 3] == 6) { e -= 1 }
        guard e >= 0 else { throw Failure.damaged }
        var o = try u32(e + 16), out: [Entry] = []
        for _ in 0..<(try u16(e + 10)) {
            guard try u32(o) == 0x02014b50 else { throw Failure.damaged }
            let n = try u16(o + 28), local = try u32(o + 42)
            guard o + 46 + n <= d.count else { throw Failure.damaged }
            let name = String(decoding: d[(o + 46)..<(o + 46 + n)], as: UTF8.self)
            let start = try local + 30 + u16(local + 26) + u16(local + 28)
            out.append(Entry(name: name, method: try u16(o + 10), start: start, packed: try u32(o + 20), size: try u32(o + 24)))
            o += try 46 + n + u16(o + 30) + u16(o + 32)
        }
        return out
    }

    public static func read(_ e: Entry, _ d: [UInt8]) throws -> [UInt8] {
        guard e.start + e.packed <= d.count, e.size <= limit else { throw Failure.damaged }
        let part = Array(d[e.start..<(e.start + e.packed)])
        switch e.method {
        case 0: return part
        case 8: return try inflate(part, size: e.size)
        default: throw Failure.damaged
        }
    }

    private struct Huffman {
        var count = [Int](repeating: 0, count: 16), symbol: [Int]
        init(_ lengths: ArraySlice<Int>) {
            symbol = [Int](repeating: 0, count: lengths.count)
            for l in lengths { count[l] += 1 }
            count[0] = 0
            var offs = [Int](repeating: 0, count: 16)
            for i in 1..<15 { offs[i + 1] = offs[i] + count[i] }
            for (s, l) in lengths.enumerated() where l > 0 { symbol[offs[l]] = s; offs[l] += 1 }
        }
    }

    static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    static func inflate(_ d: [UInt8], size: Int) throws -> [UInt8] {
        var out: [UInt8] = [], pos = 0, hold = 0, have = 0
        out.reserveCapacity(size)
        func bits(_ n: Int) throws -> Int {
            while have < n { guard pos < d.count else { throw Failure.damaged }; hold |= Int(d[pos]) << have; pos += 1; have += 8 }
            let v = hold & ((1 << n) - 1); hold >>= n; have -= n
            return v
        }
        func decode(_ h: Huffman) throws -> Int {
            var code = 0, first = 0, index = 0
            for l in 1...15 {
                code |= try bits(1)
                let c = h.count[l]
                if code - c < first { return h.symbol[index + code - first] }
                index += c; first = (first + c) << 1; code <<= 1
            }
            throw Failure.damaged
        }
        var final = false
        while !final {
            final = try bits(1) == 1
            switch try bits(2) {
            case 0:
                hold = 0; have = 0
                guard pos + 4 <= d.count else { throw Failure.damaged }
                let n = Int(d[pos]) | Int(d[pos + 1]) << 8; pos += 4
                guard pos + n <= d.count else { throw Failure.damaged }
                out += d[pos..<(pos + n)]; pos += n
            case let type where type < 3:
                var lit: Huffman, dist: Huffman
                if type == 1 {
                    let l = [Int](repeating: 8, count: 144) + [Int](repeating: 9, count: 112) + [Int](repeating: 7, count: 24) + [Int](repeating: 8, count: 8)
                    lit = Huffman(l[...]); dist = Huffman([Int](repeating: 5, count: 30)[...])
                } else {
                    let nl = try bits(5) + 257, nd = try bits(5) + 1, nc = try bits(4) + 4
                    var l = [Int](repeating: 0, count: 19)
                    for i in 0..<nc { l[[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15][i]] = try bits(3) }
                    let codes = Huffman(l[...])
                    l = []
                    while l.count < nl + nd {
                        let s = try decode(codes)
                        if s < 16 { l.append(s); continue }
                        guard s > 16 || !l.isEmpty else { throw Failure.damaged }
                        let v = s == 16 ? l.last! : 0
                        l += [Int](repeating: v, count: s == 16 ? try bits(2) + 3 : s == 17 ? try bits(3) + 3 : try bits(7) + 11)
                    }
                    guard l.count == nl + nd else { throw Failure.damaged }
                    lit = Huffman(l[0..<nl]); dist = Huffman(l[nl...])
                }
                while true {
                    let s = try decode(lit)
                    if s < 256 { out.append(UInt8(s)); continue }
                    if s == 256 { break }
                    guard s - 257 < 29 else { throw Failure.damaged }
                    let n = try lengthBase[s - 257] + bits(lengthExtra[s - 257]), q = try decode(dist)
                    guard q < 30 else { throw Failure.damaged }
                    let back = try distBase[q] + bits(distExtra[q])
                    guard back <= out.count, out.count + n <= limit else { throw Failure.damaged }
                    for _ in 0..<n { out.append(out[out.count - back]) }
                }
            default: throw Failure.damaged
            }
        }
        return out
    }
}
