#!/usr/bin/env python3
"""
locate_offset.py — 用 ARM64 动态特征码定位 UnityFramework 里的补丁点

不依赖硬编码偏移：
  1. 在 UnityFramework 的 __TEXT,__text 中搜索 ZProj.ScreenAdaption.cctor
     给 WHRateThreshold 赋值的 3 指令序列（优先精确匹配 w9，未命中时退回寄存器无关扫描）
  2. 解码紧邻前两条指令 (ADRP + LDR D0) 精确推导 DesignWidth / DesignHeight 文件偏移
  3. 自动发现本机 App Store 安装包（/Applications/1999.app 等）或 PlayCover 拍平包

用法:
    python3 locate_offset.py                              # 自动发现本机游戏并扫描
    python3 locate_offset.py /Applications/1999.app       # 指定 .app 包
    python3 locate_offset.py <UnityFramework 路径> --json report.json

已验证版本：
    - 国服 v4.0.0 (build 210): threshold=0x54daafc, design=0x6e07a30
    - 国服 v4.1.0 (build 220): threshold=0x5534620, design=0x6e6f080
"""
from __future__ import annotations

import argparse
import json
import plistlib
import struct
import sys
from pathlib import Path

KNOWN_BUNDLE_IDS = (
    "com.bluepoch.m.reverse1999",
    "com.bluepoch.m.en.reverse1999.ios",
)

# ARM64 指令模板（与 shell/shell.m v2.0 保持一致）
INSN_MOVZ_MASK = 0xFFFFFFE0
INSN_MOVZ_D70A = 0x529AE140      # mov  wRd, #0xd70a
INSN_MOVK_ORIG = 0x72A78460      # movk wRd, #0x3c23, lsl #16 -> 0x3c23d70a (0.01f)
INSN_MOVK_PATCHED = 0x72A7E800   # movk wRd, #0x3f40, lsl #16 -> 0x3f40d70a (~0.7537f)
INSN_STR_MASK = 0xFFFFFC1F
INSN_STR_OFF8 = 0xB9000800       # str  wRd, [xRn, #8]

# 精确 w9 模板（快速路径）
THRESHOLD_SEQ_ORIG = bytes.fromhex("49e19a526984a772090900b9")
THRESHOLD_SEQ_PATCHED = bytes.fromhex("49e19a5209e8a772090900b9")

# movz wRd, #0xd70a 小端序的第 1..3 字节永远固定为 e1 9a 52（快速预筛选）
MOVZ_D70A_UPPER3 = b"\xe1\x9a\x52"

DESIGN_SEQ_DEFAULT = struct.pack("<2f", 1920.0, 1080.0)


# ---------------------------------------------------------------- Mach-O 解析

