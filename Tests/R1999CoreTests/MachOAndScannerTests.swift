import Foundation
import Testing
@testable import R1999Core

@Suite("Mach-O Inspector & Dynamic Signature Scanner")
struct MachOAndScannerTests {
    // MARK: - Synthetic ARM64 Mach-O Builder

    private enum SyntheticMachOBuilder {
        static func encodeADRP(rd: UInt32, pcVMAddr: UInt64, targetVMAddr: UInt64) -> UInt32 {
            let pcPage = pcVMAddr & ~UInt64(0xFFF)
            let targetPage = targetVMAddr & ~UInt64(0xFFF)
            let pageDelta = (Int64(bitPattern: targetPage) - Int64(bitPattern: pcPage)) >> 12
            let imm21 = UInt32(bitPattern: Int32(pageDelta)) & 0x1F_FFFF
            let immlo = imm21 & 0x3
            let immhi = (imm21 >> 2) & 0x7_FFFF
            return 0x9000_0000 | (immlo << 29) | (immhi << 5) | (rd & 0x1F)
        }

        static func encodeLDRDouble(rt: UInt32, rn: UInt32, byteOffset: UInt32) -> UInt32 {
            precondition(byteOffset % 8 == 0)
            let imm12 = (byteOffset / 8) & 0xFFF
            return 0xFD40_0000 | (imm12 << 10) | ((rn & 0x1F) << 5) | (rt & 0x1F)
        }

        static func encodeThresholdSequence(
            rd: UInt32,
            baseRn: UInt32,
            patched: Bool = false
        ) -> [UInt32] {
            let movz = SignatureScanner.insnMovzD70A | (rd & 0x1F)
            let movk = (patched ? SignatureScanner.insnMovkPatched : SignatureScanner.insnMovkOrig) | (rd & 0x1F)
            let str = SignatureScanner.insnStrOff8 | ((baseRn & 0x1F) << 5) | (rd & 0x1F)
            return [movz, movk, str]
        }

