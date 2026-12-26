#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# R1999 Mac 助手 (.app) 打包脚本
#   1. swift build -c release --product R1999App
#   2. 生成矢量绘制的 1024x1024 复古英伦绿金怀表图标并打包 AppIcon.icns
#   3. 组装 dist/R1999 Mac 助手.app（包含 Info.plist 与 ShellSources/）
#   4. 执行 Ad-hoc 签名并严格校验
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

APP_NAME="R1999 Mac 助手"
EXEC_NAME="R1999App"
BUNDLE_ID="com.kazunana.r1999mac"
APP_VERSION="1.0.0"
BUILD_NUMBER="100"

DIST_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
SHELL_RES_DIR="${RESOURCES_DIR}/ShellSources"
ARTWORK_RES_DIR="${RESOURCES_DIR}/Artwork"

BUILD_CONFIG="release"
SKIP_BUILD=0

for arg in "$@"; do
  case "${arg}" in
    --debug)
      BUILD_CONFIG="debug"
      ;;
    --skip-build)
      SKIP_BUILD=1
      ;;
    -h|--help)
      echo "用法: $0 [--debug] [--skip-build]"
      exit 0
      ;;
    *)
      echo "未知参数: ${arg}" >&2
      exit 1
      ;;
  esac
done

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/r1999-pkg.XXXXXX")"
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

cd "${REPO_ROOT}"

echo "==> [1/5] 编译 ${EXEC_NAME} (${BUILD_CONFIG})..."
if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  swift build -c "${BUILD_CONFIG}" --product "${EXEC_NAME}"
fi

BIN_DIR="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)"
BUILT_EXEC="${BIN_DIR}/${EXEC_NAME}"
if [[ ! -x "${BUILT_EXEC}" ]]; then
  echo "错误：未找到已编译可执行文件: ${BUILT_EXEC}" >&2
  exit 1
fi

echo "==> [2/5] 生成应用图标 (AppIcon.icns)..."
ICON_GEN_SWIFT="${TMP_DIR}/gen_icon.swift"
ICON_PNG="${TMP_DIR}/AppIcon_1024.png"
ICONSET_DIR="${TMP_DIR}/AppIcon.iconset"
ICNS_OUT="${TMP_DIR}/AppIcon.icns"
ICON_SOURCE_ART="${REPO_ROOT}/assets/artwork/icon_source.png"

if [[ -f "${ICON_SOURCE_ART}" ]]; then
  cat > "${ICON_GEN_SWIFT}" << 'SWIFT_ICON_EOF'
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else { exit(1) }
let srcPath = CommandLine.arguments[1]
let outPath = CommandLine.arguments[2]

let canvasSize: CGFloat = 1024.0
guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: 1024, height: 1024,
        bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ),
      let srcImg = NSImage(contentsOfFile: srcPath),
      let srcCG = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    exit(1)
}

func rgba(_ hex: UInt32, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: colorSpace, components: [
        CGFloat((hex >> 16) & 0xFF) / 255.0,
        CGFloat((hex >> 8) & 0xFF) / 255.0,
        CGFloat(hex & 0xFF) / 255.0,
        a
    ])!
}

let inset: CGFloat = 74.0
let tileRect = CGRect(x: inset, y: inset, width: canvasSize - inset * 2, height: canvasSize - inset * 2)
let cornerRadius: CGFloat = 200.0
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(0x000000, 0.5))
ctx.addPath(tilePath)
ctx.setFillColor(rgba(0x0E0D13))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(srcCG, in: tileRect)
ctx.restoreGState()

// Champagne-gold hairline rim
ctx.addPath(tilePath)
ctx.setStrokeColor(rgba(0xE2BE7A, 0.85))
ctx.setLineWidth(12.0)
ctx.strokePath()

guard let outCG = ctx.makeImage(),
      let pngData = NSBitmapImageRep(cgImage: outCG).representation(using: .png, properties: [:]) else {
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outPath))
SWIFT_ICON_EOF
  swift "${ICON_GEN_SWIFT}" "${ICON_SOURCE_ART}" "${ICON_PNG}"
else
cat > "${ICON_GEN_SWIFT}" << 'SWIFT_EOF'
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: gen_icon.swift <output_png_path>\n", stderr)
    exit(1)
}
let outPath = CommandLine.arguments[1]

let canvasSize: CGFloat = 1024.0
let intSize = Int(canvasSize)

guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil,
        width: intSize,
        height: intSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

