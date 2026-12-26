import Foundation

/// Dynamically locates `ZProj.ScreenAdaption.WHRateThreshold` and `DesignWidth`/`DesignHeight`
/// inside an ARM64 `UnityFramework` Mach-O binary without relying on hardcoded version offsets.
public struct SignatureScanner: Sendable {
    // ARM64 instruction encodings matching shell/shell.m 100%
    public static let insnMovzMask: UInt32 = 0xFFFF_FFE0
    public static let insnMovzD70A: UInt32 = 0x529A_E140       // movz wRd, #0xd70a
    public static let insnMovkOrig: UInt32 = 0x72A7_8460       // movk wRd, #0x3c23, lsl #16 (0.01f)
    public static let insnMovkPatched: UInt32 = 0x72A7_E800    // movk wRd, #0x3f40, lsl #16 (0.7537f)
    public static let insnStrMask: UInt32 = 0xFFFF_FC1F
    public static let insnStrOff8: UInt32 = 0xB900_0800        // str  wRd, [xRn, #8]

    // Exact w9 sequence
    public static let exactW9Movz: UInt32 = 0x529A_E149
    public static let exactW9MovkOrig: UInt32 = 0x72A7_8469
    public static let exactW9MovkPatched: UInt32 = 0x72A7_E809
    public static let exactW9Str: UInt32 = 0xB900_0909

    // Valid positive DesignWidth/DesignHeight range (covers original 1920x1080 as well as
    // disk-patched 16:10 1728x1080, 4:3 1440x1080, or custom resolutions matching shell.m bounds).
    private static let designWidthValidRange: ClosedRange<Float> = 640.0...7680.0
    private static let designHeightValidRange: ClosedRange<Float> = 480.0...4320.0
    private static let designWidthOriginalRange: ClosedRange<Float> = 1900.0...1940.0
    private static let designHeightOriginalRange: ClosedRange<Float> = 1060.0...1100.0

    private let inspector = MachOInspector()

    public init() {}

    /// Scan either a `.app` bundle (App Store wrapped or PlayCover flattened) or a raw `UnityFramework` binary.
    public func scan(path: URL) throws -> BinaryScanReport {
        if let bundle = EnvironmentDetector.parseGameBundle(at: path) {
            return try scan(bundle: bundle)
        }
        return try scanUnityFramework(at: path, bundle: nil)
    }

    /// Scan a detected `GameBundleInfo`, also inspecting its main executable Mach-O headers.
    public func scan(bundle: GameBundleInfo) throws -> BinaryScanReport {
        var mainCryptID: UInt32?
        var mainPlatform: UInt32?
        var mainEntryOff: UInt64?

        if FileManager.default.fileExists(atPath: bundle.mainExecutableURL.path),
           let mainInfo = try? inspector.inspect(fileURL: bundle.mainExecutableURL) {
            mainCryptID = mainInfo.primaryCryptID
            mainPlatform = mainInfo.primaryPlatform
            mainEntryOff = mainInfo.entryOffset
        }

        return try scanUnityFramework(
            at: bundle.unityFrameworkURL,
            bundle: bundle,
            mainExecCryptID: mainCryptID,
            mainExecPlatform: mainPlatform,
            mainExecEntryOffset: mainEntryOff
        )
    }

    /// Scan a `UnityFramework` Mach-O file on disk (memory-mapped for fast scanning).
    public func scanUnityFramework(
        at binaryURL: URL,
        bundle: GameBundleInfo? = nil,
        mainExecCryptID: UInt32? = nil,
        mainExecPlatform: UInt32? = nil,
        mainExecEntryOffset: UInt64? = nil
    ) throws -> BinaryScanReport {
        guard FileManager.default.fileExists(atPath: binaryURL.path) else {
            throw R1999Error.binaryNotFound(binaryURL)
        }
        let data = try Data(contentsOf: binaryURL, options: .mappedIfSafe)
        return try scan(
            data: data,
            binaryPath: binaryURL,
            bundle: bundle,
            mainExecCryptID: mainExecCryptID,
            mainExecPlatform: mainExecPlatform,
            mainExecEntryOffset: mainExecEntryOffset
        )
    }

