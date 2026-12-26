# R1999-for-Mac · R1999 Mac アシスタント

**Apple Silicon Mac で『リバース：1999』を黒帯なし 16:9 自由リサイズ・実測 4K 超 Retina 描画＆115+ FPS 高リフレッシュレート・ネイティブ操作で快適にプレイ。**

Mac App Store の iPad 版『リバース：1999』（Reverse: 1999）は `4:3` ウィンドウ固定で、フルスクリーン時に四方を黒枠で囲まれます。本プロジェクトは、ネイティブ macOS SwiftUI アプリ **「R1999 Mac 助手」**・macOS 27 の W^X / TCC 制約にも対応した動的 ARM64 特徴码スキャンエンジン・CLI ツール一式を提供し、ご自身の App Store 正規インストールを PlayCover 経由で快適な Mac デスクトップ体験へと最適化します。

[中文](README.md) · [English](README.en.md) · [図解ガイド（guide.html）](guide.html)

> **著作権およびコンプライアンスについて**：本リポジトリには**ゲーム本体の実行ファイル、IPA パッケージ、`UnityFramework` バイナリ、暗号鍵は一切含まれていません**。ご自身が Mac App Store から無料で正規インストールしたコピーをローカルで快適に動作させるための互換性補助ツールです。`assets/artwork/` に収録された公式ビジュアル・UI 素材の著作権は Bluepoch（深藍互動）に帰属し、非営利の個人ランチャー画面表示のみに使用しています。

---

## 1. クイックスタート：ネイティブ macOS アプリ「R1999 Mac 助手」

### 事前準備

1. **動作環境**：Apple Silicon Mac（M1〜M5）、macOS 14.0 以上（macOS 26.x / 27.x 実機検証済み）。
2. **正規ゲームのインストール**：ご自身の Apple ID で Mac App Store から iPad 版『リバース：1999』をインストールしてください（`/Applications/1999.app` やローカライズ名称を自動検出します）。
3. **Xcode Command Line Tools の導入**：
   ```bash
   xcode-select --install
   ```
