import Foundation
import CoreVideo
import Metal
import CFFmpeg

/// Dolby Vision profile 5 pictures that FFmpeg decodes (TS and other files FFWD's own players don't take): their base layer is
/// IPT colour, not Y'CbCr, so shown as it is the picture comes out green and purple (issue 7). FFmpeg reads the RPU that comes
/// with every picture (a reshaping curve per component and two matrices); `DoviMapper` applies it on the GPU the way libplacebo
/// does (mpv, IINA) and hands on an ordinary HDR10 picture: PQ, BT.2020, 10-bit 4:2:0, which every later step already knows.
/// Other profiles (8.x: an HDR10 or HLG base layer) are left as they are.
final class DoviMapper {
    /// Set on every picture `map` makes: stills (`FFStill.image`, `FFThumbnailer`) map such a picture to SDR themselves,
    /// since macOS's own HDR-to-SDR conversion of a still is dark. On screen it is HDR10 like any other: macOS shows it in
    /// Default, `VividRenderer` maps it in Vivid (owner 2026-12-17: keep the Default/Vivid split for Dolby Vision too).
    static let mark = "FFWDDolbyVisionMapped" as CFString
    static func marked(_ px: CVPixelBuffer) -> Bool { CVBufferCopyAttachment(px, mark, nil) != nil }
    /// `FFWD_NO_DOVI=1`: pictures as decoded (tests compare with and without).
    static let off = ProcessInfo.processInfo.environment["FFWD_NO_DOVI"] == "1"
    /// Whether a stream's configuration record says profile 5 (no compatible base layer). Without a record the picture's own
    /// RPU decides (`isIPT`).
    static func isProfile5(_ par: UnsafeMutablePointer<AVCodecParameters>) -> Bool? {
        let p = par.pointee
        guard let sd = av_packet_side_data_get(p.coded_side_data, p.nb_coded_side_data, AV_PKT_DATA_DOVI_CONF),
              Int(sd.pointee.size) >= MemoryLayout<AVDOVIDecoderConfigurationRecord>.size else { return nil }
        let r = UnsafeRawPointer(sd.pointee.data).assumingMemoryBound(to: AVDOVIDecoderConfigurationRecord.self).pointee
        return r.dv_profile == 5 || (r.dv_bl_signal_compatibility_id == 0 && r.dv_profile != 7)
    }

