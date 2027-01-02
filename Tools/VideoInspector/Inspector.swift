import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox
import AppKit

enum InspectionError: Error { case malformed, oversized, framework(Int32), missingImage }

struct ImageInspection: Codable, Sendable {
    let width: Int
    let height: Int
    let colors: [[Int]]
    let markerX: Int
    var nav4: [Int]? = nil
    var nav4Marker: Bool? = nil
}

final class DecodedResult: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<ImageInspection, InspectionError>?
    func set(_ result: Result<ImageInspection, InspectionError>) { lock.lock(); defer { lock.unlock() }; value = result }
    func get() -> Result<ImageInspection, InspectionError>? { lock.lock(); defer { lock.unlock() }; return value }
}

final class NavCounterResult: @unchecked Sendable {
    private let lock = NSLock()
    private var counter: UInt32?
    func set(_ value: UInt32) { lock.lock(); defer { lock.unlock() }; counter = value }
    func get() -> UInt32? { lock.lock(); defer { lock.unlock() }; return counter }
}

// Sample the interior of each cell to tolerate H.264 edge artifacts. Ambiguous
// or colored cells are rejected rather than guessed.
func inspectNavCounter(_ buffer: CVPixelBuffer) throws -> UInt32 {
    guard CVPixelBufferGetWidth(buffer) == 800, CVPixelBufferGetHeight(buffer) == 400,
          CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { throw InspectionError.malformed }
    try check(CVPixelBufferLockBaseAddress(buffer, .readOnly))
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw InspectionError.missingImage }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    guard stride >= 800 * 4 else { throw InspectionError.malformed }
    var bits: [UInt32] = []
    for cell in 0..<40 {
        let center = 40 + cell * 18 + 9
        var channels = [0, 0, 0], samples = 0
        for y in 366..<378 {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in (center - 3)..<(center + 3) {
                for channel in 0..<3 { channels[channel] += Int(row[x * 4 + channel]) }
                samples += 1
            }
        }
        let averages = channels.map { $0 / samples }
        guard let low = averages.min(), let high = averages.max(), high - low <= 45 else { throw InspectionError.malformed }
        if high <= 65 { bits.append(0) }
        else if low >= 190 { bits.append(1) }
        else { throw InspectionError.malformed }
    }
    guard Array(bits[0..<4]) == [1, 0, 1, 0] else { throw InspectionError.malformed }
    let counter = bits[4..<36].reduce(UInt32(0)) { ($0 << 1) | $1 }
    let checksum = bits[36..<40].reduce(UInt32(0)) { ($0 << 1) | $1 }
    let expected = (0..<8).reduce(UInt32(0)) { $0 ^ ((counter >> (4 * $1)) & 15) }
    guard counter != 0, checksum == expected else { throw InspectionError.malformed }
    return counter
}

func check(_ status: OSStatus) throws { if status != noErr { throw InspectionError.framework(status) } }

// Independent receiver parser: no encoder, protocol-core or fixture imports.
func splitNALs(_ bytes: [UInt8]) throws -> [[UInt8]] {
    func prefix(_ index: Int) -> Int {
        if index + 4 <= bytes.count, Array(bytes[index..<(index + 4)]) == [0, 0, 0, 1] { return 4 }
        if index + 3 <= bytes.count, Array(bytes[index..<(index + 3)]) == [0, 0, 1] { return 3 }
        return 0
    }
    var offset = 0, nals: [[UInt8]] = []
    while offset < bytes.count {
        let header = prefix(offset)
        guard header > 0 else { throw InspectionError.malformed }
        let start = offset + header
        offset = start
        while offset < bytes.count, prefix(offset) == 0 { offset += 1 }
        guard offset > start else { throw InspectionError.malformed }
        let nal = Array(bytes[start..<offset])
        guard nal[0] & 0x80 == 0, (1...23).contains(nal[0] & 31) else { throw InspectionError.malformed }
        nals.append(nal)
    }
    guard !nals.isEmpty else { throw InspectionError.malformed }
    return nals
}

