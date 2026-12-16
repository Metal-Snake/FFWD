import AppKit
import VideoToolbox
// Dolby Vision in Matroska: the record is read from BlockAdditionMapping, profile 5 is described as 'dvh1' with it (IPT
// colour, owner relayed 2026-12-15: green and purple pictures), other profiles stay plain HEVC (their HDR10 picture), and
// VideoToolbox makes a session and decodes the first picture for each.
//   Bench/build-harness.sh dovitest && Bench/dovitest/dovitest plain.mkv dv5.mkv dv8.mkv
//   (dv5/dv8: an HEVC PQ MKV with a BlockAdditionMapping added; ffprobe shows the DOVI configuration record)
NSApplication.shared.setActivationPolicy(.prohibited)
var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failed += 1 } }
func fourCC(_ c: FourCharCode) -> String { String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: c >> $0) }, encoding: .ascii) ?? "?" }

for (path, want) in zip(CommandLine.arguments.dropFirst(), [nil, 5, 8] as [Int?]) {
    let name = (path as NSString).lastPathComponent
    guard let mkv = try? MKVFile(url: URL(fileURLWithPath: path)), let v = mkv.tracks.first(where: { $0.type == 1 }) else { check(false, "\(name) opens"); continue }
    check(v.doviProfile == want, "\(name): Dolby Vision profile \(want.map(String.init) ?? "none") read (\(v.doviProfile.map(String.init) ?? "none"), \(v.dovi?.atom ?? "-"))")
    guard let pk = mkv.packets[v.number], pk.count > 0 else { check(false, "\(name) has packets"); continue }
    let first = UnsafeRawBufferPointer(start: mkv.base + Int(pk[0].offset), count: Int(pk[0].size))
    guard let fmt = MKVCodecs.videoFormat(v, firstFrame: first) else { check(false, "\(name): a description"); continue }
    let f = DisplayTone.format(fmt)
    if let ix = MediaIndex(mkv: mkv) { check(ScrubEngine.canDecode(ix) && fourCC(CMFormatDescriptionGetMediaSubType(ix.format)) == fourCC(CMFormatDescriptionGetMediaSubType(fmt)), "\(name): the player's own table uses it and plays it on the hardware decoder") } else { check(false, "\(name): a frame table") }
    let sub = fourCC(CMFormatDescriptionGetMediaSubType(f))
    let atoms = CMFormatDescriptionGetExtension(f, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any] ?? [:]
    if want == 5 { check(sub == "dvh1" && atoms["dvcC"] != nil && atoms["hvcC"] != nil, "\(name): described as dvh1 with its dvcC and hvcC (\(sub), \(atoms.keys.sorted()))") }
    else { check(sub == "hvc1" && atoms["dvcC"] == nil && atoms["dvvC"] == nil, "\(name): plain HEVC, its HDR10 picture as the fallback (\(sub), \(atoms.keys.sorted()))") }
    // a session, and the first picture decoded through it
    var s: VTDecompressionSession?
    let made = VTDecompressionSessionCreate(allocator: nil, formatDescription: f, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &s)
    check(made == noErr && s != nil, "\(name): VideoToolbox makes a session (\(made))")
    guard let s else { continue }
    var bb: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: first.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: first.count, flags: 0, blockBufferOut: &bb)
    CMBlockBufferReplaceDataBytes(with: first.baseAddress!, blockBuffer: bb!, offsetIntoDestination: 0, dataLength: first.count)
    var sb: CMSampleBuffer?; var size = first.count
    CMSampleBufferCreateReady(allocator: nil, dataBuffer: bb, formatDescription: f, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb)
    var got: CVPixelBuffer?; var st: OSStatus = 0
    let r = VTDecompressionSessionDecodeFrame(s, sampleBuffer: sb!, flags: [], infoFlagsOut: nil) { status, _, img, _, _ in st = status; got = img }
    VTDecompressionSessionWaitForAsynchronousFrames(s)
    let tf = got.flatMap { CVBufferCopyAttachment($0, kCVImageBufferTransferFunctionKey, nil) as? String } ?? "-"
    if want == 5 && st != noErr { print("note  \(name): the Dolby Vision decoder refuses this picture (\(st)): made by hand, it carries no RPU (Dolby's per-frame metadata), which every real profile 5 file has. A real clip is the only full check.") }
    else { check(r == noErr && st == noErr && got != nil, "\(name): the first picture decodes (\(r)/\(st), \(got.map { "\(CVPixelBufferGetWidth($0))×\(CVPixelBufferGetHeight($0)) \(fourCC(CVPixelBufferGetPixelFormatType($0)))" } ?? "none"), transfer \(tf))") }
    VTDecompressionSessionInvalidate(s)
    // screenshots: Dolby Vision through the hardware decoder and the player's table; elsewhere the same frame as FFmpeg's
    if let ix = MediaIndex(mkv: mkv) {
        let dv = FFStill.isDolbyVision(ix.format)
        check(dv == (want == 5), "\(name): screenshots take the \(dv ? "hardware Dolby Vision" : "usual") route")
        let at = Double(ProcessInfo.processInfo.environment["DOVI_AT"] ?? "1") ?? 1
        let a = FFStill.frame(index: ix, at: at), b = FFStill.frame(url: URL(fileURLWithPath: path), at: at)
        if let dir = ProcessInfo.processInfo.environment["DOVI_OUT"] {        // the two screenshots, to look at
            for (img, tag) in [(a, "hardware"), (b, "ffmpeg")] {
                guard let img, let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/" + name + "-" + tag + ".png") as CFURL, "public.png" as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
            }
        }
        if want == 5 { print("note  \(name): hardware screenshot \(a == nil ? "refused (no RPU in this hand-made clip; the app then falls back to FFmpeg)" : "made")") }
        else if let a, let b {
            func px(_ i: CGImage) -> [UInt8] { let c = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 36)); return Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: 64 * 36 * 4)) }
            let pa = px(a), pb = px(b); let diff = zip(pa, pb).map { abs(Int($0) - Int($1)) }.reduce(0, +) / pa.count
            check(a.width == b.width && a.height == b.height && diff < 12, "\(name): the hardware screenshot matches FFmpeg's frame (\(a.width)×\(a.height), mean diff \(diff))")
        } else { check(false, "\(name): both screenshots made (\(a != nil), \(b != nil))") }
    }
    // what the info panel says
    var said = ""; var done = false
    Task { @MainActor in
        let info = await MediaInfo.load(URL(fileURLWithPath: path), mkv: mkv, decoder: "")
        said = info.sections.flatMap(\.rows).first { $0.0 == "Codec" }?.1 ?? ""; done = true
    }
    let end = Date().addingTimeInterval(10); while !done && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check(want.map { said.hasSuffix("Dolby Vision profile \($0)") } ?? !said.contains("Dolby"), "\(name): the info panel says \"\(said)\"")
}
print(failed == 0 ? "ALL OK" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
