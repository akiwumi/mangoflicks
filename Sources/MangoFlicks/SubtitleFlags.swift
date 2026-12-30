import Foundation

/// Sets how Apple's players treat the text subtitle tracks of a finished .m4v, by changing single
/// bytes in place (nothing moves and nothing is re-encoded).
///
/// ffmpeg always switches the first subtitle track on. Apple's players offer every track as both
/// "English" and "English Forced", and take a switched-on track to mean the forced one, which shows
/// no text for ordinary subtitles. So every track is switched off (it can still be chosen in the
/// subtitle menu), and tracks that really are forced get the flag that says so.
enum SubtitleFlags {
    /// `forced` says for each subtitle track, in file order, whether it's a forced one.
    /// Returns how many subtitle tracks there are.
    @discardableResult
    static func apply(to file: URL, forced: [Bool]) throws -> Int {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        guard let (start, moov) = try readMoov(handle) else { return 0 }
        var n = 0
        for trak in boxes(in: moov, 0..<moov.count) where trak.type == "trak" {
            guard let mdia = child("mdia", of: trak, in: moov),
                  let hdlr = child("hdlr", of: mdia, in: moov), hdlr.body.count >= 12,
                  fourCC(moov, hdlr.body.lowerBound + 8) == "sbtl" else { continue }
            // tkhd: version, then three bytes of flags. The lowest bit is "track enabled".
            if let tkhd = child("tkhd", of: trak, in: moov), tkhd.body.count >= 4 {
                let at = tkhd.body.lowerBound + 3
                try write([moov[at] & ~1], at: start + UInt64(at), handle)
            }
            // stsd: version, count, then the tx3g entry (size, type, 8 bytes) and its display flags.
            if n < forced.count, let minf = child("minf", of: mdia, in: moov),
               let stbl = child("stbl", of: minf, in: moov), let stsd = child("stsd", of: stbl, in: moov),
               stsd.body.count >= 28, fourCC(moov, stsd.body.lowerBound + 12) == "tx3g" {
                let at = stsd.body.lowerBound + 24
                // 0x80000000: every line in this track is forced.
                try write([forced[n] ? moov[at] | 0x80 : moov[at] & 0x3F], at: start + UInt64(at), handle)
            }
            n += 1
        }
        try handle.synchronize()
        return n
    }

    private struct Box {
        let type: String
        let body: Range<Int>
    }

    /// The contents of the moov box and where they start in the file.
    private static func readMoov(_ handle: FileHandle) throws -> (UInt64, [UInt8])? {
        let end = try handle.seekToEnd()
        var at: UInt64 = 0
        while at + 8 <= end {
            try handle.seek(toOffset: at)
            let head = [UInt8](try handle.read(upToCount: 16) ?? Data())
            guard head.count >= 8 else { return nil }
            var size = UInt64(number(head, 0))
            var header: UInt64 = 8
            if size == 1, head.count == 16 {
                size = UInt64(number(head, 8)) << 32 | UInt64(number(head, 12))
                header = 16
            } else if size == 0 {
                size = end - at
            }
            guard size >= header, size <= end - at else { return nil }
            if fourCC(head, 4) == "moov" {
                try handle.seek(toOffset: at + header)
                let body = [UInt8](try handle.read(upToCount: Int(size - header)) ?? Data())
                return UInt64(body.count) == size - header ? (at + header, body) : nil
            }
            at += size
        }
        return nil
    }

    private static func boxes(in d: [UInt8], _ range: Range<Int>) -> [Box] {
        var out: [Box] = []
        var at = range.lowerBound
        while at + 8 <= range.upperBound {
            let size = Int(number(d, at))
            guard size >= 8, at + size <= range.upperBound else { break }
            out.append(Box(type: fourCC(d, at + 4), body: (at + 8)..<(at + size)))
            at += size
        }
        return out
    }

    private static func child(_ type: String, of box: Box, in d: [UInt8]) -> Box? {
        boxes(in: d, box.body).first { $0.type == type }
    }

    private static func number(_ d: [UInt8], _ at: Int) -> UInt32 {
        d[at..<(at + 4)].reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func fourCC(_ d: [UInt8], _ at: Int) -> String {
        String(decoding: d[at..<(at + 4)], as: UTF8.self)
    }

    private static func write(_ bytes: [UInt8], at offset: UInt64, _ handle: FileHandle) throws {
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: Data(bytes))
    }
}