def parse_macho(data: bytes) -> dict | None:
    """解析 Mach-O 头，提取 segments、__TEXT,__text、LC_UUID、cryptid 信息。"""
    if len(data) < 32:
        return None
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic not in (0xFEEDFACF, 0xFEEDFACE):
        return None
    is64 = magic == 0xFEEDFACF
    if is64:
        cpu, _sub, ftype, ncmds, _sizeofcmds, _flags, _res = struct.unpack_from("<7I", data, 4)
        off = 32
    else:
        cpu, _sub, ftype, ncmds, _sizeofcmds, _flags = struct.unpack_from("<6I", data, 4)
        off = 28

    segs: list[dict] = []
    cryptids: list[dict] = []
    uuid_str: str | None = None
    code_sections: list[dict] = []

    S_ATTR_PURE_INSTRUCTIONS = 0x80000000
    S_ATTR_SOME_INSTRUCTIONS = 0x00000400

    for _ in range(ncmds):
        if off + 8 > len(data):
            break
        cmd, cmdsize = struct.unpack_from("<2I", data, off)
        if cmdsize < 8 or off + cmdsize > len(data):
            break

        if cmd == 0x19 and is64 and cmdsize >= 72:  # LC_SEGMENT_64
            name = data[off + 8:off + 24].rstrip(b"\0").decode("latin1")
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4Q", data, off + 24)
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            segs.append({
                "name": name,
                "vmaddr": vmaddr,
                "vmsize": vmsize,
                "fileoff": fileoff,
                "filesize": filesize,
            })
            if name == "__TEXT":
                sect_off = off + 72
                for _s in range(nsects):
                    if sect_off + 80 > off + cmdsize:
                        break
                    sectname = data[sect_off:sect_off + 16].rstrip(b"\0").decode("latin1")
                    s_addr, s_size, s_offset, _align, _reloff, _nreloc, s_flags = struct.unpack_from(
                        "<QQIIIII", data, sect_off + 32
                    )
                    is_exec = bool(
                        (s_flags & (S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS))
                        or sectname in ("il2cpp", "__text")
                    )
                    if is_exec and s_size > 0:
                        sec = {"name": sectname, "addr": s_addr, "size": s_size, "offset": s_offset}
                        if sectname == "il2cpp":
                            code_sections.insert(0, sec)
                        else:
                            code_sections.append(sec)
                    sect_off += 80
        elif cmd == 0x1B and cmdsize >= 24:  # LC_UUID
            u = data[off + 8:off + 24]
            uuid_str = (
                f"{u[0:4].hex()}-{u[4:6].hex()}-{u[6:8].hex()}-"
                f"{u[8:10].hex()}-{u[10:16].hex()}"
            ).upper()
        elif cmd in (0x21, 0x2C) and cmdsize >= 20:  # LC_ENCRYPTION_INFO / LC_ENCRYPTION_INFO_64
            cryptoff, cryptsize, cryptid = struct.unpack_from("<3I", data, off + 8)
            cryptids.append({"cryptoff": cryptoff, "cryptsize": cryptsize, "cryptid": cryptid})

        off += cmdsize

    return {
        "is64": is64,
        "cputype": cpu,
        "filetype": ftype,
        "uuid": uuid_str,
        "segments": segs,
        "code_sections": code_sections,
        "cryptids": cryptids,
    }


def fileoff_to_va(macho: dict | None, fileoff: int) -> int:
    if macho:
        for seg in macho["segments"]:
            if seg["filesize"] > 0 and seg["fileoff"] <= fileoff < seg["fileoff"] + seg["filesize"]:
                return seg["vmaddr"] + (fileoff - seg["fileoff"])
    return fileoff


def va_to_fileoff(macho: dict | None, va: int) -> int | None:
    if macho:
        for seg in macho["segments"]:
            if seg["filesize"] > 0 and seg["vmaddr"] <= va < seg["vmaddr"] + seg["filesize"]:
                return seg["fileoff"] + (va - seg["vmaddr"])
        return None
    return va


# ---------------------------------------------------------------- 应用自动发现

def _bundle_matches_id(bundle: Path, bundle_id: str | None) -> bool:
    plist_path = bundle / "Info.plist"
    if not plist_path.is_file():
        return False
    try:
        with plist_path.open("rb") as fh:
            pl = plistlib.load(fh)
    except Exception:
        return False
    bid = pl.get("CFBundleIdentifier")
    if not isinstance(bid, str):
        return False
    if bundle_id:
        return bid == bundle_id
    if bid in KNOWN_BUNDLE_IDS:
        return True
    return bid.startswith("com.bluepoch.m.") and "reverse1999" in bid.lower()


def resolve_bundle(path: Path) -> Path | None:
    """给定 .app 目录，返回包含 Frameworks/UnityFramework.framework 的实际 bundle 路径。"""
    if not path.is_dir():
        return None
    candidates: list[Path] = [path / "Wrapper" / "1999.app"]
    wrapper = path / "Wrapper"
    if wrapper.is_dir():
        for child in sorted(wrapper.glob("*.app")):
            if child not in candidates:
                candidates.append(child)
    candidates.append(path)

    for cand in candidates:
        if (cand / "Frameworks" / "UnityFramework.framework" / "UnityFramework").is_file():
            return cand
    return None


def resolve_unity_binary(path: Path) -> Path | None:
    """给定 UnityFramework 文件路径或任意 .app 目录，返回 UnityFramework 二进制路径。"""
    if path.is_file():
        return path
    bundle = resolve_bundle(path)
    if bundle is not None:
        return bundle / "Frameworks" / "UnityFramework.framework" / "UnityFramework"
    return None