func rgba(_ hex: UInt32, _ a: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: colorSpace, components: [r, g, b, a])!
}

// macOS icon safe inset (~76px on 1024px grid) with squircle-like rounded rect
let inset: CGFloat = 74.0
let tileRect = CGRect(x: inset, y: inset, width: canvasSize - inset * 2, height: canvasSize - inset * 2)
let cornerRadius: CGFloat = 200.0
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// Outer soft drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(0x06100D, 0.45))
ctx.addPath(tilePath)
ctx.setFillColor(rgba(0x11251E))
ctx.fillPath()
ctx.restoreGState()

// Clip to icon tile
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

// Deep botanical emerald radial background gradient
if let bgGrad = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgba(0x214C3E), rgba(0x142D25), rgba(0x0B1B16)] as CFArray,
    locations: [0.0, 0.58, 1.0]
) {
    let center = CGPoint(x: canvasSize * 0.5, y: canvasSize * 0.56)
    ctx.drawRadialGradient(bgGrad, startCenter: center, startRadius: 40, endCenter: center, endRadius: 560, options: [.drawsAfterEndLocation])
}

// Subtle vertical suitcase leather grain lines
ctx.setStrokeColor(rgba(0xE2C88D, 0.04))
ctx.setLineWidth(2.0)
for x in stride(from: inset + 36, to: canvasSize - inset, by: 28) {
    ctx.move(to: CGPoint(x: x, y: inset))
    ctx.addLine(to: CGPoint(x: x, y: canvasSize - inset))
}
ctx.strokePath()

// Suitcase brass corner straps (four warm brass triangles/clasps)
let cornerLen: CGFloat = 112.0
let cornerPoints: [(CGPoint, CGPoint, CGPoint)] = [
    (CGPoint(x: tileRect.minX, y: tileRect.maxY), CGPoint(x: tileRect.minX + cornerLen, y: tileRect.maxY), CGPoint(x: tileRect.minX, y: tileRect.maxY - cornerLen)),
    (CGPoint(x: tileRect.maxX, y: tileRect.maxY), CGPoint(x: tileRect.maxX - cornerLen, y: tileRect.maxY), CGPoint(x: tileRect.maxX, y: tileRect.maxY - cornerLen)),
    (CGPoint(x: tileRect.minX, y: tileRect.minY), CGPoint(x: tileRect.minX + cornerLen, y: tileRect.minY), CGPoint(x: tileRect.minX, y: tileRect.minY + cornerLen)),
    (CGPoint(x: tileRect.maxX, y: tileRect.minY), CGPoint(x: tileRect.maxX - cornerLen, y: tileRect.minY), CGPoint(x: tileRect.maxX, y: tileRect.minY + cornerLen))
]
for (p1, p2, p3) in cornerPoints {
    ctx.beginPath()
    ctx.move(to: p1)
    ctx.addLine(to: p2)
    ctx.addLine(to: p3)
    ctx.closePath()
    ctx.setFillColor(rgba(0xC5A059, 0.14))
    ctx.fillPath()
}

// Inner inset brass suitcase border
let innerRect = tileRect.insetBy(dx: 36, dy: 36)
let innerPath = CGPath(roundedRect: innerRect, cornerWidth: cornerRadius - 26, cornerHeight: cornerRadius - 26, transform: nil)
ctx.addPath(innerPath)
ctx.setStrokeColor(rgba(0xD8B978, 0.42))
ctx.setLineWidth(3.0)
ctx.strokePath()

// Victorian Chronometer Dial in Center
let dialCenter = CGPoint(x: canvasSize / 2.0, y: canvasSize / 2.0)

// Outer brass bezel halo
let outerDialR: CGFloat = 316.0
ctx.setStrokeColor(rgba(0xE2C88D, 0.88))
ctx.setLineWidth(7.0)
ctx.strokeEllipse(in: CGRect(x: dialCenter.x - outerDialR, y: dialCenter.y - outerDialR, width: outerDialR * 2, height: outerDialR * 2))

// Secondary hairline bezel
let midDialR: CGFloat = 294.0
ctx.setStrokeColor(rgba(0xC5A059, 0.55))
ctx.setLineWidth(2.5)
ctx.strokeEllipse(in: CGRect(x: dialCenter.x - midDialR, y: dialCenter.y - midDialR, width: midDialR * 2, height: midDialR * 2))

