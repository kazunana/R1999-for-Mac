#!/usr/bin/env python3
"""
Reverse:1999 (重返未来：1999) iPad 版 —— 离线静态画面黑边 / 分辨率补丁工具

说明：
  日常在 macOS 上推荐使用 v2.0 自定义启动壳（shell.m 运行时动态内存补丁）与
  「R1999 Mac 助手」图形界面，无需直接修改磁盘上的 UnityFramework。
  本脚本保留用于离线静态修补已解包/PlayCover 副本，已升级为全动态 ARM64 特征码定位
  （不再依赖 v4.0.0 build 210 的硬编码偏移）。

原理：
  ZProj.ScreenAdaption（纯代码静态类）
      static float DesignWidth     = 1920.0f  // 由 cctor 中 ADRP + LDR D0 动态解码定位
      static float DesignHeight    = 1080.0f  // 紧随其后 4 字节
      static float WHRateThreshold = 0.01f    // cctor 立即数（动态特征码定位）

用法（对象必须是可重签运行的副本，例如 PlayCover 包或解包后的 IPA）：

    python3 patch_r1999.py <UnityFramework 或 .app 路径>
                           [--mode kill-letterbox|design-16x10|design-4x3|design-custom]
                           [--design 1440 1080] [--dry-run]

改完务必重签：
    codesign --force --sign - <UnityFramework.framework>
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

from locate_offset import (
    INSN_MOVK_ORIG,
    INSN_MOVK_PATCHED,
    resolve_unity_binary,
    scan_unity_framework,
)


def main() -> int:
    ap = argparse.ArgumentParser(description="动态定位并离线修补 UnityFramework 画面适配阈值/设计分辨率")
    ap.add_argument("target", type=Path, help="UnityFramework 或 .app 路径")
    ap.add_argument(
        "--mode",
        choices=["kill-letterbox", "design-16x10", "design-4x3", "design-custom"],
        default="kill-letterbox",
    )
    ap.add_argument("--design", nargs=2, type=float, default=[1440.0, 1080.0], metavar=("W", "H"))
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    binary = resolve_unity_binary(args.target)
    if binary is None or not binary.is_file():
        print(f"[!] 未在 {args.target} 下找到 UnityFramework", file=sys.stderr)
        return 1

    raw = binary.read_bytes()
    scan = scan_unity_framework(raw)
    print(f"target : {binary}")
    print(f"size   : {len(raw):,} B")
    if scan.get("unity_uuid"):
        print(f"uuid   : {scan['unity_uuid']}")

    if scan.get("threshold_state") not in ("original", "patched"):
        print(
            f"[!] 未能唯一命中 WHRateThreshold 特征码（状态：{scan.get('threshold_state')}），停止写入",
            file=sys.stderr,
        )
        return 2

    off_threshold = int(scan["threshold_offset_int"])
    rd = int(scan["threshold_rd"])
    orig_bytes = struct.pack("<I", INSN_MOVK_ORIG | rd)
    new_bytes = struct.pack("<I", INSN_MOVK_PATCHED | rd)

    data = bytearray(raw)
    print(f"阈值偏移       : 0x{off_threshold:x} (寄存器 w{rd}, 状态 {scan['threshold_state']})")

    # 1) 阈值补丁
    if data[off_threshold:off_threshold + 4] == orig_bytes:
        data[off_threshold:off_threshold + 4] = new_bytes
        print("阈值 patch     : movk #0x3c23 -> #0x3f40  (0.01f -> 0.7537f)")
    elif data[off_threshold:off_threshold + 4] == new_bytes:
        print("阈值 patch     : 已是 0.7537f，跳过")
    else:
        got = data[off_threshold:off_threshold + 4].hex()
        print(f"[!] 阈值处字节异常：{got}", file=sys.stderr)
        return 2

    # 2) 设计分辨率补丁（可选）
    if args.mode != "kill-letterbox":
        if scan.get("design_offset_int") is None:
            print("[!] 未能解码 DesignWidth/DesignHeight 地址，无法修改设计分辨率", file=sys.stderr)
            return 2
        off_design = int(scan["design_offset_int"])
        dw, dh = struct.unpack_from("<2f", data, off_design)
        if args.mode == "design-16x10":
            nw, nh = 1728.0, 1080.0
        elif args.mode == "design-4x3":
            nw, nh = args.design
        else:
            nw, nh = args.design
        print(f"设计分辨率偏移 : 0x{off_design:x} ({scan.get('design_source')})")
        print(f"设计分辨率 patch: {dw:g}x{dh:g} -> {nw:g}x{nh:g} (ratio {nw/nh:.4f})")
        data[off_design:off_design + 8] = struct.pack("<2f", nw, nh)

    if args.dry_run:
        print("\n[dry-run] 未写入")
        return 0

    backup = binary.with_suffix(binary.suffix + ".orig")
    if not backup.exists():
        backup.write_bytes(raw)
        print(f"备份           : {backup}")
    binary.write_bytes(data)
    print("写入完成。记得重签：codesign --force --sign - <UnityFramework.framework>")
    return 0


if __name__ == "__main__":
    sys.exit(main())