def discover_game_app(bundle_id: str | None = None, include_playcover: bool = True) -> Path | None:
    """
    自动发现本机安装的《重返未来：1999》.app（不硬编码本地化应用名）：
      1. 优先检查常见路径：/Applications/1999.app、/Applications/重返未来：1999.app 及 ~/Applications 同名路径
      2. 扫描 /Applications/*.app 和 ~/Applications/*.app 下的 Wrapper/*/Info.plist 匹配 Bundle ID
      3. 可选兜底：检查 PlayCover Applications 目录
    """
    home = Path.home()
    direct_candidates = [
        Path("/Applications/1999.app"),
        Path("/Applications/重返未来：1999.app"),
        home / "Applications" / "1999.app",
        home / "Applications" / "重返未来：1999.app",
    ]
    for cand in direct_candidates:
        bundle = resolve_bundle(cand)
        if bundle is not None and _bundle_matches_id(bundle, bundle_id):
            return cand

    for apps_dir in (Path("/Applications"), home / "Applications"):
        if not apps_dir.is_dir():
            continue
        try:
            entries = sorted(apps_dir.glob("*.app"))
        except OSError:
            continue
        for entry in entries:
            wrapper = entry / "Wrapper"
            if not wrapper.is_dir():
                continue
            inner_list = [wrapper / "1999.app"] + [
                p for p in sorted(wrapper.glob("*.app")) if p.name != "1999.app"
            ]
            for inner in inner_list:
                if (inner / "Frameworks" / "UnityFramework.framework" / "UnityFramework").is_file():
                    if _bundle_matches_id(inner, bundle_id):
                        return entry

    if include_playcover:
        pc_apps = home / "Library/Containers/io.playcover.PlayCover/Applications"
        ids = (bundle_id,) if bundle_id else KNOWN_BUNDLE_IDS
        for bid in ids:
            cand = pc_apps / f"{bid}.app"
            if resolve_bundle(cand) is not None:
                return cand
    return None


# ---------------------------------------------------------------- 动态特征码扫描

def find_all(data: bytes, pat: bytes, start: int = 0, end: int | None = None) -> list[int]:
    if end is None:
        end = len(data)
    hits: list[int] = []
    i = start
    while True:
        j = data.find(pat, i, end)
        if j < 0:
            return hits
        hits.append(j)
        i = j + 1


def _decode_design_offset(data: bytes, macho: dict | None, seq_off: int) -> int | None:
    """解码 seq_off - 12 处的 ADRP + LDR D0 指令，返回 DesignWidth/DesignHeight 文件偏移。"""
    if seq_off < 12:
        return None
    adrp, ldr = struct.unpack_from("<2I", data, seq_off - 12)
    if (adrp & 0x9F000000) != 0x90000000:
        return None
    rd = adrp & 0x1F
    # LDR Dt, [Xn, #imm12*8]
    if (ldr & 0xFFC003E0) != (0xFD400000 | (rd << 5)):
        return None

    immlo = (adrp >> 29) & 0x3
    immhi = (adrp >> 5) & 0x7FFFF
    imm21 = (immhi << 2) | immlo
    if imm21 & (1 << 20):
        imm21 -= 1 << 21

    pc_va = fileoff_to_va(macho, seq_off - 12)
    target_page = (pc_va & ~0xFFF) + (imm21 << 12)
    imm12 = (ldr >> 10) & 0xFFF
    target_va = target_page + imm12 * 8

    fileoff = va_to_fileoff(macho, target_va)
    if fileoff is None or fileoff < 0 or fileoff + 8 > len(data):
        return None
    return fileoff


