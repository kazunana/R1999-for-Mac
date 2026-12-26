"""Stage and sign a PlayCover installation before atomically replacing it on macOS."""
from __future__ import annotations

import ctypes
import fcntl
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from locate_offset import scan_unity_framework


def find_akinterface_source() -> Path | None:
    """按优先级在常见位置查找 PlayTools.framework/PlugIns/AKInterface.bundle。"""
    home = Path.home()
    candidates: list[Path] = []
    env_dir = os.environ.get("PLAYTOOLS_FW_DIR")
    if env_dir:
        candidates.append(Path(env_dir))
    candidates.extend([
        home / "Library/Frameworks",
        Path("/Applications/PlayCover.app/Contents/Frameworks"),
        home / "Applications/PlayCover.app/Contents/Frameworks",
    ])

    seen: set[Path] = set()
    for fw_dir in candidates:
        if fw_dir in seen:
            continue
        seen.add(fw_dir)
        source = fw_dir / "PlayTools.framework/PlugIns/AKInterface.bundle"
        if (source / "Contents/MacOS/AKInterface").is_file():
            return source
    return None


def update_cached_offsets_if_configured(scan: dict) -> None:
    """若 ~/Library/Application Support/R1999Mac/config.plist 已存在，更新偏移缓存以加速启动。"""
    cfg_path = Path.home() / "Library/Application Support/R1999Mac/config.plist"
    if not cfg_path.is_file():
        return
    try:
        with cfg_path.open("rb") as fh:
            data = plistlib.load(fh)
        if not isinstance(data, dict):
            return
        if scan.get("threshold_offset_int") is not None:
            data["cachedThresholdOffset"] = int(scan["threshold_offset_int"])
        if scan.get("design_offset_int") is not None:
            data["cachedDesignOffset"] = int(scan["design_offset_int"])
        if scan.get("unity_uuid"):
            data["cachedUnityUUID"] = str(scan["unity_uuid"])
        tmp = cfg_path.with_suffix(".plist.tmp")
        with tmp.open("wb") as fh:
            plistlib.dump(data, fh, fmt=plistlib.FMT_XML, sort_keys=False)
        os.replace(tmp, cfg_path)
    except Exception:
        # 缓存写入失败不影响主流程（shell.m 会在运行时动态扫描）
        pass


def deploy(app: Path, binary: Path, bundle_id: str) -> None:
    with (app / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    executable = info["CFBundleExecutable"]
    if (
        info["CFBundleIdentifier"] != bundle_id
        or Path(executable).name != executable
        or not (app / executable).is_file()
        or (app / "Wrapper").exists()
    ):
        raise ValueError("目标必须是 PlayCover 导入的游戏包")

    framework = app / "Frameworks/UnityFramework.framework/UnityFramework"
    if not framework.is_file():
        raise ValueError("缺少 UnityFramework，目标游戏包不完整")

    scan = scan_unity_framework(framework.read_bytes())
    if scan.get("threshold_state") not in ("original", "patched"):
        raise ValueError(
            f"未在 UnityFramework 中唯一命中 WHRateThreshold 特征码（状态：{scan.get('threshold_state')}），"
            "请先运行 python3 locate_offset.py 检查"
        )
    print(
        f"动态特征码验证通过：threshold={scan.get('threshold_offset')} "
        f"({scan.get('threshold_register')}, {scan.get('threshold_state')}), "
        f"design={scan.get('design_offset')}"
    )

    with tempfile.TemporaryDirectory(dir=app.parent, prefix=".r1999-") as folder:
        stage = Path(folder) / app.name
        subprocess.run(["/bin/cp", "-cRp", app, stage], check=True)
        plugin = Path("PlugIns/AKInterface.bundle")
        if not (stage / plugin / "Contents/MacOS/AKInterface").is_file():
            ak_source = find_akinterface_source()
            if ak_source is None:
                raise ValueError(
                    "PlayTools 缺少 AKInterface.bundle，请先打开一次 PlayCover 或在设置中安装 PlayTools"
                )
            subprocess.run(["/usr/bin/ditto", ak_source, stage / plugin], check=True)
        entitlements = subprocess.check_output(
            ["codesign", "-d", "--entitlements", "-", "--xml", app]
        )
        signing = ["codesign", "--force", "--sign", "-"]
        if entitlements:
            plistlib.loads(entitlements)
            path = Path(folder) / "entitlements.plist"
            path.write_bytes(entitlements)
            signing.extend(["--entitlements", path])
        shutil.copy2(binary, stage / executable)
        subprocess.run([*signing, stage], check=True)
        subprocess.run(["codesign", "--verify", "--strict", stage], check=True)
        # Darwin RENAME_SWAP keeps the installed bundle available throughout.
        libc = ctypes.CDLL(None, use_errno=True)
        if libc.renamex_np(os.fsencode(stage), os.fsencode(app), 2):
            error = ctypes.get_errno()
            raise OSError(error, os.strerror(error))

    update_cached_offsets_if_configured(scan)
    print(f"部署完成 {app}")


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit("用法: python3 deploy.py <PlayCoverApp路径> <编译后的壳路径> <BundleID>")
    app, binary = map(Path, sys.argv[1:3])
    try:
        directory = os.open(app.parent, os.O_RDONLY)
        try:
            fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
            deploy(app, binary, sys.argv[3])
        finally:
            os.close(directory)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"部署失败 {exc}")