func inspect(_ buffer: CVPixelBuffer, nav4: Bool = false) throws -> ImageInspection {
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    guard width >= 16, height >= 16, width <= 1920, height <= 1080,
          CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { throw InspectionError.malformed }
    try check(CVPixelBufferLockBaseAddress(buffer, .readOnly))
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw InspectionError.missingImage }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    func rgb(_ x: Int, _ y: Int) -> [Int] {
        let pixel = base.advanced(by: y * stride + x * 4).assumingMemoryBound(to: UInt8.self)
        return [Int(pixel[2]), Int(pixel[1]), Int(pixel[0])]
    }
    let colors = [rgb(width / 6, height / 3), rgb(width / 2, height / 3), rgb(width * 5 / 6, height / 3)]
    let markerX = (0..<width).first { rgb($0, height * 7 / 8).allSatisfy { $0 > 190 } } ?? -1
    var result = ImageInspection(width: width, height: height, colors: colors, markerX: markerX)
    if nav4 {
        guard width == 800, height == 400 else { throw InspectionError.malformed }
        // Sample a 5 × 5 lattice in each 25 × 25 block. Retain no source pixels.
        var grid: [Int] = []
        grid.reserveCapacity(512)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        for gy in 0..<16 {
            for gx in 0..<32 {
                let x0 = gx * width / 32, x1 = (gx + 1) * width / 32
                let y0 = gy * height / 16, y1 = (gy + 1) * height / 16
                var sum = 0
                for y in Swift.stride(from: y0 + 2, to: y1, by: 5) {
                    for x in Swift.stride(from: x0 + 2, to: x1, by: 5) {
                        let i = y * stride + x * 4
                        sum += 299 * Int(pixels[i + 2]) + 587 * Int(pixels[i + 1]) + 114 * Int(pixels[i])
                    }
                }
                grid.append(sum / 25_000)
            }
        }
        result.nav4 = grid
    }
    return result
}

final class ReceiverDecoder {
    var session: VTDecompressionSession?
    var format: CMVideoFormatDescription?
    var sps: [UInt8] = [], pps: [UInt8] = []
    var keyframes = 0
    var profile = 0, level = 0

    func decode(_ bytes: [UInt8], sequence: Int, preview: PreviewMailbox? = nil,
                navCounter: NavCounterResult? = nil, nav4: Bool = false) throws -> ImageInspection {
        let nals = try splitNALs(bytes)
        let nextSPS = nals.first { $0[0] & 31 == 7 }
        let nextPPS = nals.first { $0[0] & 31 == 8 }
        let keyframe = nals.contains { $0[0] & 31 == 5 }
        if keyframe {
            guard let nextSPS, let nextPPS, nextSPS.count >= 4 else { throw InspectionError.malformed }
            let types = nals.map { $0[0] & 31 }
            guard let firstSPS = types.firstIndex(of: 7), let firstPPS = types.firstIndex(of: 8),
                  let firstSlice = types.firstIndex(where: { $0 == 1 || $0 == 5 }),
                  firstSPS < firstPPS, firstPPS < firstSlice, types[firstSlice] == 5 else { throw InspectionError.malformed }
            keyframes += 1; profile = Int(nextSPS[1]); level = Int(nextSPS[3])
            if session == nil || nextSPS != sps || nextPPS != pps {
                if let session { VTDecompressionSessionInvalidate(session) }
                session = nil; sps = nextSPS; pps = nextPPS
                var description: CMVideoFormatDescription?
                let status = sps.withUnsafeBufferPointer { first in
                    pps.withUnsafeBufferPointer { second in
                        let pointers = [first.baseAddress!, second.baseAddress!]
                        let sizes = [first.count, second.count]
                        return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault,
                            parameterSetCount: 2, parameterSetPointers: pointers, parameterSetSizes: sizes,
                            nalUnitHeaderLength: 4, formatDescriptionOut: &description)
                    }
                }
                try check(status)
                guard let description else { throw InspectionError.malformed }
                let dimensions = CMVideoFormatDescriptionGetDimensions(description)
                guard (16...1920).contains(dimensions.width), (16...1080).contains(dimensions.height) else { throw InspectionError.oversized }
                format = description
                let attributes = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA] as CFDictionary
                try check(VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: description,
                    decoderSpecification: nil, imageBufferAttributes: attributes, outputCallback: nil,
                    decompressionSessionOut: &session))
            }
        }
        guard let session, let format else { throw InspectionError.malformed }
        var avcc = Data()
        for nal in nals where ![7, 8].contains(nal[0] & 31) {
            let length = UInt32(nal.count)
            avcc.append(contentsOf: [UInt8(truncatingIfNeeded: length >> 24), UInt8(truncatingIfNeeded: length >> 16),
                                    UInt8(truncatingIfNeeded: length >> 8), UInt8(truncatingIfNeeded: length)])
            avcc.append(contentsOf: nal)
        }
        guard !avcc.isEmpty else { throw InspectionError.malformed }
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: avcc.count,
            flags: 0, blockBufferOut: &block))
        guard let block else { throw InspectionError.malformed }
        try check(avcc.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: avcc.count) })
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                       presentationTimeStamp: CMTime(value: Int64(sequence), timescale: 30), decodeTimeStamp: .invalid)
        var size = avcc.count
        try check(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
            sampleSizeArray: &size, sampleBufferOut: &sample))
        guard let sample else { throw InspectionError.malformed }
        let result = DecodedResult()
        try check(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            guard status == noErr else { result.set(.failure(.framework(status))); return }
            guard let image else { result.set(.failure(.missingImage)); return }
            do {
                var inspection = try inspect(image, nav4: nav4)
                if nav4 { inspection.nav4Marker = (try? inspectNavCounter(image)) != nil }
                if let navCounter { navCounter.set(try inspectNavCounter(image)) }
                guard preview == nil || (inspection.width == 800 && inspection.height == (navCounter == nil ? 384 : 400)) else { throw InspectionError.malformed }
                preview?.offer(image)
                result.set(.success(inspection))
            }
            catch let error as InspectionError { result.set(.failure(error)) }
            catch { result.set(.failure(.malformed)) }
        })
        try check(VTDecompressionSessionWaitForAsynchronousFrames(session))
        guard let output = result.get() else { throw InspectionError.missingImage }
        return try output.get()
    }

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }
}

