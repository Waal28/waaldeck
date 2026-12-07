import Foundation

struct PtyOscMarker {
    let kind: String
    let exitCode: Int32?
}

/// Incremental UTF-8 decoder and OSC 777 (`exec` / `idle`) marker extractor for PTY byte streams.
final class PtyStreamParser: @unchecked Sendable {
    private static let oscPrefix = "\u{1B}]777;waaldeck;"
    private static let oscRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\x1B\]777;waaldeck;(exec|idle)(?:;(-?\d+))?\x07"#,
        options: []
    )

    private var utf8PendingBytes: [UInt8] = []
    private var oscRemainder = ""

    func reset() {
        utf8PendingBytes.removeAll(keepingCapacity: false)
        oscRemainder = ""
    }

    /// Buffers partial UTF-8/OSC tails and returns displayable text paired with extracted markers.
    func consume(_ slice: ArraySlice<UInt8>) -> (output: String, markers: [PtyOscMarker]) {
        var bytes = utf8PendingBytes
        bytes.append(contentsOf: slice)

        let splitIdx = safeUtf8PrefixLength(bytes)
        if splitIdx < bytes.count {
            utf8PendingBytes = Array(bytes[splitIdx..<bytes.count])
        } else {
            utf8PendingBytes.removeAll(keepingCapacity: true)
        }

        let decoded = String(decoding: bytes[0..<splitIdx], as: UTF8.self)
        let combined = oscRemainder + decoded
        oscRemainder = ""

        var processUpTo = combined.endIndex
        if let lastEsc = combined.lastIndex(of: "\u{1B}") {
            let dist = combined.distance(from: lastEsc, to: combined.endIndex)
            if dist <= 128 {
                let tail = String(combined[lastEsc...])
                let looksLikePrefix =
                    Self.oscPrefix.hasPrefix(tail) ||
                    (tail.hasPrefix(Self.oscPrefix) && !tail.contains("\u{07}"))
                if looksLikePrefix {
                    oscRemainder = tail
                    processUpTo = lastEsc
                }
            }
        }

        let segment = String(combined[..<processUpTo])
        guard !segment.isEmpty else { return ("", []) }
        return extractMarkers(from: segment)
    }

    private func extractMarkers(from segment: String) -> (output: String, markers: [PtyOscMarker]) {
        guard let regex = Self.oscRegex else {
            return (segment, [])
        }

        let nsSegment = segment as NSString
        let fullRange = NSRange(location: 0, length: nsSegment.length)
        let matches = regex.matches(in: segment, options: [], range: fullRange)
        guard !matches.isEmpty else {
            return (segment, [])
        }

        var builder = ""
        var markers: [PtyOscMarker] = []
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                builder += nsSegment.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let kind = nsSegment.substring(with: match.range(at: 1))
            var code: Int32?
            if match.range(at: 2).location != NSNotFound {
                code = Int32(nsSegment.substring(with: match.range(at: 2)))
            }
            markers.append(PtyOscMarker(kind: kind, exitCode: code))
            cursor = match.range.location + match.range.length
        }

        if cursor < nsSegment.length {
            builder += nsSegment.substring(from: cursor)
        }
        return (builder, markers)
    }

    /// Ensures we do not split a multi-byte UTF-8 sequence across PTY read chunks.
    private func safeUtf8PrefixLength(_ bytes: [UInt8]) -> Int {
        let count = bytes.count
        guard count > 0 else { return 0 }
        let checkLimit = min(3, count)
        for back in 1...checkLimit {
            let idx = count - back
            let b = bytes[idx]
            if b < 0x80 {
                return count
            }
            if b >= 0xC0 {
                let expectedLen: Int
                if (b & 0xE0) == 0xC0 {
                    expectedLen = 2
                } else if (b & 0xF0) == 0xE0 {
                    expectedLen = 3
                } else if (b & 0xF8) == 0xF0 {
                    expectedLen = 4
                } else {
                    return count
                }
                return (back < expectedLen) ? idx : count
            }
        }
        return count
    }
}