    /// The picture's RPU, flattened for the shader (layout in `shader`), or nil when it has none or isn't IPT.
    static func params(_ frame: UnsafePointer<AVFrame>, profile5: Bool?) -> [Float]? {
        guard let sd = av_frame_get_side_data(frame, AV_FRAME_DATA_DOVI_METADATA) else { return nil }
        let meta = UnsafeRawPointer(sd.pointee.data).assumingMemoryBound(to: AVDOVIMetadata.self)
        let hdr = av_dovi_get_header(meta).pointee, map = av_dovi_get_mapping(meta).pointee, col = av_dovi_get_color(meta).pointee
        guard profile5 ?? (col.signal_color_space == 2) else { return nil }       // 2: IPT
        guard hdr.bl_bit_depth >= 8, hdr.bl_bit_depth <= 16, hdr.coef_log2_denom <= 32 else { return nil }
        var out = [Float](repeating: 0, count: 3 * 226 + 24)
        let pivotScale = 1 / Double(1 << Int(hdr.bl_bit_depth)), coef = 1 / pow(2.0, Double(hdr.coef_log2_denom))
        withUnsafeBytes(of: map.curves) { raw in
            let curves = raw.bindMemory(to: AVDOVIReshapingCurve.self)
            for c in 0..<3 {
                let cv = curves[c], b = c * 226, n = min(9, max(2, Int(cv.num_pivots)))
                withUnsafeBytes(of: cv.pivots) { pv in let p = pv.bindMemory(to: UInt16.self); for i in 0..<n { out[b + i] = Float(Double(p[i]) * pivotScale) } }
                out[b + 9] = Float(n)
                withUnsafeBytes(of: cv.mapping_idc) { m in
                    let mi = m.bindMemory(to: AVDOVIMappingMethod.self)
                    withUnsafeBytes(of: cv.poly_order) { po in
                    withUnsafeBytes(of: cv.poly_coef) { pc in
                    withUnsafeBytes(of: cv.mmr_order) { mo in
                    withUnsafeBytes(of: cv.mmr_constant) { mk in
                    withUnsafeBytes(of: cv.mmr_coef) { mc in
                        let pOrd = po.bindMemory(to: UInt8.self), pCo = pc.bindMemory(to: Int64.self)
                        let mOrd = mo.bindMemory(to: UInt8.self), mK = mk.bindMemory(to: Int64.self), mCo = mc.bindMemory(to: Int64.self)
                        for i in 0..<(n - 1) {
                            let mmr = mi[i] == AV_DOVI_MAPPING_MMR
                            out[b + 10 + i] = mmr ? 1 : 0
                            if mmr {
                                let o = min(3, max(1, Int(mOrd[i])))
                                out[b + 42 + i] = Float(o)
                                out[b + 50 + i] = Float(Double(mK[i]) * coef)
                                for j in 0..<o { for k in 0..<7 { out[b + 58 + i * 21 + j * 7 + k] = Float(Double(mCo[i * 21 + j * 7 + k]) * coef) } }
                            } else {
                                for k in 0...min(2, Int(pOrd[i])) { out[b + 18 + i * 3 + k] = Float(Double(pCo[i * 3 + k]) * coef) }
                            }
                        }
                    } } } } }
                }
            }
        }
        // matrices: Y'CbCr-like → PQ "RGB" (after taking off the offset), then PQ → linear, then the RPU's LMS matrix followed by
        // BT.2020's LMS → RGB (Hunt-Pointer-Estevez, no crosstalk, as FFmpeg's header and libplacebo have it), folded into one
        func q(_ r: AVRational) -> Double { r.den == 0 ? 0 : Double(r.num) / Double(r.den) }
        var nl = [Double](repeating: 0, count: 9), lm = [Double](repeating: 0, count: 9), off = [Double](repeating: 0, count: 3)
        withUnsafeBytes(of: col.ycc_to_rgb_matrix) { m in let r = m.bindMemory(to: AVRational.self); for i in 0..<9 { nl[i] = q(r[i]) } }
        withUnsafeBytes(of: col.rgb_to_lms_matrix) { m in let r = m.bindMemory(to: AVRational.self); for i in 0..<9 { lm[i] = q(r[i]) } }
        withUnsafeBytes(of: col.ycc_to_rgb_offset) { m in let r = m.bindMemory(to: AVRational.self); for i in 0..<3 { off[i] = q(r[i]) } }
        let lin = mul(lms2rgb2020, lm)
        let b = 3 * 226
        for i in 0..<3 { out[b + i] = Float(off[i]) }
        for i in 0..<9 { out[b + 3 + i] = Float(nl[i]); out[b + 12 + i] = Float(lin[i]) }
        // the master's range (12-bit PQ codes), for the HDR10 metadata on the result: without it macOS assumes a far brighter
        // master and compresses the picture (measured: the result came out about a third darker than Apple's own decode)
        out[b + 21] = Float(nits(Double(col.source_max_pq) / 4095)); out[b + 22] = Float(nits(Double(col.source_min_pq) / 4095))
        return out
    }