// Read one bounded length-prefixed access unit at a time. EOF is clean only
// between packets, after at least one successfully decoded card.
func runNavInspection(preview: PreviewMailbox? = nil) throws {
    func exact(_ count: Int, allowEOF: Bool = false) throws -> Data? {
        var data = Data()
        while data.count < count {
            guard let chunk = try FileHandle.standardInput.read(upToCount: count - data.count), !chunk.isEmpty else {
                if allowEOF && data.isEmpty { return nil }
                throw InspectionError.malformed
            }
            data.append(chunk)
        }
        return data
    }
    struct NavSummary: Encodable { let counter: UInt32 }
    let decoder = ReceiverDecoder()
    var sequence = 0
    while let header = try exact(4, allowEOF: true) {
        let length = (0..<4).reduce(0) { $0 | Int(header[$1]) << (8 * $1) }
        guard sequence < Int.max, (1...1_048_576).contains(length), let bytes = try exact(length) else {
            throw InspectionError.malformed
        }
        let counter = NavCounterResult()
        _ = try autoreleasepool { try decoder.decode(Array(bytes), sequence: sequence, preview: preview, navCounter: counter) }
        guard let value = counter.get() else { throw InspectionError.missingImage }
        let output = try JSONEncoder().encode(NavSummary(counter: value))
        try FileHandle.standardOutput.write(contentsOf: output + Data([10]))
        sequence += 1
    }
    guard sequence > 0 else { throw InspectionError.malformed }
}

