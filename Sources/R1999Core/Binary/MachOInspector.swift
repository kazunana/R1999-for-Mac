import Foundation

/// Parsed 64-bit Mach-O section metadata.
public struct MachOSection: Sendable, Hashable {
    public let sectname: String
    public let segname: String
    public let addr: UInt64
    public let size: UInt64
    /// File offset relative to the start of the Mach-O slice.
    public let offset: UInt32
    public let flags: UInt32

    public static let attrPureInstructions: UInt32 = 0x8000_0000
    public static let attrSomeInstructions: UInt32 = 0x0000_0400

    public var containsInstructions: Bool {
        (flags & (Self.attrPureInstructions | Self.attrSomeInstructions)) != 0
    }
}

/// Parsed 64-bit Mach-O segment metadata (`LC_SEGMENT_64`).
public struct MachOSegment: Sendable, Hashable {
    public let segname: String
    public let vmaddr: UInt64
    public let vmsize: UInt64
    /// File offset relative to the start of the Mach-O slice.
    public let fileoff: UInt64
    public let filesize: UInt64
    public let maxprot: UInt32
    public let initprot: UInt32
    public let sections: [MachOSection]
}

/// Parsed `LC_ENCRYPTION_INFO` / `LC_ENCRYPTION_INFO_64`.
public struct MachOEncryptionInfo: Sendable, Hashable {
    public let cryptoff: UInt32
    public let cryptsize: UInt32
    public let cryptid: UInt32
}

/// Parsed `LC_BUILD_VERSION`.
public struct MachOBuildVersion: Sendable, Hashable {
    public static let platformMacOS: UInt32 = 1
    public static let platformIOS: UInt32 = 2
    public static let platformMacCatalyst: UInt32 = 6

    public let platform: UInt32
    public let minos: UInt32
    public let sdk: UInt32
}

/// Parsed 64-bit Mach-O header and key load commands.
public struct MachOInfo: Sendable, Hashable {
    public let sliceOffset: UInt64
    public let sliceSize: UInt64
    public let cputype: UInt32
    public let cpusubtype: UInt32
    public let filetype: UInt32
    public let flags: UInt32
    public let uuid: String?
    public let segments: [MachOSegment]
    public let encryptionInfos: [MachOEncryptionInfo]
    public let buildVersions: [MachOBuildVersion]
    public let entryOffset: UInt64?

    /// Convenience primary cryptid (0 = unencrypted, 1 = FairPlay encrypted, nil = no encryption command).
    public var primaryCryptID: UInt32? {
        encryptionInfos.first?.cryptid
    }

    /// Convenience primary `LC_BUILD_VERSION.platform` (6 = MACCATALYST, 2 = IOS).
    public var primaryPlatform: UInt32? {
        buildVersions.first?.platform
    }

    /// Lookup a segment by name (e.g. `"__TEXT"`).
    public func segment(named name: String) -> MachOSegment? {
        segments.first { $0.segname == name }
    }

    /// Lookup a specific section (e.g. `"__TEXT"`, `"__text"` or `"il2cpp"`).
    public func section(segment segname: String, section sectname: String) -> MachOSection? {
        segment(named: segname)?.sections.first { $0.sectname == sectname }
    }

    /// Map a virtual address to an absolute file offset (including `sliceOffset`).
    public func fileOffset(forVMAddress vmAddr: UInt64) -> UInt64? {
        for seg in segments {
            guard seg.filesize > 0 else { continue }
            let end = seg.vmaddr &+ seg.filesize
            if vmAddr >= seg.vmaddr && vmAddr < end {
                return sliceOffset + seg.fileoff + (vmAddr - seg.vmaddr)
            }
        }
        return nil
    }

    /// Map an absolute file offset (including `sliceOffset`) to a virtual address.
    public func vmAddress(forFileOffset absFileOffset: UInt64) -> UInt64? {
        guard absFileOffset >= sliceOffset else { return nil }
        let rel = absFileOffset - sliceOffset
        for seg in segments {
            guard seg.filesize > 0 else { continue }
            let end = seg.fileoff &+ seg.filesize
            if rel >= seg.fileoff && rel < end {
                return seg.vmaddr + (rel - seg.fileoff)
            }
        }
        return nil
    }
}

/// Lightweight, zero-dependency 64-bit Mach-O parser supporting both thin and FAT/Universal ARM64 binaries.
public struct MachOInspector: Sendable {
    private static let mhMagic64: UInt32 = 0xFEED_FACF
    private static let fatMagic: UInt32 = 0xCAFE_BABE
    private static let fatCigam: UInt32 = 0xBEBA_FECA
    private static let fatMagic64: UInt32 = 0xCAFE_BABF
    private static let fatCigam64: UInt32 = 0xBFBA_FECA
    private static let cpuTypeARM64: UInt32 = 0x0100_000C

    private static let lcSegment64: UInt32 = 0x19
    private static let lcUUID: UInt32 = 0x1B
    private static let lcEncryptionInfo: UInt32 = 0x21
    private static let lcEncryptionInfo64: UInt32 = 0x2C
    private static let lcBuildVersion: UInt32 = 0x32
    private static let lcMain: UInt32 = 0x8000_0028

