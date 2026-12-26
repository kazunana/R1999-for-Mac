#!/usr/bin/env python3
"""
extract.py — 从本机已安装的正版 app 读取信息并自检（只读）

不会复制、导出、打包任何游戏文件。只在本地读取元信息 + 动态特征码定位补丁偏移，
可选输出 report.json。

用法:
    python3 extract.py                             # 自动发现本机 /Applications/1999.app 等
    python3 extract.py --app "/Applications/1999.app"
    python3 extract.py --app <path> --json report.json

支持两种布局:
    macOS App Store 包装:  <app>/Wrapper/1999.app/
    PlayCover 拍平布局:    <app>/
"""
from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import struct
import sys
from pathlib import Path

from locate_offset import (
    discover_game_app,
    parse_macho,
    resolve_bundle,
    scan_unity_framework,
)


def main() -> int:
    ap = argparse.ArgumentParser(description="只读扫描本机已安装的《重返未来：1999》并验证 v2.0 兼容性")
    ap.add_argument("--app", type=Path, help="游戏 .app 路径（留空则自动发现）")
    ap.add_argument("--bundle-id", help="自动发现时限定的 Bundle ID")
    ap.add_argument("--json", type=Path, default=Path("report.json"), help="输出 JSON 报告路径")
    args = ap.parse_args()

    app = args.app
    if app is None:
        app = discover_game_app(bundle_id=args.bundle_id)
        if app is None:
            print(
                "[!] 未在本机自动找到《重返未来：1999》（已检查 /Applications/1999.app、"
                "/Applications/重返未来：1999.app、~/Applications 及扫描 Wrapper Bundle ID）。\n"
                "    请先从 Mac App Store 安装，或用 --app 指定安装路径。",
                file=sys.stderr,
            )
            return 1

    if not app.exists():
        print(f"[!] 找不到 {app}\n    用 --app 指定你的安装路径", file=sys.stderr)
        return 1

    bundle = resolve_bundle(app)
    if bundle is None:
        print(f"[!] {app} 里没有 UnityFramework，可能不是《重返未来：1999》或布局不认识", file=sys.stderr)
        return 1

    report: dict = {"app": str(app), "bundle": str(bundle)}
    print(f"app        : {app}")
    print(f"bundle     : {bundle}")

    # Info.plist
    exec_name = "1999"
    plist_path = bundle / "Info.plist"
    if plist_path.is_file():
        with plist_path.open("rb") as fh:
            pl = plistlib.load(fh)
        exec_name = pl.get("CFBundleExecutable", "1999")
        report["bundle_id"] = pl.get("CFBundleIdentifier")
        report["display_name"] = pl.get("CFBundleDisplayName") or pl.get("CFBundleName")
        report["short_version"] = pl.get("CFBundleShortVersionString")
        report["build"] = pl.get("CFBundleVersion")
        report["supported_platforms"] = pl.get("CFBundleSupportedPlatforms")
        report["requires_iphoneos"] = pl.get("LSRequiresIPhoneOS")
        report["requires_fullscreen"] = pl.get("UIRequiresFullScreen")
        print(f"bundle id  : {report['bundle_id']}")
        print(f"version    : {report['short_version']} (build {report['build']})")
        print(f"platform   : {report['supported_platforms']}  LSRequiresIPhoneOS={report['requires_iphoneos']}")

    # 主可执行（加密状态）
    main_bin = bundle / exec_name
    if main_bin.is_file():
        d = main_bin.read_bytes()
        m = parse_macho(d)
        crypts = m["cryptids"] if m else []
        report["main_exec"] = {
            "path": str(main_bin),
            "size": len(d),
            "sha256": hashlib.sha256(d).hexdigest(),
            "cryptid": [c["cryptid"] for c in crypts],
        }
        print(f"\n主可执行    : {len(d):,} B  cryptid={[c['cryptid'] for c in crypts] or 'none'}")
        if crypts and any(c["cryptid"] == 1 for c in crypts):
            print("             → FairPlay 加密（本项目不执行它，用自写壳顶替）")

    # UnityFramework
    uf = bundle / "Frameworks" / "UnityFramework.framework" / "UnityFramework"
    ud = uf.read_bytes()
    m = parse_macho(ud)
    crypts = m["cryptids"] if m else []
    report["unityframework"] = {
        "path": str(uf),
        "size": len(ud),
        "sha256": hashlib.sha256(ud).hexdigest(),
        "uuid": m.get("uuid") if m else None,
        "cryptid": [c["cryptid"] for c in crypts],
        "segments": m["segments"] if m else [],
    }
    print(f"\nUnityFramework: {len(ud):,} B  UUID={m.get('uuid') if m else 'unknown'}  cryptid={[c['cryptid'] for c in crypts] or 'none'}")
    if not crypts or all(c["cryptid"] == 0 for c in crypts):
        print("             → 明文，可静态分析、可在运行时加载")
    for s in (m["segments"] if m else []):
        if s["name"] in ("__TEXT", "__DATA_CONST", "__DATA", "__LINKEDIT"):
            print(f"    {s['name']:<12} vmaddr=0x{s['vmaddr']:x}  fileoff=0x{s['fileoff']:x}  size={s['filesize']:,}")

    # global-metadata
    md = bundle / "Data" / "Managed" / "Metadata" / "global-metadata.dat"
    if md.is_file():
        md_bytes = md.read_bytes()
        magic = struct.unpack_from("<I", md_bytes, 0)[0]
        version = struct.unpack_from("<i", md_bytes, 4)[0]
        report["global_metadata"] = {
            "path": str(md),
            "size": len(md_bytes),
            "sha256": hashlib.sha256(md_bytes).hexdigest(),
            "magic": f"0x{magic:08x}",
            "version": version,
        }
        print(f"\nglobal-metadata: {len(md_bytes):,} B  version={version}  magic=0x{magic:08x}")

    # 动态特征码定位
    print("\n[动态特征码定位]")
    loc = scan_unity_framework(ud, m)
    clean_loc = {k: v for k, v in loc.items() if not k.endswith("_int") and k != "threshold_rd"}
    report["patch"] = clean_loc
    print(f"    匹配模式       : {loc['match_mode']}")
    print(f"    阈值特征码命中 : {loc['threshold_hits']}  → {loc.get('threshold_state')}")
    if loc.get("threshold_offset"):
        print(f"    阈值偏移       : {loc['threshold_offset']} ({loc.get('threshold_register')})  bytes={loc['threshold_bytes']}")
    if loc.get("design_offset"):
        dw, dh = loc["design_value"]
        print(f"    设计分辨率偏移 : {loc['design_offset']} ({loc.get('design_source')})  → {dw:g} x {dh:g}")
    else:
        print("    设计分辨率偏移 : 未定位")

    ok = loc.get("threshold_state") in ("original", "patched")
    print("\n[结论]")
    if loc.get("threshold_state") == "original":
        print("    动态特征码唯一命中，完全兼容 v2.0 启动壳（可直接打开「R1999 Mac 助手」或运行 ./r1999 deploy）。")
    elif loc.get("threshold_state") == "patched":
        print("    该副本磁盘上已打过阈值补丁，同样兼容 v2.0 启动壳。")
    else:
        print("    未能唯一命中特征码 —— 请运行 python3 locate_offset.py 人工确认，或等待项目适配。")

    if args.json:
        args.json.write_text(json.dumps(report, indent=2, ensure_ascii=False))
        print(f"\n报告已写入 {args.json}")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())