def _scan_ranges_for_threshold(
    data: bytes, ranges: list[tuple[str, int, int]]
) -> tuple[list[tuple[int, int, str, str, int]], str]:
    """
    在多个可执行段范围内搜索 WHRateThreshold 3 指令序列。
    返回 ([(seq_off, rd, state, section_name, section_start), ...], match_mode)。
    优先精确 w9，若所有段均无命中则退回寄存器无关扫描。
    """
    # Pass 1: 精确 w9
    exact_hits: list[tuple[int, int, str, str, int]] = []
    for sec_name, start, end in ranges:
        for off in find_all(data, THRESHOLD_SEQ_ORIG, start, end):
            if off % 4 == 0:
                exact_hits.append((off, 9, "original", sec_name, start))
        for off in find_all(data, THRESHOLD_SEQ_PATCHED, start, end):
            if off % 4 == 0:
                exact_hits.append((off, 9, "patched", sec_name, start))
    if exact_hits:
        exact_hits.sort(key=lambda item: item[0])
        return exact_hits, "exact-w9"

    # Pass 2: 寄存器无关兜底扫描（利用 e1 9a 52 快速预筛选）
    generic_hits: list[tuple[int, int, str, str, int]] = []
    for sec_name, start, end in ranges:
        pos = start
        limit = end - 12
        while pos <= limit:
            idx = data.find(MOVZ_D70A_UPPER3, pos, end)
            if idx < 0:
                break
            seq_off = idx - 1
            pos = idx + 1
            if seq_off < start or seq_off > limit or (seq_off % 4) != 0:
                continue
            w0, w1, w2 = struct.unpack_from("<3I", data, seq_off)
            if (w0 & INSN_MOVZ_MASK) != INSN_MOVZ_D70A:
                continue
            rd = w0 & 0x1F
            w1_op = w1 & INSN_MOVZ_MASK
            if w1_op == INSN_MOVK_ORIG:
                state = "original"
            elif w1_op == INSN_MOVK_PATCHED:
                state = "patched"
            else:
                continue
            if (w1 & 0x1F) != rd:
                continue
            if (w2 & INSN_STR_MASK) != (INSN_STR_OFF8 | rd):
                continue
            generic_hits.append((seq_off, rd, state, sec_name, start))
    generic_hits.sort(key=lambda item: item[0])
    return generic_hits, "register-agnostic"


def scan_unity_framework(data: bytes, macho: dict | None = None) -> dict:
    """对 UnityFramework 字节流执行动态特征码与 ADRP+LDR 解码扫描（覆盖 __TEXT,il2cpp 与 __TEXT,__text）。"""
    if macho is None:
        macho = parse_macho(data)

    ranges: list[tuple[str, int, int]] = []
    if macho and macho.get("code_sections"):
        for sec in macho["code_sections"]:
            start = sec["offset"]
            end = min(len(data), sec["offset"] + sec["size"])
            if end - start >= 12:
                ranges.append((sec["name"], start, end))
    if not ranges:
        ranges = [("raw", 0, len(data))]

    hits, match_mode = _scan_ranges_for_threshold(data, ranges)
    result: dict = {
        "unity_uuid": macho.get("uuid") if macho else None,
        "match_mode": match_mode,
        "scanned_sections": [name for name, _s, _e in ranges],
        "threshold_hits": [f"0x{off:x}" for off, _rd, _st, _sn, _ss in hits],
    }

    if len(hits) == 1:
        seq_off, rd, state, sec_name, sec_start = hits[0]
        patch_off = seq_off + 4
        cur = data[patch_off:patch_off + 4]
        result["threshold_section"] = sec_name
        result["threshold_seq_offset"] = f"0x{seq_off:x}"
        result["threshold_offset"] = f"0x{patch_off:x}"
        result["threshold_offset_int"] = patch_off
        result["threshold_register"] = f"w{rd}"
        result["threshold_rd"] = rd
        result["threshold_bytes"] = cur.hex()
        result["threshold_state"] = state

        design_off = _decode_design_offset(data, macho, seq_off) if seq_off >= sec_start + 12 else None
        if design_off is not None:
            dw, dh = struct.unpack_from("<2f", data, design_off)
            result["design_offset"] = f"0x{design_off:x}"
            result["design_offset_int"] = design_off
            result["design_value"] = [dw, dh]
            result["design_source"] = "adrp+ldr"
            result["design_is_default_16x9"] = (1900.0 < dw < 1940.0 and 1060.0 < dh < 1100.0)
        else:
            # 极端兜底：静态查找 1920.0f / 1080.0f
            dhits = find_all(data, DESIGN_SEQ_DEFAULT)
            result["design_hits"] = [f"0x{x:x}" for x in dhits]
            if dhits:
                fallback_off = dhits[-1]
                dw, dh = struct.unpack_from("<2f", data, fallback_off)
                result["design_offset"] = f"0x{fallback_off:x}"
                result["design_offset_int"] = fallback_off
                result["design_value"] = [dw, dh]
                result["design_source"] = "literal-fallback"
                result["design_is_default_16x9"] = True
            else:
                result["design_offset"] = None
                result["design_source"] = "not-found"
    elif len(hits) == 0:
        result["threshold_offset"] = None
        result["threshold_state"] = "not-found"
        result["design_offset"] = None
    else:
        result["threshold_offset"] = None
        result["threshold_state"] = "ambiguous"
        result["design_offset"] = None

    return result