    public init() {}

    /// Parse a Mach-O file from disk (only reads header/load commands unless FAT requires slice lookup).
    public func inspect(fileURL: URL) throws -> MachOInfo {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw R1999Error.binaryNotFound(fileURL)
        }
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        return try inspect(data: data)
    }

    /// Parse a 64-bit Mach-O binary from in-memory or memory-mapped `Data`.
    public func inspect(data: Data) throws -> MachOInfo {
        guard data.count >= 32 else {
            throw R1999Error.invalidMachO("文件过小（\(data.count) 字节）")
        }

        return try data.withUnsafeBytes { raw in
            let magic = raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
            let (sliceOffset, sliceSize): (UInt64, UInt64)

            if magic == Self.mhMagic64 {
                sliceOffset = 0
                sliceSize = UInt64(raw.count)
            } else if magic == Self.fatMagic || magic == Self.fatCigam {
                (sliceOffset, sliceSize) = try Self.findARM64Slice32(in: raw)
            } else if magic == Self.fatMagic64 || magic == Self.fatCigam64 {
                (sliceOffset, sliceSize) = try Self.findARM64Slice64(in: raw)
            } else {
                throw R1999Error.invalidMachO(String(format: "不支持的 Mach-O magic: 0x%08x", magic))
            }

            let base = Int(sliceOffset)
            guard base >= 0, base + 32 <= raw.count else {
                throw R1999Error.invalidMachO("Mach-O slice 越界")
            }

            let sliceMagic = raw.loadUnaligned(fromByteOffset: base, as: UInt32.self)
            guard sliceMagic == Self.mhMagic64 else {
                throw R1999Error.invalidMachO(String(format: "slice 不是 64 位 Mach-O (magic=0x%08x)", sliceMagic))
            }

            let cputype = raw.loadUnaligned(fromByteOffset: base + 4, as: UInt32.self)
            let cpusubtype = raw.loadUnaligned(fromByteOffset: base + 8, as: UInt32.self)
            let filetype = raw.loadUnaligned(fromByteOffset: base + 12, as: UInt32.self)
            let ncmds = raw.loadUnaligned(fromByteOffset: base + 16, as: UInt32.self)
            let sizeofcmds = raw.loadUnaligned(fromByteOffset: base + 20, as: UInt32.self)
            let flags = raw.loadUnaligned(fromByteOffset: base + 24, as: UInt32.self)

            let cmdsStart = base + 32
            let cmdsEnd = cmdsStart + Int(sizeofcmds)
            guard cmdsEnd <= raw.count else {
                throw R1999Error.invalidMachO("load commands 超出文件范围")
            }

            var cursor = cmdsStart
            var uuid: String?
            var segments: [MachOSegment] = []
            var encryptionInfos: [MachOEncryptionInfo] = []
            var buildVersions: [MachOBuildVersion] = []
            var entryOffset: UInt64?

            for _ in 0..<ncmds {
                guard cursor + 8 <= cmdsEnd else {
                    throw R1999Error.invalidMachO("load command 截断")
                }
                let cmd = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                let cmdsize = raw.loadUnaligned(fromByteOffset: cursor + 4, as: UInt32.self)
                guard cmdsize >= 8, cursor + Int(cmdsize) <= cmdsEnd else {
                    throw R1999Error.invalidMachO("无效 load command size: \(cmdsize)")
                }

                switch cmd {
                case Self.lcSegment64 where cmdsize >= 72:
                    let segname = Self.readFixedCString(raw, offset: cursor + 8, maxLen: 16)
                    let vmaddr = raw.loadUnaligned(fromByteOffset: cursor + 24, as: UInt64.self)
                    let vmsize = raw.loadUnaligned(fromByteOffset: cursor + 32, as: UInt64.self)
                    let fileoff = raw.loadUnaligned(fromByteOffset: cursor + 40, as: UInt64.self)
                    let filesize = raw.loadUnaligned(fromByteOffset: cursor + 48, as: UInt64.self)
                    let maxprot = raw.loadUnaligned(fromByteOffset: cursor + 56, as: UInt32.self)
                    let initprot = raw.loadUnaligned(fromByteOffset: cursor + 60, as: UInt32.self)
                    let nsects = raw.loadUnaligned(fromByteOffset: cursor + 64, as: UInt32.self)

                    var sections: [MachOSection] = []
                    sections.reserveCapacity(Int(nsects))
                    var sectCursor = cursor + 72
                    let cmdLimit = cursor + Int(cmdsize)
                    for _ in 0..<nsects {
                        guard sectCursor + 80 <= cmdLimit else { break }
                        let sectname = Self.readFixedCString(raw, offset: sectCursor, maxLen: 16)
                        let sSegname = Self.readFixedCString(raw, offset: sectCursor + 16, maxLen: 16)
                        let addr = raw.loadUnaligned(fromByteOffset: sectCursor + 32, as: UInt64.self)
                        let size = raw.loadUnaligned(fromByteOffset: sectCursor + 40, as: UInt64.self)
                        let offset = raw.loadUnaligned(fromByteOffset: sectCursor + 48, as: UInt32.self)
                        let sFlags = raw.loadUnaligned(fromByteOffset: sectCursor + 64, as: UInt32.self)
                        sections.append(MachOSection(
                            sectname: sectname,
                            segname: sSegname,
                            addr: addr,
                            size: size,
                            offset: offset,
                            flags: sFlags
                        ))
                        sectCursor += 80
                    }

                    segments.append(MachOSegment(
                        segname: segname,
                        vmaddr: vmaddr,
                        vmsize: vmsize,
                        fileoff: fileoff,
                        filesize: filesize,
                        maxprot: maxprot,
                        initprot: initprot,
                        sections: sections
                    ))

                case Self.lcUUID where cmdsize >= 24:
                    var bytes = [UInt8](repeating: 0, count: 16)
                    for idx in 0..<16 {
                        bytes[idx] = raw.loadUnaligned(fromByteOffset: cursor + 8 + idx, as: UInt8.self)
                    }
                    uuid = String(
                        format: "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                        bytes[0], bytes[1], bytes[2], bytes[3],
                        bytes[4], bytes[5], bytes[6], bytes[7],
                        bytes[8], bytes[9], bytes[10], bytes[11],
                        bytes[12], bytes[13], bytes[14], bytes[15]
                    )

                case Self.lcEncryptionInfo where cmdsize >= 20,
                     Self.lcEncryptionInfo64 where cmdsize >= 24:
                    let cryptoff = raw.loadUnaligned(fromByteOffset: cursor + 8, as: UInt32.self)
                    let cryptsize = raw.loadUnaligned(fromByteOffset: cursor + 12, as: UInt32.self)
                    let cryptid = raw.loadUnaligned(fromByteOffset: cursor + 16, as: UInt32.self)
                    encryptionInfos.append(MachOEncryptionInfo(
                        cryptoff: cryptoff,
                        cryptsize: cryptsize,
                        cryptid: cryptid
                    ))

                case Self.lcBuildVersion where cmdsize >= 24:
                    let platform = raw.loadUnaligned(fromByteOffset: cursor + 8, as: UInt32.self)
                    let minos = raw.loadUnaligned(fromByteOffset: cursor + 12, as: UInt32.self)
                    let sdk = raw.loadUnaligned(fromByteOffset: cursor + 16, as: UInt32.self)
                    buildVersions.append(MachOBuildVersion(platform: platform, minos: minos, sdk: sdk))

                case Self.lcMain where cmdsize >= 24:
                    entryOffset = raw.loadUnaligned(fromByteOffset: cursor + 8, as: UInt64.self)

                default:
                    break
                }

                cursor += Int(cmdsize)
            }

            return MachOInfo(
                sliceOffset: sliceOffset,
                sliceSize: sliceSize,
                cputype: cputype,
                cpusubtype: cpusubtype,
                filetype: filetype,
                flags: flags,
                uuid: uuid,
                segments: segments,
                encryptionInfos: encryptionInfos,
                buildVersions: buildVersions,
                entryOffset: entryOffset
            )
        }
    }

    private static func findARM64Slice32(in raw: UnsafeRawBufferPointer) throws -> (UInt64, UInt64) {
        guard raw.count >= 8 else { throw R1999Error.invalidMachO("FAT header 截断") }
        let nfat = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
        var offset = 8
        for _ in 0..<nfat {
            guard offset + 20 <= raw.count else { break }
            let cpu = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            let sliceOff = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: offset + 8, as: UInt32.self))
            let sliceSize = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: offset + 12, as: UInt32.self))
            if cpu == cpuTypeARM64 {
                return (UInt64(sliceOff), UInt64(sliceSize))
            }
            offset += 20
        }
        throw R1999Error.invalidMachO("Universal 二进制中未找到 ARM64 slice")
    }

    private static func findARM64Slice64(in raw: UnsafeRawBufferPointer) throws -> (UInt64, UInt64) {
        guard raw.count >= 8 else { throw R1999Error.invalidMachO("FAT64 header 截断") }
        let nfat = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
        var offset = 8
        for _ in 0..<nfat {
            guard offset + 32 <= raw.count else { break }
            let cpu = UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            let sliceOff = UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: offset + 8, as: UInt64.self))
            let sliceSize = UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: offset + 16, as: UInt64.self))
            if cpu == cpuTypeARM64 {
                return (sliceOff, sliceSize)
            }
            offset += 32
        }
        throw R1999Error.invalidMachO("Universal64 二进制中未找到 ARM64 slice")
    }

    private static func readFixedCString(_ raw: UnsafeRawBufferPointer, offset: Int, maxLen: Int) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(maxLen)
        for i in 0..<maxLen {
            let b = raw.loadUnaligned(fromByteOffset: offset + i, as: UInt8.self)
            if b == 0 { break }
            bytes.append(b)
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