// Inner dial plate (richer dark emerald medallion)
let plateR: CGFloat = 248.0
if let plateGrad = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgba(0x16342A), rgba(0x0D1F19)] as CFArray,
    locations: [0.0, 1.0]
) {
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: dialCenter.x - plateR, y: dialCenter.y - plateR, width: plateR * 2, height: plateR * 2))
    ctx.clip()
    ctx.drawLinearGradient(plateGrad, start: CGPoint(x: dialCenter.x, y: dialCenter.y + plateR), end: CGPoint(x: dialCenter.x, y: dialCenter.y - plateR), options: [])
    ctx.restoreGState()
}

ctx.setStrokeColor(rgba(0xD5B46F, 0.72))
ctx.setLineWidth(3.5)
ctx.strokeEllipse(in: CGRect(x: dialCenter.x - plateR, y: dialCenter.y - plateR, width: plateR * 2, height: plateR * 2))

// 60 chronometer tick marks between plateR and midDialR
for i in 0..<60 {
    let angle = CGFloat(i) * (.pi * 2.0 / 60.0)
    let isMajor = (i % 5 == 0)
    let r1 = isMajor ? plateR + 8.0 : plateR + 18.0
    let r2 = midDialR - 6.0
    ctx.setStrokeColor(isMajor ? rgba(0xE8CF96, 0.92) : rgba(0xC5A059, 0.45))
    ctx.setLineWidth(isMajor ? 4.5 : 2.0)
    ctx.move(to: CGPoint(x: dialCenter.x + cos(angle) * r1, y: dialCenter.y + sin(angle) * r1))
    ctx.addLine(to: CGPoint(x: dialCenter.x + cos(angle) * r2, y: dialCenter.y + sin(angle) * r2))
    ctx.strokePath()
}

// 4 Cardinal Brass Diamonds
let diamondR = outerDialR
for deg in [0.0, 90.0, 180.0, 270.0] {
    let rad = CGFloat(deg * .pi / 180.0)
    let px = dialCenter.x + cos(rad) * diamondR
    let py = dialCenter.y + sin(rad) * diamondR
    let d: CGFloat = 18.0
    ctx.beginPath()
    ctx.move(to: CGPoint(x: px, y: py + d))
    ctx.addLine(to: CGPoint(x: px + d * 0.75, y: py))
    ctx.addLine(to: CGPoint(x: px, y: py - d))
    ctx.addLine(to: CGPoint(x: px - d * 0.75, y: py))
    ctx.closePath()
    ctx.setFillColor(rgba(0xE9D097))
    ctx.fillPath()
}

// Subtle ornamental horizontal rules above & below "1999"
func drawRule(y: CGFloat, halfWidth: CGFloat) {
    ctx.setStrokeColor(rgba(0xC5A059, 0.65))
    ctx.setLineWidth(2.4)
    ctx.move(to: CGPoint(x: dialCenter.x - halfWidth, y: y))
    ctx.addLine(to: CGPoint(x: dialCenter.x + halfWidth, y: y))
    ctx.strokePath()

    // Small center diamond on rule
    let d: CGFloat = 7.5
    ctx.beginPath()
    ctx.move(to: CGPoint(x: dialCenter.x, y: y + d))
    ctx.addLine(to: CGPoint(x: dialCenter.x + d, y: y))
    ctx.addLine(to: CGPoint(x: dialCenter.x, y: y - d))
    ctx.addLine(to: CGPoint(x: dialCenter.x - d, y: y))
    ctx.closePath()
    ctx.setFillColor(rgba(0xE2C88D))
    ctx.fillPath()
}
drawRule(y: dialCenter.y + 92, halfWidth: 118)
drawRule(y: dialCenter.y - 82, halfWidth: 118)

// Draw serif typography using NSGraphicsContext
let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx

let goldText = NSColor(srgbRed: 0.91, green: 0.80, blue: 0.56, alpha: 1.0)
let subText  = NSColor(srgbRed: 0.78, green: 0.65, blue: 0.40, alpha: 0.92)

let mainFont = NSFont(name: "Georgia-Bold", size: 150)
    ?? NSFont(name: "TimesNewRomanPS-BoldMT", size: 150)
    ?? NSFont.systemFont(ofSize: 150, weight: .bold)

let mainShadow = NSShadow()
mainShadow.shadowColor = NSColor(srgbRed: 0.02, green: 0.06, blue: 0.04, alpha: 0.7)
mainShadow.shadowOffset = NSSize(width: 0, height: -5)
mainShadow.shadowBlurRadius = 10