func runInspection(preview: PreviewMailbox? = nil) throws {
    if CommandLine.arguments.contains("--capture") {
        func exact(_ count: Int, allowEOF: Bool = false) throws -> Data? {
            var data = Data()
            while data.count < count {
                guard let bytes = try FileHandle.standardInput.read(upToCount: count - data.count), !bytes.isEmpty else {
                    if allowEOF && data.isEmpty { return nil }
                    throw InspectionError.malformed
                }
                data.append(bytes)
            }
            return data
        }
        let decoder = ReceiverDecoder()
        var count = 0
        struct CaptureSummary: Encodable { let decoded: Int; let width: Int; let height: Int }
        struct FixtureSummary: Encodable { let decoded: Int; let width: Int; let height: Int; let colors: [[Int]] }
        while let header = try exact(4, allowEOF: true) {
            let length = (0..<4).reduce(0) { $0 | Int(header[$1]) << (8 * $1) }
            guard count < 1800, (1...1_048_576).contains(length), let bytes = try exact(length) else { throw InspectionError.oversized }
            let image = try autoreleasepool { try decoder.decode(Array(bytes), sequence: count, preview: preview) }
            guard image.width == 800, image.height == 384 else { throw InspectionError.malformed }
            count += 1
            let output: Data
            if CommandLine.arguments.contains("--fixture") {
                output = try JSONEncoder().encode(FixtureSummary(decoded: count, width: image.width, height: image.height, colors: image.colors))
            } else {
                output = try JSONEncoder().encode(CaptureSummary(decoded: count, width: image.width, height: image.height))
            }
            try FileHandle.standardOutput.write(contentsOf: output + Data([10]))
        }
        guard count > 0 else { throw InspectionError.missingImage }
        return
    }
    let nav4 = CommandLine.arguments.contains("--nav4")
    var input = Data()
    while let chunk = try FileHandle.standardInput.read(upToCount: 65_536), !chunk.isEmpty {
        guard chunk.count <= 16_777_216 - input.count else { throw InspectionError.oversized }
        input.append(chunk)
    }
    let decoder = ReceiverDecoder()
    var offset = 0, images: [ImageInspection] = []
    while offset < input.count {
        guard input.count - offset >= 4, images.count < (nav4 ? 64 : 120) else { throw InspectionError.malformed }
        let length = (0..<4).reduce(0) { $0 | Int(input[offset + $1]) << (8 * $1) }
        offset += 4
        guard length > 0, length <= 1_048_576, length <= input.count - offset else { throw InspectionError.malformed }
        images.append(try autoreleasepool { try decoder.decode(Array(input[offset..<(offset + length)]), sequence: images.count, nav4: nav4) })
        offset += length
    }
    guard !images.isEmpty else { throw InspectionError.malformed }
    struct Summary: Encodable { let result = "PASS"; let images: [ImageInspection]; let keyframes: Int; let profile: Int; let level: Int }
    let output = try JSONEncoder().encode(Summary(images: images, keyframes: decoder.keyframes, profile: decoder.profile, level: decoder.level))
    print(String(decoding: output, as: UTF8.self))
}

@main
struct VideoInspectorMain {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--nav4") {
            guard Array(CommandLine.arguments.dropFirst()) == ["--nav4"] else {
                FileHandle.standardError.write(Data("INSPECTOR FAIL: invalid navigation options\n".utf8)); exit(1)
            }
            do { try runInspection() }
            catch { print("INSPECTOR FAIL: malformed or undecodable video"); exit(1) }
        } else if CommandLine.arguments.contains("--nav-0") {
            let options = Array(CommandLine.arguments.dropFirst())
            guard options == ["--nav-0"] || options == ["--nav-0", "--preview"] || options == ["--preview", "--nav-0"] else {
                FileHandle.standardError.write(Data("INSPECTOR FAIL: invalid navigation options\n".utf8)); exit(1)
            }
            if options.contains("--preview") {
                let mailbox = PreviewMailbox()
                let preview = LivePreview(mailbox: mailbox, height: 400) { exit($0) }
                preview.start()
                DispatchQueue(label: "org.opencfmoto.inspector-input").async {
                    do { try runNavInspection(preview: mailbox); mailbox.finish(0) }
                    catch {
                        FileHandle.standardError.write(Data("INSPECTOR FAIL: malformed or undecodable navigation video\n".utf8))
                        mailbox.finish(1)
                    }
                }
                NSApplication.shared.run()
                preview.shutdown(1)
            } else {
                do { try runNavInspection() }
                catch {
                    FileHandle.standardError.write(Data("INSPECTOR FAIL: malformed or undecodable navigation video\n".utf8)); exit(1)
                }
            }
        } else if CommandLine.arguments.contains("--preview") {
            guard CommandLine.arguments.contains("--capture"), !CommandLine.arguments.contains("--fixture") else {
                print("INSPECTOR FAIL: preview requires capture without fixture output")
                exit(1)
            }
            let mailbox = PreviewMailbox()
            let preview = LivePreview(mailbox: mailbox) { exit($0) }
            preview.start()
            DispatchQueue(label: "org.opencfmoto.inspector-input").async {
                do { try runInspection(preview: mailbox); mailbox.finish(0) }
                catch { mailbox.finish(1) }
            }
            NSApplication.shared.run()
            preview.shutdown(1)
        } else {
            do { try runInspection() }
            catch { print("INSPECTOR FAIL: malformed or undecodable video"); exit(1) }
        }
    }
}