    /// Core scan operating directly on `Data` (ideal for both disk-mapped binaries and synthetic unit tests).
    public func scan(
        data: Data,
        binaryPath: URL = URL(fileURLWithPath: "/memory/UnityFramework"),
        bundle: GameBundleInfo? = nil,
        mainExecCryptID: UInt32? = nil,
        mainExecPlatform: UInt32? = nil,
        mainExecEntryOffset: UInt64? = nil
    ) throws -> BinaryScanReport {
        let machO = try inspector.inspect(data: data)

        // Collect all executable code sections inside __TEXT.
        // Note: Unity IL2CPP places managed methods in `__TEXT,il2cpp`, while native code lives in `__TEXT,__text`.
        let textSections: [MachOSection] = machO.segment(named: "__TEXT")?.sections.filter { sect in
            sect.sectname == "__text" || sect.sectname == "il2cpp" || sect.containsInstructions
        } ?? []

        guard !textSections.isEmpty else {
            return BinaryScanReport(
                binaryPath: binaryPath,
                fileSizeBytes: UInt64(data.count),
                unityUUID: machO.uuid,
                unityCryptID: machO.primaryCryptID,
                mainExecCryptID: mainExecCryptID,
                mainExecPlatform: mainExecPlatform,
                mainExecEntryOffset: mainExecEntryOffset,
                thresholdState: .notFound,
                matchStrategy: .none,
                matchCount: 0,
                thresholdOffset: nil,
                matchedRegister: nil,
                matchedSection: nil,
                designOffset: nil,
                designWidth: nil,
                designHeight: nil,
                designVerified: false,
                scannedBundle: bundle
            )
        }

        struct CandidateHit {
            let seqFileOffset: UInt64
            let seqVMAddr: UInt64
            let sectionStartOffset: UInt64
            let sectionName: String
            let register: UInt32
            let isPatched: Bool
        }

        let scanResult: (hits: [CandidateHit], strategy: BinaryScanReport.MatchStrategy) = data.withUnsafeBytes { raw in
            // Pass 0: exact w9 match; Pass 1: register-agnostic fallback if Pass 0 found 0 hits.
            for pass in 0..<2 {
                let exactW9 = (pass == 0)
                var hits: [CandidateHit] = []

                for sect in textSections {
                    let absStart = Int(machO.sliceOffset) + Int(sect.offset)
                    let byteLen = Int(sect.size)
                    guard absStart >= 0, byteLen >= 12, absStart + byteLen <= raw.count else {
                        continue
                    }

                    let wordCount = byteLen / 4
                    guard wordCount >= 3 else { continue }

                    var i = 0
                    while i + 2 < wordCount {
                        let off = absStart + i * 4
                        let w0 = raw.loadUnaligned(fromByteOffset: off, as: UInt32.self)

                        if exactW9 {
                            if w0 == Self.exactW9Movz {
                                let w1 = raw.loadUnaligned(fromByteOffset: off + 4, as: UInt32.self)
                                if w1 == Self.exactW9MovkOrig || w1 == Self.exactW9MovkPatched {
                                    let w2 = raw.loadUnaligned(fromByteOffset: off + 8, as: UInt32.self)
                                    if w2 == Self.exactW9Str {
                                        let seqOff = UInt64(off)
                                        let seqVM = sect.addr + UInt64(i * 4)
                                        hits.append(CandidateHit(
                                            seqFileOffset: seqOff,
                                            seqVMAddr: seqVM,
                                            sectionStartOffset: UInt64(absStart),
                                            sectionName: sect.sectname,
                                            register: 9,
                                            isPatched: w1 == Self.exactW9MovkPatched
                                        ))
                                    }
                                }
                            }
                        } else {
                            if (w0 & Self.insnMovzMask) == Self.insnMovzD70A {
                                let rd = w0 & 0x1F
                                let w1 = raw.loadUnaligned(fromByteOffset: off + 4, as: UInt32.self)
                                let isOrig = (w1 & Self.insnMovzMask) == Self.insnMovkOrig && (w1 & 0x1F) == rd
                                let isPatched = (w1 & Self.insnMovzMask) == Self.insnMovkPatched && (w1 & 0x1F) == rd
                                if isOrig || isPatched {
                                    let w2 = raw.loadUnaligned(fromByteOffset: off + 8, as: UInt32.self)
                                    if (w2 & Self.insnStrMask) == (Self.insnStrOff8 | rd) {
                                        let seqOff = UInt64(off)
                                        let seqVM = sect.addr + UInt64(i * 4)
                                        hits.append(CandidateHit(
                                            seqFileOffset: seqOff,
                                            seqVMAddr: seqVM,
                                            sectionStartOffset: UInt64(absStart),
                                            sectionName: sect.sectname,
                                            register: rd,
                                            isPatched: isPatched
                                        ))
                                    }
                                }
                            }
                        }

                        i += 1
                    }
                }

                if !hits.isEmpty {
                    return (hits, exactW9 ? .exactW9 : .registerAgnostic)
                }
            }

            return ([], .none)
        }

        if scanResult.hits.isEmpty {
            return BinaryScanReport(
                binaryPath: binaryPath,
                fileSizeBytes: UInt64(data.count),
                unityUUID: machO.uuid,
                unityCryptID: machO.primaryCryptID,
                mainExecCryptID: mainExecCryptID,
                mainExecPlatform: mainExecPlatform,
                mainExecEntryOffset: mainExecEntryOffset,
                thresholdState: .notFound,
                matchStrategy: .none,
                matchCount: 0,
                thresholdOffset: nil,
                matchedRegister: nil,
                matchedSection: nil,
                designOffset: nil,
                designWidth: nil,
                designHeight: nil,
                designVerified: false,
                scannedBundle: bundle
            )
        }

        if scanResult.hits.count > 1 {
            return BinaryScanReport(
                binaryPath: binaryPath,
                fileSizeBytes: UInt64(data.count),
                unityUUID: machO.uuid,
                unityCryptID: machO.primaryCryptID,
                mainExecCryptID: mainExecCryptID,
                mainExecPlatform: mainExecPlatform,
                mainExecEntryOffset: mainExecEntryOffset,
                thresholdState: .ambiguous,
                matchStrategy: scanResult.strategy,
                matchCount: scanResult.hits.count,
                thresholdOffset: nil,
                matchedRegister: nil,
                matchedSection: nil,
                designOffset: nil,
                designWidth: nil,
                designHeight: nil,
                designVerified: false,
                scannedBundle: bundle
            )
        }

        let hit = scanResult.hits[0]
        // Store slice-relative offset for shell.m (`info.imageBase + cachedThresholdOffset`).
        let thresholdOffset = (hit.seqFileOffset - machO.sliceOffset) + 4

        // Decode preceding ADRP + LDR D0 at (seqOffset - 12, seqOffset - 8)
        var designOffset: UInt64?
        var designWidth: Float?
        var designHeight: Float?
        var designVerified = false
        var designIsOriginal = false

        if hit.seqFileOffset >= hit.sectionStartOffset + 12 {
            let decoded: (UInt64, Float, Float, Bool, Bool)? = data.withUnsafeBytes { raw in
                let adrpOff = Int(hit.seqFileOffset - 12)
                let ldrOff = Int(hit.seqFileOffset - 8)
                guard adrpOff >= 0, ldrOff + 4 <= raw.count else { return nil }

                let adrp = raw.loadUnaligned(fromByteOffset: adrpOff, as: UInt32.self)
                let ldr = raw.loadUnaligned(fromByteOffset: ldrOff, as: UInt32.self)

                guard let targetVMAddr = Self.decodeDesignVMAddress(
                    adrp: adrp,
                    ldr: ldr,
                    adrpPCVMAddr: hit.seqVMAddr - 12
                ) else {
                    return nil
                }

                guard let absDesignOff = machO.fileOffset(forVMAddress: targetVMAddr),
                      Int(absDesignOff) + 8 <= raw.count else {
                    return nil
                }

                let wBits = raw.loadUnaligned(fromByteOffset: Int(absDesignOff), as: UInt32.self)
                let hBits = raw.loadUnaligned(fromByteOffset: Int(absDesignOff) + 4, as: UInt32.self)
                let dw = Float(bitPattern: wBits)
                let dh = Float(bitPattern: hBits)
                let verified = dw.isFinite && dh.isFinite
                    && Self.designWidthValidRange.contains(dw)
                    && Self.designHeightValidRange.contains(dh)
                let isOrig = Self.designWidthOriginalRange.contains(dw)
                    && Self.designHeightOriginalRange.contains(dh)
                return (absDesignOff - machO.sliceOffset, dw, dh, verified, isOrig)
            }

            if let (dOff, dw, dh, verified, isOrig) = decoded {
                designOffset = dOff
                designWidth = dw
                designHeight = dh
                designVerified = verified
                designIsOriginal = isOrig
            }
        }

        return BinaryScanReport(
            binaryPath: binaryPath,
            fileSizeBytes: UInt64(data.count),
            unityUUID: machO.uuid,
            unityCryptID: machO.primaryCryptID,
            mainExecCryptID: mainExecCryptID,
            mainExecPlatform: mainExecPlatform,
            mainExecEntryOffset: mainExecEntryOffset,
            thresholdState: hit.isPatched ? .patched : .original,
            matchStrategy: scanResult.strategy,
            matchCount: 1,
            thresholdOffset: thresholdOffset,
            matchedRegister: hit.register,
            matchedSection: hit.sectionName,
            designOffset: designOffset,
            designWidth: designWidth,
            designHeight: designHeight,
            designVerified: designVerified,
            designIsOriginal: designIsOriginal,
            scannedBundle: bundle
        )
    }