    private static func nits(_ e: Double) -> Double {
        let p = pow(min(max(e, 0), 1), 1 / 78.84375)
        return 10000 * pow(max(p - 0.8359375, 0) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125)
    }
    private static func mul(_ a: [Double], _ b: [Double]) -> [Double] {
        var o = [Double](repeating: 0, count: 9)
        for r in 0..<3 { for c in 0..<3 { o[r * 3 + c] = (0..<3).reduce(0) { $0 + a[r * 3 + $1] * b[$1 * 3 + c] } } }
        return o
    }
    private static func inverse(_ m: [Double]) -> [Double] {
        let a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5], g = m[6], h = m[7], i = m[8]
        let A = e * i - f * h, B = -(d * i - f * g), C = d * h - e * g
        let det = a * A + b * B + c * C
        return [A, -(b * i - c * h), b * f - c * e, B, a * i - c * g, -(a * f - c * d), C, -(a * h - b * g), a * e - b * d].map { $0 / det }
    }
    /// BT.2020 linear RGB ← LMS: the inverse of Hunt-Pointer-Estevez (D65) × BT.2020's RGB → XYZ.
    private static let lms2rgb2020: [Double] = {
        let hpe: [Double] = [0.40024, 0.70760, -0.08081, -0.22630, 1.16532, 0.04570, 0, 0, 0.91822]
        let rgb2xyz: [Double] = [0.636958048301291, 0.144616903586208, 0.168880975164172,
                                 0.262700212011267, 0.677998071518871, 0.059301716469862,
                                 0, 0.028072693049087, 1.060985057710791]
        return inverse(mul(hpe, rgb2xyz))
    }()

    private static let shared: (MTLDevice, MTLCommandQueue, MTLComputePipelineState)? = {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(),
              let lib = try? d.makeLibrary(source: shader, options: nil), let f = lib.makeFunction(name: "dovi"),
              let p = try? d.makeComputePipelineState(function: f) else { return nil }
        return (d, q, p)
    }()
    private var cache: CVMetalTextureCache?
    private var pool: CVPixelBufferPool?, poolKey = (0, 0)

    /// `px`: the base layer as FFmpeg decoded it, 10-bit 4:2:0 (P010, the codes as they are). Nil if anything fails.
    func map(_ px: CVPixelBuffer, _ p: [Float]) -> CVPixelBuffer? {
        guard let (dev, queue, pipe) = Self.shared else { return nil }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        if cache == nil { CVMetalTextureCacheCreate(nil, nil, dev, nil, &cache) }
        if pool == nil || poolKey != (w, h) {
            let attrs = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h,
                         kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary
            pool = nil; CVPixelBufferPoolCreate(nil, nil, attrs, &pool); poolKey = (w, h)
        }
        var o: CVPixelBuffer?
        guard let cache, let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &o) == kCVReturnSuccess, let out = o else { return nil }
        func tex(_ b: CVPixelBuffer, _ plane: Int, _ f: MTLPixelFormat) -> MTLTexture? {
            var t: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil, cache, b, nil, f, CVPixelBufferGetWidthOfPlane(b, plane), CVPixelBufferGetHeightOfPlane(b, plane), plane, &t)
            return t.flatMap(CVMetalTextureGetTexture)
        }
        guard let sy = tex(px, 0, .r16Unorm), let sc = tex(px, 1, .rg16Unorm), let dy = tex(out, 0, .r16Unorm), let dc = tex(out, 1, .rg16Unorm),
              let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return nil }
        enc.setComputePipelineState(pipe); enc.setTextures([sy, sc, dy, dc], range: 0..<4)
        p.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        enc.dispatchThreadgroups(MTLSize(width: (dc.width + 15) / 16, height: (dc.height + 15) / 16, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        guard cb.status == .completed else { return nil }
        for (k, v) in [(kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020), (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020),
                       (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ)] {
            CVBufferSetAttachment(out, k, v, .shouldPropagate)
        }
        // HDR10 metadata from the RPU: content light level (MaxCLL, MaxFALL unknown) and a BT.2020 master of that range,
        // big-endian as ST 2086 and CTA-861.3 have it (chromaticities in 0.00002, luminance in 0.0001 cd/m²)
        let hi = Double(p[3 * 226 + 21]), lo = Double(p[3 * 226 + 22])
        if hi > 0 {
            func be16(_ v: Double) -> [UInt8] { let u = UInt16(clamping: Int(v.rounded())); return [UInt8(u >> 8), UInt8(u & 0xff)] }
            func be32(_ v: Double) -> [UInt8] { let u = UInt32(clamping: Int(v.rounded())); return [24, 16, 8, 0].map { UInt8((u >> $0) & 0xff) } }
            CVBufferSetAttachment(out, kCVImageBufferContentLightLevelInfoKey, Data(be16(hi) + be16(0)) as CFData, .shouldPropagate)
            let xy = [(0.170, 0.797), (0.131, 0.046), (0.708, 0.292)]       // G, B, R as ST 2086 orders them
            let md = xy.flatMap { be16($0.0 / 0.00002) + be16($0.1 / 0.00002) } + be16(0.3127 / 0.00002) + be16(0.3290 / 0.00002) + be32(hi * 10000) + be32(lo * 10000)
            CVBufferSetAttachment(out, kCVImageBufferMasteringDisplayColorVolumeKey, Data(md) as CFData, .shouldPropagate)
        }
        CVBufferSetAttachment(out, Self.mark, kCFBooleanTrue, .shouldNotPropagate)
        if let par = CVBufferCopyAttachment(px, kCVImageBufferPixelAspectRatioKey, nil) { CVBufferSetAttachment(out, kCVImageBufferPixelAspectRatioKey, par, .shouldPropagate) }
        return out
    }

    /// Layout of `P`: per component c at c*226: pivots[9], count, method[8] (0 polynomial, 1 MMR), poly[8][3], MMR order[8],
    /// MMR constant[8], MMR coefficients[8][3][7]; then at 678: offset[3], ycc→PQ RGB[9], linear → BT.2020 RGB[9] (row by row).
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    float reshape(constant float* P, int c, float3 s) {
        constant float* C = P + c * 226;
        int n = int(C[9]);
        float x = clamp(s[c], C[0], C[n - 1]);
        int i = 0;
        for (int k = 1; k < n - 1; k++) if (x >= C[k]) i = k;
        float r;
        if (C[10 + i] == 0) {
            constant float* a = C + 18 + i * 3;
            r = a[0] + x * (a[1] + x * a[2]);
        } else {
            int o = int(C[42 + i]);
            r = C[50 + i];
            float3 p1 = s; float4 sx = float4(s.x * s.y, s.x * s.z, s.y * s.z, s.x * s.y * s.z), p2 = sx;
            for (int j = 0; j < o; j++) {
                constant float* m = C + 58 + i * 21 + j * 7;
                r += m[0] * p1.x + m[1] * p1.y + m[2] * p1.z + m[3] * p2.x + m[4] * p2.y + m[5] * p2.z + m[6] * p2.w;
                p1 *= s; p2 *= sx;
            }
        }
        return clamp(r, 0.0, 1.0);
    }
    float3 mul3(constant float* m, float3 v) {
        return float3(m[0] * v.x + m[1] * v.y + m[2] * v.z, m[3] * v.x + m[4] * v.y + m[5] * v.z, m[6] * v.x + m[7] * v.y + m[8] * v.z);
    }
    float3 pqToLinear(float3 e) {
        const float m1 = 0.1593017578125, m2 = 78.84375, c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;
        float3 p = pow(clamp(e, 0.0, 1.0), 1.0 / m2);
        return pow(max(p - c1, 0.0) / (c2 - c3 * p), 1.0 / m1);
    }
    float3 linearToPQ(float3 l) {
        const float m1 = 0.1593017578125, m2 = 78.84375, c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;
        float3 p = pow(clamp(l, 0.0, 1.0), m1);
        return pow((c1 + c2 * p) / (1.0 + c3 * p), m2);
    }
    kernel void dovi(texture2d<float, access::read> sy [[texture(0)]], texture2d<float, access::read> sc [[texture(1)]],
                     texture2d<float, access::write> dy [[texture(2)]], texture2d<float, access::write> dc [[texture(3)]],
                     constant float* P [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
        if (g.x >= dc.get_width() || g.y >= dc.get_height()) return;
        uint W = sy.get_width(), H = sy.get_height();
        float2 cc = sc.read(g).rg * (65535.0 / 64.0) / 1024.0;          // the base layer's codes, as libplacebo scales its pivots
        constant float* M = P + 3 * 226;
        float2 sum = 0; float count = 0;
        for (uint j = 0; j < 2; j++) for (uint i = 0; i < 2; i++) {
            uint2 q = uint2(g.x * 2 + i, g.y * 2 + j);
            if (q.x >= W || q.y >= H) continue;
            float3 s = float3(sy.read(q).r * (65535.0 / 64.0) / 1024.0, cc);
            float3 v = float3(reshape(P, 0, s), reshape(P, 1, s), reshape(P, 2, s));
            float3 rgb = max(mul3(M + 12, pqToLinear(mul3(M + 3, v - float3(M[0], M[1], M[2])))), 0.0);
            float3 e = linearToPQ(rgb);
            float Y = dot(e, float3(0.2627, 0.6780, 0.0593));
            sum += float2((e.b - Y) / 1.8814, (e.r - Y) / 1.4746); count += 1;
            dy.write(float4((64.0 + 876.0 * Y) * 64.0 / 65535.0), q);
        }
        float2 C = clamp(sum / max(count, 1.0), -0.5, 0.5);
        dc.write(float4((512.0 + 896.0 * C) * 64.0 / 65535.0, 0, 0), g);
    }
    """
}