let mainAttrs: [NSAttributedString.Key: Any] = [
    .font: mainFont,
    .foregroundColor: goldText,
    .kern: 4.0,
    .shadow: mainShadow
]
let titleStr = NSAttributedString(string: "1999", attributes: mainAttrs)
let titleSize = titleStr.size()
titleStr.draw(at: NSPoint(
    x: dialCenter.x - titleSize.width / 2.0,
    y: dialCenter.y - titleSize.height / 2.0 + 10.0
))

// Top small Roman/editorial inscription
let topFont = NSFont(name: "Georgia", size: 28) ?? NSFont.systemFont(ofSize: 28, weight: .medium)
let topAttrs: [NSAttributedString.Key: Any] = [
    .font: topFont,
    .foregroundColor: subText,
    .kern: 6.0
]
let topStr = NSAttributedString(string: "SUITCASE", attributes: topAttrs)
let topSize = topStr.size()
topStr.draw(at: NSPoint(
    x: dialCenter.x - topSize.width / 2.0,
    y: dialCenter.y + 114.0
))

// Bottom inscription
let botFont = NSFont(name: "Georgia", size: 26) ?? NSFont.systemFont(ofSize: 26, weight: .medium)
let botAttrs: [NSAttributedString.Key: Any] = [
    .font: botFont,
    .foregroundColor: subText,
    .kern: 5.0
]
let botStr = NSAttributedString(string: "MAC EDITION", attributes: botAttrs)
let botSize = botStr.size()
botStr.draw(at: NSPoint(
    x: dialCenter.x - botSize.width / 2.0,
    y: dialCenter.y - 134.0
))

NSGraphicsContext.restoreGraphicsState()

// Outer brushed brass edge rim on icon tile
ctx.restoreGState()
ctx.addPath(tilePath)
ctx.setStrokeColor(rgba(0xD9B974, 0.85))
ctx.setLineWidth(10.0)
ctx.strokePath()

// Save PNG
guard let cgImage = ctx.makeImage() else {
    fputs("Failed to create CGImage\n", stderr)
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
do {
    try pngData.write(to: URL(fileURLWithPath: outPath))
} catch {
    fputs("Failed to write PNG: \(error)\n", stderr)
    exit(1)
}
SWIFT_EOF

swift "${ICON_GEN_SWIFT}" "${ICON_PNG}"
fi

mkdir -p "${ICONSET_DIR}"
for px in 16 32 128 256 512; do
  sips -z "${px}" "${px}" "${ICON_PNG}" --out "${ICONSET_DIR}/icon_${px}x${px}.png" >/dev/null
  px2=$((px * 2))
  sips -z "${px2}" "${px2}" "${ICON_PNG}" --out "${ICONSET_DIR}/icon_${px}x${px}@2x.png" >/dev/null
done

iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_OUT}"

echo "==> [3/5] 组装应用包: ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${SHELL_RES_DIR}" "${ARTWORK_RES_DIR}"

cp "${BUILT_EXEC}" "${MACOS_DIR}/${EXEC_NAME}"
chmod +x "${MACOS_DIR}/${EXEC_NAME}"

cp "${ICNS_OUT}" "${RESOURCES_DIR}/AppIcon.icns"

# 打包启动壳源码，使 .app 脱离仓库目录也可独立编译部署
cp "${REPO_ROOT}/shell/entry.s" "${SHELL_RES_DIR}/entry.s"
cp "${REPO_ROOT}/shell/shell.m" "${SHELL_RES_DIR}/shell.m"

# 打包精选视觉素材（若存在）
if [[ -d "${REPO_ROOT}/assets/artwork" ]]; then
  cp -R "${REPO_ROOT}/assets/artwork/." "${ARTWORK_RES_DIR}/"
fi

printf 'APPL????' > "${CONTENTS_DIR}/PkgInfo"

cat > "${CONTENTS_DIR}/Info.plist" << PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>重返未来：1999 Mac 助手</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <true/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
</dict>
</plist>
PLIST_EOF

echo "==> [4/5] 执行 Ad-hoc 代码签名..."
codesign --force --sign - "${APP_BUNDLE}"

echo "==> [5/5] 校验签名与包结构..."
codesign --verify --strict --verbose=2 "${APP_BUNDLE}"

APP_SIZE="$(du -sh "${APP_BUNDLE}" | awk '{print $1}')"
echo ""
echo "打包完成：${APP_BUNDLE} (${APP_SIZE})"
echo "提示：可直接双击打开，或运行 open \"${APP_BUNDLE}\""