4. **PlayCover 3.x の導入**：[PlayCover 3.1.0 リリースページ](https://github.com/PlayCover/PlayCover/releases/tag/3.1.0)からダウンロードして「アプリケーション」にコピーし、アプリライブラリが表示されるまで一度起動してください。
   > **macOS Gatekeeper の注意点**：PlayCover の初回起動時に「開発元を検証できないため開けません」とブロックされた場合は、**「システム設定 → プライバシーとセキュリティ」**の下部にある**「このまま開く」**をクリックして許可してください。

### アプリのビルドと起動

```bash
git clone https://github.com/kazunana/R1999-for-Mac.git
cd R1999-for-Mac

# スタンドアロンアプリ dist/R1999 Mac 助手.app をビルド＆パッケージ
./scripts/package-app.sh

# または自動ビルドしてそのまま起動
./r1999 app
```

生成された `.app` はローカルで ad-hoc 署名済みです。内蔵の **4 ステップ導入ウィザード** に沿って進めるだけで完了します：
1. **ステップ I（環境診断）**：Apple Silicon・Xcode CLT・PlayCover・PlayTools・App Store ゲームを自動チェック。
2. **ステップ II（ローカル IPA 作成）**：カスタム起動シェルをビルドして動的特徴码を検証し、APFS コピーオンライト + `zip -0`（3.6 GB を約 17 秒・GB/％リアルタイム進捗付き）でインポート用 IPA を生成（元の App Store アプリは一切変更しません）。
3. **ステップ III（PlayCover へインポート）**：生成された IPA を PlayCover にドラッグ＆ドロップ（初回ブロック時は「プライバシーとセキュリティ → このまま開く」）、アイコン表示後に再検出。
4. **ステップ IV（ワンクリック適用＆起動）**：起動シェルをアトミック置換し、`AKInterface.bundle` を補完、**PlayCover ネイティブマウス／キーボードモード**を有効化して `/Applications` にショートカットを作成します。

---

## 2. 主な機能

- **ハードコード不要の動的 ARM64 スキャン**：`UnityFramework` 内の全実行可能 `__TEXT` セクション（`__TEXT,il2cpp` / `__TEXT,__text`）から `WHRateThreshold` 命令列を動的検出し、直前の `ADRP + LDR D0` から `DesignWidth / DesignHeight` を厳密に復号します。中国版 **v4.0.0（build 210）** および **v4.1.0（build 220）**（`threshold=0x5534620` / `design=0x6e6f080`）で実機検証済み。
- **16:9 ゼロ黒帯ウィンドウ＆4K 超 Retina 描画**：`WHRateThreshold` を `0.01f → 0.7537f` へ緩和し黒帯マスクを無効化。**16:9 ウィンドウモードおよび 16:9 外部ディスプレイでは完全に黒帯ゼロ**になります。
  > **16:10 画面および解像度に関する正直な仕様説明**：PlayCover + Unity の描画出力は厳密に **16:9** です。MacBook の 16:10 内蔵ディスプレイで macOS フルスクリーンにすると上下に約 5% の細い余白が自然に残ります（画面を引き伸ばすことはなく、App Store 版の 4:3 四方黒枠は完全に解消されます）。また `DesignWidth/DesignHeight`（既定 `1920×1080`）は Unity の **UI 基準比率**であり 1080p 描画上限ではないため、ウィンドウ拡大時は Retina Metal で **4K 超**まで描画されます（既定のネイティブ 16:9 を推奨）。
- **実機検証済み 120Hz 解放＆シェル内蔵 Metal Performance HUD**：`CADisplayLink`（`displayLinkWithTarget:selector:` / `setPreferredFrameRateRange:` / `setPreferredFramesPerSecond:`）を能動制御し、シェル入口から `MTL_HUD_ENABLED=1` を注入（PlayCover 側の TCC `Could not write domain` エラーを回避）。**Apple Silicon M5 実機にて `4676×2630`・`115+ FPS` を Metal HUD で確認済み**です（3D／戦闘が滑らかになる一方、Live2D 立ち絵や一部 UI はゲーム側が 30/60fps で制作されています）。
- **macOS 27 W^X / サンドボックス TCC 完全対応**：
  - デプロイ時に `UnityFramework` へ可逆ディスク事前パッチ＋ネスト ad-hoc 再署名を実施し、Apple Silicon / macOS 27 の厳格な W^X（`vm_protect kr=2`）を回避。
  - 署名済み `.app` 内に `r1999-config.plist` を同梱することで、macOS 27 サンドボックス TCC 制限下でも設定変更を確実に反映。
- **PlayCover ネイティブ操作モード**：キーマッピングを無効化しスクロールや直接文字入力を有効にすることで、ログイン欄にフォーカスが入らない問題を解決（設定ファイル未作成時も自動で初期化）。
- **ホットアップデート＆ネットワーク修正**：macCatalyst 環境で 629 KB 停止・`Network is unreachable` を引き起こす `NSURLSession` バックグラウンドセッションを自動的にデフォルトセッションへ切替。IPv6 経路がない環境向けに任意で有効化できる **IPv4 強制フォールバック** も搭載。
- **リアルタイム診断＆安全なゴミ箱アンインストール**：Mach-O・UUID・`cryptid`・動的オフセット・`shell-last-run.log` をアプリ内で確認でき、不要ファイルは項目選択のうえ**ゴミ箱へ移動**（`FileManager.trashItem`）のみで安全に整理できます。

---

## 3. 技術アーキテクチャ概要

1. **復号済み IPA は不要**：App Store 正規アプリで FairPlay 暗号化（`cryptid=1`）されているのは約 70–90 KB の Unity iOS 起動スタブ（`1999`）のみで、IL2CPP 本体を含む約 144 MB の `UnityFramework` は平文（`cryptid=0`）です。オープンソースの `shell/entry.s`（PlayCover 注入パスによる上書きを防ぐ `.space 0x1200` ガード付き）＋ `shell/shell.m` で起動スタブのみを置き換えます。
2. **ディスク事前パッチ・同梱設定・シェル Metal HUD**：デプロイ時に PlayCover 側コピーの `UnityFramework` へ可逆事前パッチ＋再署名を適用し、`.app` 内に `r1999-config.plist`（`enableMetalHUD` を含む）を同梱、診断ログを `shell-last-run.log` に出力します。
3. **互換性**：中国版 `com.bluepoch.m.reverse1999` **v4.0.0 (build 210)**・**v4.1.0 (build 220)** および Apple Silicon M5 + macOS 27（`4676×2630` / `115+ FPS`）で検証済み。国際版（`com.bluepoch.m.en.reverse1999.ios`）・日本版も動的スキャンで対応可能（`swift run r1999-cli scan` や `python3 locate_offset.py` で事前確認できます）。

---

## 4. CLI クイックリファレンス

```bash
./r1999 app                    # 未ビルドならビルドして R1999 Mac 助手.app を起動
./r1999 scan                   # 本機ゲームを自動検出し読み取り専用スキャンを実行
./r1999 deploy                 # シェルビルド・動的検証・PlayCover へアトミック適用
./r1999 install                # /Applications に Finder ショートカットを作成
./r1999 uninstall              # Finder ショートカットのみ削除
./r1999 start                  # PlayCover のゲームを起動
./r1999 verify                 # 構成・動的オフセット・PlayTools・署名を検証
./r1999 controls native        # ネイティブマウス／キーボードモードへ切替（設定自動初期化）
./r1999 controls mapped        # PlayCover キーマッピングモードへ戻す

# SwiftPM CLI / Python 読み取り専用ツール
swift run r1999-cli status
swift run r1999-cli scan /Applications/1999.app
python3 extract.py
python3 locate_offset.py
```

---

## 5. リポジトリ構成

```text
R1999-for-Mac/
├── Package.swift                 # SwiftPM 構成（R1999Core / r1999-cli / R1999App / R1999CoreTests）
├── Sources/
│   ├── R1999Core/                # Swift コアエンジン（Mach-O・動的スキャン・APFS+zip-0・デプロイ・設定・アンインストール）
│   ├── R1999App/                 # ネイティブ macOS SwiftUI アプリ「R1999 Mac 助手」
│   └── r1999-cli/                # Swift CLI
├── Tests/R1999CoreTests/         # ユニットテスト
├── assets/artwork/               # 公式ビジュアル・UI 素材（© Bluepoch、非営利ランチャー表示専用）
├── scripts/package-app.sh        # リリースビルド＆.app パッケージングスクリプト
├── shell/{entry.s,shell.m}       # カスタム macCatalyst 起動シェル
├── r1999 / build.sh / 安装.command
├── locate_offset.py / extract.py / deploy.py / patch_ipa.py / patch_r1999.py
├── guide.html / IPA-SOURCES.md / README*.md
```

---

## 6. クレジットおよび免責事項

- **開発・制作**：本プロジェクト（カスタム macCatalyst 起動シェル、動的適応エンジン、ネイティブ macOS SwiftUI アプリ、および紹介動画）はすべて **Gemini × Antigravity** によって一貫して開発・生成されました。
- macCatalyst 変換および `PlayTools` を提供してくださっている **PlayCover** オープンソースコミュニティに深く感謝いたします。
- ビルドおよび署名はすべて利用者のローカル Mac 上で完結します。改変済み `.ipa` やゲームファイルの再配布は行わないでください。