    /// Decode `ADRP Xd, #page; LDR Dt, [Xd, #imm12*8]` into the target virtual address.
    public static func decodeDesignVMAddress(
        adrp: UInt32,
        ldr: UInt32,
        adrpPCVMAddr: UInt64
    ) -> UInt64? {
        // ADRP: op=1 (bit 31), bits 28..24 = 10000 -> mask 0x9F000000 == 0x90000000
        guard (adrp & 0x9F00_0000) == 0x9000_0000 else {
            return nil
        }
        let rd = adrp & 0x1F
        // LDR Dt, [Xn, #imm12*8]: bits 31..22 = 1111110101 (0xFD400000), Rn (bits 9..5) == rd
        guard (ldr & 0xFFC0_03E0) == (0xFD40_0000 | (rd << 5)) else {
            return nil
        }

        let immlo = UInt64((adrp >> 29) & 0x3)
        let immhi = UInt64((adrp >> 5) & 0x7_FFFF)
        let raw21 = (immhi << 2) | immlo
        let imm21: Int64
        if (raw21 & (1 << 20)) != 0 {
            imm21 = Int64(bitPattern: raw21 | ~((UInt64(1) << 21) - 1))
        } else {
            imm21 = Int64(raw21)
        }

        let pcPage = adrpPCVMAddr & ~UInt64(0xFFF)
        let pageDelta = imm21 << 12
        let targetPage = UInt64(bitPattern: Int64(bitPattern: pcPage) &+ pageDelta)
        let imm12 = UInt64((ldr >> 10) & 0xFFF)
        return targetPage &+ (imm12 * 8)
    }
}