# ---------------------------------------------------------------- CLI

def main() -> int:
    ap = argparse.ArgumentParser(description="动态特征码扫描 UnityFramework 补丁偏移")
    ap.add_argument(
        "target",
        nargs="?",
        type=Path,
        help="UnityFramework 路径或 .app 路径（留空则自动发现本机游戏）",
    )
    ap.add_argument("--bundle-id", help="自动发现时限定的 Bundle ID")
    ap.add_argument("--json", type=Path, help="把结果写成 JSON")
    args = ap.parse_args()

    target = args.target
    if target is None:
        target = discover_game_app(bundle_id=args.bundle_id)
        if target is None:
            print("[!] 未在本机自动找到《重返未来：1999》，请手动传入 .app 或 UnityFramework 路径", file=sys.stderr)
            return 1

    if not target.exists():
        print(f"[!] 找不到 {target}", file=sys.stderr)
        return 1

    binary = resolve_unity_binary(target)
    if binary is None or not binary.is_file():
        print(f"[!] 未在 {target} 内找到 UnityFramework", file=sys.stderr)
        return 1

    data = binary.read_bytes()
    macho = parse_macho(data)
    scan = scan_unity_framework(data, macho)

    print(f"file : {binary}")
    print(f"size : {len(data):,} B")
    if scan.get("unity_uuid"):
        print(f"uuid : {scan['unity_uuid']}")

    print(f"\n[1] 阈值特征码命中 ({scan['match_mode']}): {len(scan['threshold_hits'])} 处  {scan['threshold_hits']}")
    if scan.get("threshold_offset"):
        state_desc = "0.01f（原始）" if scan["threshold_state"] == "original" else "0.7537f（已打补丁）"
        sec_info = f", 段 __TEXT,{scan['threshold_section']}" if scan.get("threshold_section") else ""
        print(f"    movk 位于         : {scan['threshold_offset']}  (寄存器 {scan['threshold_register']}{sec_info})")
        print(f"    当前字节          : {scan['threshold_bytes']}")
        print(f"    当前阈值          : {state_desc}")
    elif scan["threshold_state"] == "not-found":
        print("    [!] 没找到特征码 —— 官方可能重写了适配逻辑，需要重新逆向")
    else:
        print("    [!] 命中多处，无法唯一定位 —— 为安全起见不自动改写")

    print("\n[2] 设计分辨率 (ADRP + LDR D0 推导)")
    if scan.get("design_offset"):
        dw, dh = scan["design_value"]
        ratio = dw / dh if dh else 0.0
        print(f"    位置              : {scan['design_offset']}  ({scan['design_source']})")
        print(f"    当前值            : {dw:g} x {dh:g}  (ratio {ratio:.4f})")
    else:
        print("    [!] 未能定位设计分辨率偏移")

    print("\n[结论]")
    ok = scan.get("threshold_state") in ("original", "patched")
    if scan.get("threshold_state") == "original":
        print("    动态特征码唯一命中，v2.0 启动壳会在运行时自动定位，无需修改任何硬编码偏移。")
    elif scan.get("threshold_state") == "patched":
        print("    磁盘上的 UnityFramework 已经打过阈值补丁，同样兼容 v2.0 启动壳。")
    else:
        print("    未能唯一命中特征码，当前游戏版本可能需要进一步分析。")

    if args.json:
        output = {
            "file": str(binary),
            "size": len(data),
            **{k: v for k, v in scan.items() if not k.endswith("_int") and k != "threshold_rd"},
        }
        args.json.write_text(json.dumps(output, indent=2, ensure_ascii=False))
        print(f"\n报告已写入 {args.json}")

    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())