        /// Builds a valid 64-bit ARM64 Mach-O with `__TEXT` (codeSectionName + `__const`),
        /// `LC_UUID`, `LC_ENCRYPTION_INFO_64`, `LC_BUILD_VERSION`, and `LC_MAIN`.
        static func buildMachO(
            codeSectionName: String = "__text",
            codeOffset: UInt32 = 0x4000,
            codeSize: UInt64 = 0x2000,
            constOffset: UInt32 = 0x8000,
            constSize: UInt64 = 0x1000,
            textVMBase: UInt64 = 0x0,
            uuidBytes: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x01],
            cryptid: UInt32 = 0,
            platform: UInt32 = 6,
            entryOffset: UInt64 = 0x5200,
            populate: (inout Data) -> Void
        ) -> Data {
            let totalSize = Int(constOffset) + Int(constSize)
            var data = Data(repeating: 0, count: totalSize)

            func writeU32(_ value: UInt32, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { data.replaceSubrange(offset..<(offset + 4), with: $0) }
            }
            func writeU64(_ value: UInt64, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { data.replaceSubrange(offset..<(offset + 8), with: $0) }
            }
            func writeFixed(_ str: String, at offset: Int, maxLen: Int = 16) {
                let bytes = Array(str.utf8.prefix(maxLen))
                data.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
            }

            let segCmdSize: UInt32 = 72 + 80 * 2
            let uuidCmdSize: UInt32 = 24
            let encCmdSize: UInt32 = 24
            let buildCmdSize: UInt32 = 24
            let mainCmdSize: UInt32 = 24
            let totalCmdSize = segCmdSize + uuidCmdSize + encCmdSize + buildCmdSize + mainCmdSize

            // mach_header_64
            writeU32(0xFEED_FACF, at: 0)    // magic
            writeU32(0x0100_000C, at: 4)    // CPU_TYPE_ARM64
            writeU32(0, at: 8)              // cpusubtype
            writeU32(6, at: 12)             // MH_DYLIB
            writeU32(5, at: 16)             // ncmds
            writeU32(totalCmdSize, at: 20)  // sizeofcmds
            writeU32(0, at: 24)             // flags
            writeU32(0, at: 28)             // reserved

            var cursor = 32
            // LC_SEGMENT_64 (__TEXT)
            writeU32(0x19, at: cursor)
            writeU32(segCmdSize, at: cursor + 4)
            writeFixed("__TEXT", at: cursor + 8)
            writeU64(textVMBase, at: cursor + 24)
            writeU64(UInt64(totalSize), at: cursor + 32)
            writeU64(0, at: cursor + 40)
            writeU64(UInt64(totalSize), at: cursor + 48)
            writeU32(5, at: cursor + 56) // maxprot
            writeU32(5, at: cursor + 60) // initprot
            writeU32(2, at: cursor + 64) // nsects
            writeU32(0, at: cursor + 68)

            // section 0: code section (__text or il2cpp)
            let s0 = cursor + 72
            writeFixed(codeSectionName, at: s0)
            writeFixed("__TEXT", at: s0 + 16)
            writeU64(textVMBase + UInt64(codeOffset), at: s0 + 32)
            writeU64(codeSize, at: s0 + 40)
            writeU32(codeOffset, at: s0 + 48)
            writeU32(0x8000_0400, at: s0 + 64)

            // section 1: __const
            let s1 = s0 + 80
            writeFixed("__const", at: s1)
            writeFixed("__TEXT", at: s1 + 16)
            writeU64(textVMBase + UInt64(constOffset), at: s1 + 32)
            writeU64(constSize, at: s1 + 40)
            writeU32(constOffset, at: s1 + 48)
            writeU32(0, at: s1 + 64)

            cursor += Int(segCmdSize)

            // LC_UUID
            writeU32(0x1B, at: cursor)
            writeU32(uuidCmdSize, at: cursor + 4)
            data.replaceSubrange((cursor + 8)..<(cursor + 24), with: uuidBytes)
            cursor += Int(uuidCmdSize)

            // LC_ENCRYPTION_INFO_64
            writeU32(0x2C, at: cursor)
            writeU32(encCmdSize, at: cursor + 4)
            writeU32(codeOffset, at: cursor + 8)
            writeU32(UInt32(codeSize), at: cursor + 12)
            writeU32(cryptid, at: cursor + 16)
            cursor += Int(encCmdSize)

            // LC_BUILD_VERSION
            writeU32(0x32, at: cursor)
            writeU32(buildCmdSize, at: cursor + 4)
            writeU32(platform, at: cursor + 8)
            writeU32(0x0012_0000, at: cursor + 12)
            writeU32(0x0012_0000, at: cursor + 16)
            cursor += Int(buildCmdSize)

            // LC_MAIN
            writeU32(0x8000_0028, at: cursor)
            writeU32(mainCmdSize, at: cursor + 4)
            writeU64(entryOffset, at: cursor + 8)

            populate(&data)
            return data
        }
    }

    private func writeU32(_ value: UInt32, into data: inout Data, at offset: Int) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.replaceSubrange(offset..<(offset + 4), with: $0) }
    }

    private func writeFloat(_ value: Float, into data: inout Data, at offset: Int) {
        writeU32(value.bitPattern, into: &data, at: offset)
    }

    // MARK: - Tests

    @Test("MachOInspector parses 64-bit headers, segments, UUID, cryptid, build version & entryoff")
    func machOInspectorParsesHeaderSegmentsUUIDCryptAndEntry() throws {
        let data = SyntheticMachOBuilder.buildMachO(
            codeSectionName: "il2cpp",
            textVMBase: 0x1_0000_0000,
            cryptid: 1,
            platform: 6,
            entryOffset: 0x5200
        ) { _ in }

        let info = try MachOInspector().inspect(data: data)
        #expect(info.uuid == "11223344-5566-7788-99AA-BBCCDDEEFF01")
        #expect(info.primaryCryptID == 1)
        #expect(info.primaryPlatform == 6)
        #expect(info.entryOffset == 0x5200)
        #expect(info.segments.count == 1)
        #expect(info.section(segment: "__TEXT", section: "il2cpp") != nil)
        #expect(info.fileOffset(forVMAddress: 0x1_0000_8080) == 0x8080)
        #expect(info.vmAddress(forFileOffset: 0x4100) == 0x1_0000_4100)
    }

    @Test("SignatureScanner matches exact w9 sequence in __TEXT,il2cpp and decodes ADRP+LDR design resolution")
    func signatureScannerExactW9AndADRPDecode() throws {
        let seqOff = 0x4500
        let designOff = 0x8280
        let vmBase: UInt64 = 0x1_0000_0000

        let data = SyntheticMachOBuilder.buildMachO(
            codeSectionName: "il2cpp",
            textVMBase: vmBase
        ) { buf in
            let adrp = SyntheticMachOBuilder.encodeADRP(
                rd: 9,
                pcVMAddr: vmBase + UInt64(seqOff - 12),
                targetVMAddr: vmBase + UInt64(designOff)
            )
            let ldr = SyntheticMachOBuilder.encodeLDRDouble(rt: 0, rn: 9, byteOffset: UInt32(designOff & 0xFFF))
            let seq = SyntheticMachOBuilder.encodeThresholdSequence(rd: 9, baseRn: 8, patched: false)

            writeU32(adrp, into: &buf, at: seqOff - 12)
            writeU32(ldr, into: &buf, at: seqOff - 8)
            writeU32(0xFD00_0100, into: &buf, at: seqOff - 4)
            writeU32(seq[0], into: &buf, at: seqOff)
            writeU32(seq[1], into: &buf, at: seqOff + 4)
            writeU32(seq[2], into: &buf, at: seqOff + 8)

            writeFloat(1920.0, into: &buf, at: designOff)
            writeFloat(1080.0, into: &buf, at: designOff + 4)
        }

        let report = try SignatureScanner().scan(data: data)
        #expect(report.isCompatible)
        #expect(report.thresholdState == .original)
        #expect(report.matchStrategy == .exactW9)
        #expect(report.thresholdOffset == UInt64(seqOff + 4))
        #expect(report.matchedRegister == 9)
        #expect(report.matchedSection == "il2cpp")
        #expect(report.designOffset == UInt64(designOff))
        #expect(report.designWidth == 1920.0)
        #expect(report.designHeight == 1080.0)
        #expect(report.designVerified)
    }

    @Test("SignatureScanner supports register-agnostic fallback (non-w9) and detects patched state")
    func signatureScannerRegisterAgnosticFallbackAndPatchedState() throws {
        let seqOff = 0x4800
        let designOff = 0x8400

        let data = SyntheticMachOBuilder.buildMachO(codeSectionName: "__text") { buf in
            let adrp = SyntheticMachOBuilder.encodeADRP(
                rd: 15,
                pcVMAddr: UInt64(seqOff - 12),
                targetVMAddr: UInt64(designOff)
            )
            let ldr = SyntheticMachOBuilder.encodeLDRDouble(rt: 0, rn: 15, byteOffset: UInt32(designOff & 0xFFF))
            let seq = SyntheticMachOBuilder.encodeThresholdSequence(rd: 12, baseRn: 20, patched: true)

            writeU32(adrp, into: &buf, at: seqOff - 12)
            writeU32(ldr, into: &buf, at: seqOff - 8)
            writeU32(seq[0], into: &buf, at: seqOff)
            writeU32(seq[1], into: &buf, at: seqOff + 4)
            writeU32(seq[2], into: &buf, at: seqOff + 8)

            writeFloat(1920.0, into: &buf, at: designOff)
            writeFloat(1080.0, into: &buf, at: designOff + 4)
        }

        let report = try SignatureScanner().scan(data: data)
        #expect(report.isCompatible)
        #expect(report.thresholdState == .patched)
        #expect(report.matchStrategy == .registerAgnostic)
        #expect(report.thresholdOffset == UInt64(seqOff + 4))
        #expect(report.matchedRegister == 12)
        #expect(report.designOffset == UInt64(designOff))
        #expect(report.designVerified)
    }

    @Test("SignatureScanner rejects ambiguous multi-hit binaries safely")
    func signatureScannerRejectsAmbiguousMatches() throws {
        let data = SyntheticMachOBuilder.buildMachO(codeSectionName: "__text") { buf in
            let seq = SyntheticMachOBuilder.encodeThresholdSequence(rd: 9, baseRn: 8, patched: false)
            for offset in [0x4200, 0x4600] {
                writeU32(seq[0], into: &buf, at: offset)
                writeU32(seq[1], into: &buf, at: offset + 4)
                writeU32(seq[2], into: &buf, at: offset + 8)
            }
        }

        let report = try SignatureScanner().scan(data: data)
        #expect(!report.isCompatible)
        #expect(report.thresholdState == .ambiguous)
        #expect(report.matchCount == 2)
        #expect(report.thresholdOffset == nil)
    }

    @Test("SignatureScanner returns notFound when signature is absent")
    func signatureScannerReturnsNotFoundWhenAbsent() throws {
        let data = SyntheticMachOBuilder.buildMachO { _ in }
        let report = try SignatureScanner().scan(data: data)
        #expect(!report.isCompatible)
        #expect(report.thresholdState == .notFound)
        #expect(report.matchCount == 0)
        #expect(report.thresholdOffset == nil)
    }

    @Test("SignatureScanner verifies real /Applications/1999.app when installed")
    func realInstalledAppStoreBundleIfPresent() throws {
        let appURL = URL(fileURLWithPath: "/Applications/1999.app")
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            return
        }

        let report = try SignatureScanner().scan(path: appURL)
        #expect(report.isCompatible)
        #expect(report.scannedBundle?.bundleId == GameServer.cnBundleID)
        #expect(report.unityCryptID == 0)
        #expect(report.mainExecCryptID == 1)
        #expect(report.thresholdOffset != nil)
        #expect(report.designOffset != nil)
        #expect(report.designWidth == 1920.0)
        #expect(report.designHeight == 1080.0)
        #expect(report.designVerified)

        if report.scannedBundle?.buildVersion == "220" {
            #expect(report.thresholdOffset == 0x5534620)
            #expect(report.designOffset == 0x6e6f080)
        }
    }

    @Test("GameDeployer disk-level UnityFramework patch is reversible and re-scannable")
    func diskLevelUnityFrameworkPatchAndRescan() throws {
        let seqOff = 0x4500
        let designOff = 0x8280
        let vmBase: UInt64 = 0x0

        let data = SyntheticMachOBuilder.buildMachO(
            codeSectionName: "il2cpp",
            textVMBase: vmBase
        ) { buf in
            let adrp = SyntheticMachOBuilder.encodeADRP(
                rd: 9,
                pcVMAddr: vmBase + UInt64(seqOff - 12),
                targetVMAddr: vmBase + UInt64(designOff)
            )
            let ldr = SyntheticMachOBuilder.encodeLDRDouble(rt: 0, rn: 9, byteOffset: UInt32(designOff & 0xFFF))
            let seq = SyntheticMachOBuilder.encodeThresholdSequence(rd: 9, baseRn: 8, patched: false)

            writeU32(adrp, into: &buf, at: seqOff - 12)
            writeU32(ldr, into: &buf, at: seqOff - 8)
            writeU32(0xFD00_0100, into: &buf, at: seqOff - 4)
            writeU32(seq[0], into: &buf, at: seqOff)
            writeU32(seq[1], into: &buf, at: seqOff + 4)
            writeU32(seq[2], into: &buf, at: seqOff + 8)

            writeFloat(1920.0, into: &buf, at: designOff)
            writeFloat(1080.0, into: &buf, at: designOff + 4)
        }

        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1999-disk-patch-\(UUID().uuidString).bin")
        try data.write(to: tmpFile)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let scanner = SignatureScanner()
        let initialReport = try scanner.scanUnityFramework(at: tmpFile)
        #expect(initialReport.thresholdState == .original)
        #expect(initialReport.designVerified)
        #expect(initialReport.designIsOriginal)
        #expect(initialReport.designWidth == 1920.0)
        #expect(initialReport.designHeight == 1080.0)

        // 1. Apply disk patch: removeLetterbox=true + MacBook 16:10 (1728x1080)
        let patchedCfg = R1999Config(
            removeLetterbox: true,
            designResolutionMode: .macbook16x10
        )
        let summary1 = try GameDeployer.patchUnityFrameworkOnDisk(
            at: tmpFile,
            scanReport: initialReport,
            config: patchedCfg
        )
        #expect(summary1.patchedThreshold)
        #expect(summary1.thresholdEnabled)
        #expect(summary1.patchedDesign)
        #expect(summary1.designWidth == 1728.0)
        #expect(summary1.designHeight == 1080.0)

        // Re-scan after disk patch: must still be compatible & designVerified=true!
        let afterPatchReport = try scanner.scanUnityFramework(at: tmpFile)
        #expect(afterPatchReport.isCompatible)
        #expect(afterPatchReport.thresholdState == .patched)
        #expect(afterPatchReport.thresholdOffset == initialReport.thresholdOffset)
        #expect(afterPatchReport.designOffset == initialReport.designOffset)
        #expect(afterPatchReport.designVerified)
        #expect(!afterPatchReport.designIsOriginal)
        #expect(afterPatchReport.designWidth == 1728.0)
        #expect(afterPatchReport.designHeight == 1080.0)

        // 2. Revert on disk: removeLetterbox=false + native16x9 (1920x1080)
        let revertCfg = R1999Config(
            removeLetterbox: false,
            designResolutionMode: .native16x9
        )
        let summary2 = try GameDeployer.patchUnityFrameworkOnDisk(
            at: tmpFile,
            scanReport: afterPatchReport,
            config: revertCfg
        )
        #expect(summary2.patchedThreshold)
        #expect(!summary2.thresholdEnabled)
        #expect(summary2.designWidth == 1920.0)
        #expect(summary2.designHeight == 1080.0)

        let afterRevertReport = try scanner.scanUnityFramework(at: tmpFile)
        #expect(afterRevertReport.isCompatible)
        #expect(afterRevertReport.thresholdState == .original)
        #expect(afterRevertReport.designVerified)
        #expect(afterRevertReport.designIsOriginal)
        #expect(afterRevertReport.designWidth == 1920.0)
        #expect(afterRevertReport.designHeight == 1080.0)
    }
}
