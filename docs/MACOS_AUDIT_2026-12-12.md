# Live Enhancement Suite Custom — macOS監査・修正記録

2026-12-12〜13（日本時間）／対象: bassmicrobe/LESforMacOSCustom。**判定: 修正候補のローカル検証は完了。修正版の一般配布は保留。** 配布済みの署名済み v1.0.2 と、今回編集したソースは別物である。検証に失敗・制限のあった箇所は他の項目を止めず、下記 C・E に切り分けた。

> **2026-12-13 追記**：[改善提案 D1〜D5 の実装・検証結果](MACOS_IMPROVEMENTS_2026-12-13.md)を参照。以下は追加実装前の監査記録です。権限、キーの保管、メニュー階層、監視方式、テスト数等は当時の状態で、行番号は変更により前後します。

## A. 対象と確認範囲

- 開始時 `codex/audit-ui-ux-security-performance`、HEAD `0db777f8c3e639afe630b62ab7e3348518b94122`（`v1.0.0-47-g0db777f8`）。その作業ツリーの修正。開始時からあった `.claude/settings.local.json` の削除状態は保持。pull、他ブランチへの反映、公開、認証情報の操作は行っていない。
- [README](../README.md#L17)、[取扱説明](USER_MANUAL.md#L53)、[起動定数](../extensions/les/globals/constants.lua#L13)、[ビルド設定](../Hammerspoon/Build%20Configs/Project-Base.xcconfig#L18) を照合。開始時の README（macOS 12以上、Live 10〜12）、旧マニュアル（macOS 12〜15、Live 9〜12）と内部のチェック（macOS 12〜26、Live 9〜15）に相違あり。[公開 v1.0.2 の変更履歴](https://github.com/bassmicrobe/LESforMacOSCustom/blob/v1.0.2/CHANGELOG.md) に合わせ、起動時の判定・案内は macOS 12〜27、Live 9〜12 に修正。`dill` は内部マーカーで配布版番号ではない。今回の27系はビルドと個別試験のみ。
- 検証機: Mac17,3、Apple M5（10コア、32 GiB）、arm64、macOS 27.2.1（26B131、Darwin 27.2.0）。Xcode 27.2 (27B52)、macOS SDK 27.2、Swift 6.4.2（検証用）、CocoaPods 1.16.2、Node 24.16.0、Docker 29.4.2。Release Universal / Debug arm64、ローカル ad hoc。製品 `org.les.Live-Enhancement-Suite-Custom`、ローカル 1.0.0 (7048)、[公開版 1.0.2 (7055)](https://github.com/bassmicrobe/LESforMacOSCustom/releases/tag/v1.0.2) は `55f937798d5255bea41bad7f9882a98a25fd7bd6`。`git rev-list --left-right --count HEAD...v1.0.2` は 2 / 9。起動時のディレクトリ列挙と互換性に相当する修正は反映したが、リリースブランチ全体を統合してはいない。単純にこのツリーを配布版の上位互換とは扱えない。
- AppKit / Objective-C の Hammerspoon 派生、LuaSkin / Lua 5.4.7、WebKit WKWebView + 埋込 HTML/CSS/JS、Bash。`LSUIElement` のメニューバー常駐型。Live を前面にした利用者のショートカット、右クリック、音源検索、時間、メモ、任意の AI が中心。起動中だけ Dock 表示を切り替え、通常は Dock 非表示。パネル終了は常駐終了ではない。独自会員、サーバー、契約・税額処理、LES 独自の DB 同期、Electron / Tauri / SwiftUI / NSDocument は対象外。汎用拡張の存在と LES が実際に使う機能を区別。
- [Podfile.lock](../Podfile.lock#L1) と Pods/Manifest.lock 一致。ASCIImage 1.0.0、CocoaAsyncSocket 7.6.5、CocoaHTTPServer 2.3（Hammerspoon fork、commit 固定）、CocoaLumberjack 3.8.5、MIKMIDI 1.7.1、ORSSerialPort 2.1、PocketSocket 1.0.1、SocketRocket 0.7.0、Sparkle 2.9.6。ライブラリ更新なし。個々の未使用経路まで全監査済みではない。
- 公開方法は Developer ID 直接配布（DMG / ZIP）。[リリース定義](../.github/workflows/les_release.yml#L16) は macos-14 / Xcode 15.4、タグ起点で署名・公証・添付・検査。今回の手元のツール構成とも公開物の SDK 27.2 とも同一とは限らない。Mac App Store / 社内専用の配布要件は対象外。

### 項目別の判定

「指摘あり」は下記 B の確認済み事象の有無であり、修正後も発生するという意味ではない。各行の未確認部分は判定から除外。

| 項目 | 判定 | 確認したこと／除外・未確認の理由 |
|---|---|---|
| ① 機能 | 指摘あり B01–03, B05–06, B08–09, B12, B16, B17 | メニュー設定、検索語、カテゴリ、スキャン、付属品、メモ追加・削除、時間。金額計算や承認は機能なし。Live 内への実挿入・別名保存は実プロジェクトを守るため未確認。 |
| ② 起動・常駐・復帰 | 指摘あり B04–07, B09, B17 | 初回/再起動相当、修復判断、終了コールバック、PID、停止と復帰、ログイン設定。実ログイン、Finder、多重起動、スリープ、強制終了は分離済み GUI セッションがなく未確認。 |
| ③ UI・日本語 | 指摘あり B01–03, B05–08, B12, B15, B16 | 生成画面、IME 状態の模擬入力、保存結果、キャンセル、狭幅、選択先。実 IME、複数ディスプレイ、全画面、実通知は未確認。 |
| ④ アクセシビリティ | 指摘あり B02 | キー単独操作・フォーカス、名前、状態、ライブ領域を生成画面とテストで確認。VoiceOver・Inspector・システムの表示調整は実際に切り替えず未確認。 |
| ⑤ 権限・プライバシー | 指摘あり B04, B15 | 設定値、署名、拒否分岐を照合。実 TCC の許可/取消/再許可は変更できないため未確認。 |
| ⑥ 防御的レビュー | 指摘あり B03–04, B10–11, B13, B17 | ローカル入力、権限、シェル、ログ、WebView 送信元と通信先。外部サービス側や侵入試験は対象外。 |
| ⑦ 保存・移行 | 指摘あり B01, B03, B05, B07–09, B12, B17 | 旧形式、権限エラー、書込途中、競合、退避。実ディスク枯渇、ネットワークドライブ切断、停電は未確認。 |
| ⑧ 通信・非同期 | 指摘あり B06, B08, B10–11, B16 | HTTP 模擬応答、重複、古い画面、異常終了。実 API 認証、外部障害、課金確定は許可外。 |
| ⑨ 性能・資源 | 指摘あり B03, B06, B08, B13–14, B16 | 同条件で設定と追記を計測。実常駐の長時間メモリ、電力、描画、音声負荷は実セッションがなく未確認。 |
| ⑩ OS・CPU・周辺機器 | 指摘あり B04–05, B12, B14 | 12/13以降の案内、起動時の互換性判定、両スライス、機器監視解除。Intel・Rosetta・他OS・実機器の組合せは未確認。 |
| ⑪ ビルド・配布 | 指摘あり B13, B17 | パッケージングに指摘あり。公開物の整合性・署名・チケット・評価は確認した範囲では指摘なし。修正版の公開署名・公証は未確認。 |
| ⑫ 更新・復旧 | 指摘あり B05, B07, B15, B17 | 実配布物の展開・旧データと新処理の組合せ。自動更新は既定で停止。実 Applications 入替・削除は未確認。 |
| ⑬ ログ・保守 | 指摘あり B03, B11, B13, B15, B17 | デバッグ出力、dSYM、依存固定、ユーザー手順。全ライセンス・契約適合の判定は未確認。 |
| ⑭ AppKit・WebKit・AI | 指摘あり B09–11, B13, B16, B17 | 共有 Lua 状態・メインスレッド、送信元、AI の入出力。レスポンス確定と実際のサービス処理は別。 |

### OS権限と保存・通信の境界

[Info.plist](../Hammerspoon/Hammerspoon-Info.plist#L25)、[Release entitlements](../Hammerspoon/Hammerspoon.entitlements#L5)、[Lua 初期化](../extensions/les/module.lua#L32)、公開 app の実署名を照合。公開 app は runtime 有効、署名権限11個、App Sandbox・get-task-allow なし。OS の個別許可は署名からは判定できない。[Apple: App Sandbox](https://developer.apple.com/documentation/security/app-sandbox) と [Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) を区別し、直接配布で Sandbox 無効のみを欠陥にはしていない。**下表は静的確認と指定した模擬結果。どの権限も実際の初回要求・取消・再許可の一巡は未確認。**

| 項目 | 実装・利用場面／拒否時の扱い |
|---|---|
| アクセシビリティ | Live のウィンドウ・キー操作。起動時に [AX の信頼状態](../Hammerspoon/MJAccessibilityUtils.m#L8) を確認。不可なら OS 別の設定場所を表示し、設定を開いて終了。権限の再設定はせず、許可後の再起動が必要。12/13以降分岐は模擬。 |
| 入力監視 | [eventtap](../extensions/les/shortcuts/rightclick.lua#L49) 等でキー・マウスイベントを扱う。実際に追加の許可が要る経路、拒否・Secure Input 時に操作が届く範囲は要実機確認。メニューバーからも操作可能だが完全な代替ではない。 |
| Automation・Shortcuts・Services | Apple Events 用途文は英語で他アプリ操作と説明、署名にも許可あり。各 AppleScript 実行時の相手先許可は別。AppleScript 受信の既定値はオフ。Shortcuts の Lua 実行は既存の強い機能であり、信頼済み入力のみを想定。 |
| 通知 | 書出し検知・時間・設定保存。`hs.notify`、OS 側の表示設定に依存。設定保存の通知失敗は保存自体と区別。タイトルに制作名を含み得る。ロック中のプレビューは未確認。 |
| ファイル・クリップボード | 自分の設定・音源フォルダ・選んだ InsertWhere 保存先、AI 名称選択時のコピー。読み書き失敗・取消を模擬。LES の通常経路では Sandbox の永続 bookmark、フルディスクアクセス前提を確認せず。 |
| カメラ・マイク・位置情報 | 汎用拡張向けの英語用途文と署名許可（audio-input、camera、location）あり。LES の通常操作での取得経路は確認せず。 |
| 連絡先・カレンダー・写真 | 署名許可あり。対象 plist に対応する個別説明を確認できず。実際の機能利用・対象 OS での発火条件未確認。拡張を使う場合は別途照合。 |
| 画面収録・Bluetooth・ローカルネットワーク | 画面サイズ取得や外向き HTTPS は録画や LAN 検索とは区別。LES 標準フローでの要求を確認せず。汎用拡張の任意実行は別。USB/Razer 等の同梱コードは B14。 |

- 署名にはさらに JIT、未署名実行メモリ、実行ページ保護・ライブラリ検証の例外。互換性を把握せず削除していない。確認した公開物の `PrivacyInfo.xcprivacy` は CocoaLumberjackPrivacy.bundle 内の1件。[Apple の required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) と [マニフェスト](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) の適用条件を参照。App Store Connect 提出時の条件を直接配布に一律適用していない。収集申告や契約の適否は未確認。
- [保存先一覧](USER_MANUAL.md#L494)。既定は `~/.les`。`init.lua` と修復時の `.bak`、`settings.ini`（API キー平文、ディレクトリ700/ファイル600を要求）、`menuconfig.ini`、resources 内の計測値・プロジェクト/トラックメモ・頻度・お気に入り・スキャンキャッシュ・初回/版/Strict マーカー。設定移行と GUI メニューの退避は各5世代、スキャン生成退避は別系統で自動期限未確認。ログはコンソールとデバッグ有効時の `debug.log`、後者の上限・ローテーションなし。NSUserDefaults / hs.settings のリセットは上記ファイルの削除ではない。退避、旧形式、強制終了時の一時ファイルが残り得る。設定バックアップからのキーの個別消去・失効はしない。
- [AI 通信](../extensions/les/ai/openai.lua#L78) は任意のキーとモデルで `https://api.openai.com/v1/chat/completions` に POST。チャットは入力最大8,000文字・直近履歴最大20メッセージ・制作名や時間、提案は使用上位30件の名前/回数/お気に入りと追加条件最大4,000文字、名称案は制作名・メモ最大5件・頻用名最大5件等、要約は対象名と全プロジェクトメモ・日時。[利用者向け説明](USER_MANUAL.md#L611)。AI 結果はテキスト表示・選択後のコピー・ユーザーが求めた要約メモ追加。結果を命令として削除・シェル実行する経路は確認した範囲では指摘なし。履歴・要約を再送する操作はある。HTTP の実行取消、料金の計測/累計上限、相手側保存・削除は保証できない。サービス本体は監査対象外。

## B. 確認できた不具合と修正結果

各 ID は作業ツリーで修正済み。高＝既存データ・秘密・権限または主要操作への影響が大きい、中＝特定の経路で処理や復旧が崩れる、低＝案内・限定的な包装上の問題。悪用実績や CVSS の判定ではない。実機・配布の残件は C・E と併読。

### B01　①③⑦ メニューの項目消失・再保存不能（高）

[メニュー仕様](USER_MANUAL.md#L180) と同梱 INI は表示名と検索行の対。旧 editor は引用符のない対を欠落させ、`"Pitch" midi` 等も変形。通常の再保存で利用者の項目を失い得た。差分スキャンで同名の見出しが追加されると重複扱いで保存できず、実メニュー側では「Readme Synth」も説明コマンドと誤認。[共通パーサー](../extensions/les/util/menuconfigformat.lua#L5) は対・終端・説明・階層・同名カテゴリを解釈し、[実メニュー](../extensions/les/menus/plugin.lua#L50) も独立した Readme のみを処理。不完全な対や読めない内容を空編集にせず停止。[保存・再開の試験](../extensions/les/tests/menuconfiggui_lifecycle_spec.lua#L211)、実 HTML、公開版データ59件で確認。階層・区切りはフラットな GUI で完全再現できないため、警告と退避を維持。原形維持には手編集が必要。

### B02　③④ メニュー編集後の操作位置と検索語（中）

キーで未分類に戻すと再描画でフォーカスが消え、再登録時にカスタム検索語を名前で置換し得た。内部ドラッグなしのドロップでも順序を変え得た。[編集画面](../extensions/les/menus/menuconfiggui.lua#L406) の再描画時に隣接行か代替の操作先に戻し、既存の検索語を保持、無効なドラッグを無視。[Node 試験](../extensions/les/tests/ui_keyboard_spec.mjs#L43) と C の画面①〜⑤で確認。ネイティブの VoiceOver 読み上げ順は未確認。

### B03　⑥⑦⑨ 設定・メニューの安全な保存と負荷（高）

利用者の編集・キーを含む退避が対象。読み途中の例外、権限設定失敗、バックアップ失敗、閉じる際の失敗、外部編集の後に部分値・古い値で更新し得た。同秒保存は前の退避を上書き。設定再読込では既に正しいモードでも毎回 chmod。

[読込](../extensions/les/util/io.lua#L12)、[同一ディレクトリの一時ファイル](../extensions/les/util/atomicfile.lua#L10)、[退避名](../extensions/les/util/backupname.lua#L5)、[コピーとモード](../extensions/les/helpers.lua#L45) を修正。リンク・非通常ファイル等を検査し、秘密を含む書込前にモードを設定。write/flush/close/rename 失敗で置換しない。設定は [独立した候補](../extensions/les/settings.lua#L328) を検証し、[表示時](../extensions/les/menus/settingsgui.lua#L587) の SHA-256 と書込時を比較。メニューは元内容と比較。失敗時は下書きを残す。マクロ欄は正しい設定名から読み、割当不能なトリガーの保存を[入力時に拒否](../extensions/les/menus/settingsgui.lua#L659)。[I/O](../extensions/les/tests/io_atomic_spec.lua#L64)、[移行・競合](../extensions/les/tests/settings_spec.lua#L198)、[画面](../extensions/les/tests/settingsgui_lifecycle_spec.lua#L180)、実 LuaSkin で成功/拒否・保護・再実行を確認。既存権限なら chmod 省略。確認と置換の間の完全なプロセス間排他や電源断耐久性は保証しない。

### B04　②⑤⑥⑩ アクセシビリティ拒否時の設定変更（高）

許可できないときは利用者の判断を残す必要がある。旧 [初期化](../extensions/les/module.lua#L54) に拒否時の TCC リセット呼出しがあり、OS 版の小数扱いは12系案内の判定にも不適切だった。リセットを削除、[hs.host](https://www.hammerspoon.org/docs/hs.host.html#operatingSystemVersion) の major で設定名を選び、開けない時も説明を表示して終了。[拒否模擬](../extensions/les/tests/startup_recovery_spec.lua#L156) で確認。実リセット・実許可の変更なし、過去に実際に取り消されたかは不明。

### B05　①②③⑦⑩⑫ 初回準備・起動修復・再読込（高）

初回マーカーだけがない復元後もユーザーの既存メニューを守り、修復を断った起動スクリプトを保持すべき。従来は既存設定を既定値で置換、存在しない音声 INI の参照、バージョン差による修復意思の上書き、初期化失敗時のメニュー破棄があった。

[マーカー更新](../extensions/les/module.lua#L119) は準備成功後だけ。[メニュー](../extensions/les/menus/plugin.lua#L15) は欠落を確認した場合だけ同梱版を復元し、[init 修復](../extensions/les/LESmain.lua#L44) は確認・退避経路に限定。[再読込](../extensions/les/lifecycle/reload.lua#L178) は既存設定確認後に切替。[起動復旧](../extensions/les/tests/startup_recovery_spec.lua#L109)・[再読込](../extensions/les/tests/settings_runtime_spec.lua#L51) で拒否・欠落・再試行・動作中メニュー保持を確認。全ネイティブ再構築を不可分に戻す仕組みではない。

- 互換性判定では 27 を対象外扱いし、Live 13〜15 を受け入れ、数字のない版文字列で起動処理が例外終了した。旧日本語版では「macOS macOS」「macOS Live」と表示し上流へ誤誘導。[起動判定](../extensions/les/module.lua#L87) を公開基準に合わせ、実行中、登録アプリ、標準配置の順に確認。[plist](../extensions/les/proccom.lua#L48) の型と値を検査し、不明時は警告して続行。[回帰試験](../extensions/les/tests/startup_recovery_spec.lua#L166) は範囲内外、破損値、未起動・非標準配置、日英、確認無効化の保存失敗を含む。登録パスは模擬。
- 保存できてもメニュー反映が失敗した場合に成功のみを表示していた。[編集画面](../extensions/les/menus/menuconfiggui.lua#L645)・[スキャン](../extensions/les/vst/scanner.lua#L549)・再読込が例外と明示的失敗を識別。[右クリック用2項目](../extensions/les/menus/plugin.lua#L251) は非表示で生成し、両方準備できた後に入れ替える。[言語切替](../extensions/les/menus/bar.lua#L184) は未保存なら現状維持。[部分失敗](../extensions/les/tests/menuconfiggui_lifecycle_spec.lua#L481)、[新旧項目の保持と解放](../extensions/les/tests/plugin_menu_spec.lua#L67)、[スキャン後の再試行](../extensions/les/tests/scanner_flow_spec.lua#L121) で確認。

### B06　①②③⑧⑨ 非前面での操作・ショートカットと作業時間（高）

[前面時限定の仕様](USER_MANUAL.md#L91)。一時停止で監視自体が止まり、別アプリで再開できる状態、非アクティブ通知後に遅れた前面判定で再有効化する状態、終了時に取得不能なアプリ情報に依存する状態を再現。[appwatch](../extensions/les/lifecycle/appwatch.lua#L68)、[マクロ](../extensions/les/shortcuts/macros.lua#L443)、[タイマー](../extensions/les/tracking/timer.lua#L156) で PID、遅延通知の世代、前面と一時停止の条件を分離。非アクティブで即時操作停止、終了時に計測を確定。[イベント試験](../extensions/les/tests/appwatch_spec.lua#L151) で他 PID、遅延、停止中の切替、Strict 有無を確認。実際の Live バージョン別イベントは未確認。

- [ピアノロール](../extensions/les/shortcuts/piano.lua#L27) で遅延押下が別アプリへ届き得る状態と、早い解放時の順序逆転を模擬再現。保留動作の取消、前面と PID の再確認、元の Live 宛ての押下・解除に変更。キーを読み直しても無効なキーを再有効化せず、API キーを含み得る設定ファイルを自動で開かない。[クリック順序・再開](../extensions/les/tests/appwatch_spec.lua#L74) と [設定読み直し](../extensions/les/tests/startup_recovery_spec.lua#L87) を試験。
- [ブックマーク復帰](../extensions/les/shortcuts/rightclick.lua#L161) はウィンドウ外の座標、別アプリへの送信、余計なマウス解放を防止。動的ポップアップの遅着も破棄。[対象アプリ指定の実装](../extensions/eventtap/libeventtap_event.m#L652) と[模擬操作](../extensions/les/tests/shortcut_events_spec.lua#L113) を照合。
- [Kick 2 の取り消し・やり直し](../extensions/les/vst/shortcuts.lua#L13) は起動時オフ→オンで未生成オブジェクトを参照し、逆切替やウィンドウ消失時に登録が残り得た。無効状態で作成し、対象が前面の間だけ両方有効化。片方に失敗したら両方解除。[12ms の同期待ち](../extensions/eventtap/eventtap.lua#L210) を遅延解除に変更。専用キーの[失敗・再開と時間記録](../extensions/les/tests/timer_persistence_spec.lua#L87) を確認。ポーリング間隔内の操作、実プラグインの座標・操作感は要確認。

### B07　②③⑫ ログイン起動と Live 連動（中）

[利用者設定](USER_MANUAL.md#L473) を反映すべきところ、監視スクリプト自身を LES 起動済みと認識し得た。旧バンドル用設定の重複、登録失敗でも成功扱いする経路もあった。旧シェル監視では同一 UID・実行パスで判定。その後、[通知監視](../extensions/ipc/cli/LESWatcher.h#L27) に置換。

[登録処理](../extensions/les/lifecycle/reload.lua#L136) は `hs.autoLaunch` の実値、生成 plist の内容、登録結果を確認。無効化で停止後に削除し、失敗は警告扱い。プロセス模擬（現行は[通知模擬](../scripts/test-les-watcher.m#L48)） と登録失敗試験で確認。実ログイン・launchctl への登録/解除や旧環境の残存ジョブは検証・変更せず。 初回に自動起動を断っても書込失敗時に復元元のオン設定で完了する経路もあった。[設定の確定](../extensions/les/settings.lua#L621) に失敗したら完了マーカーを書かず、登録・反映しない。再度選択可能なことを[失敗時の状態](../extensions/les/tests/startup_recovery_spec.lua#L68) で確認。

### B08　①⑦⑧⑨ スキャンで再試行対象が消える（高）

[差分追加と再生成](USER_MANUAL.md#L245) の失敗時にもキャッシュを前進させると、再スキャンが新規プラグインを見落とす。検索語と表示名の取り違え、壊れたキャッシュや形式外の名前も対象。[UI の確定順](../extensions/les/vst/scanner.lua#L721) と [保存](../extensions/les/vst/scannerstorage.lua#L43) を分け、成功または明示的選択に従って更新。読めない既存メニューの上書きを止め、データ形式・退避・書込結果を検査。行の再読込と全 UI 行の生成を省いた。[再実行](../extensions/les/tests/scanner_flow_spec.lua#L93)、[不正なメタデータ・1,000件追加](../extensions/les/tests/scanner_append_spec.lua#L34)、実ファイルで確認。強制フル再スキャンの開始時キャッシュ消去は仕様どおり。実 AU/VST3 全製品との相性は未確認。

### B09　①②⑦⑭ タイマー・メモ・利用統計の保全（高）

読めない時間を0として再保存、Strict やリセット失敗でも表示だけ変更、終了時の最終計測の未保存、ウィンドウを2回取得する間の消失による例外を確認。[計測](../extensions/les/tracking/timer.lua#L41) は欠落時のみ旧ファイルに移り、異常値を上書きしない。保留分の再試行、通常終了時の [shutdownCallback](https://www.hammerspoon.org/docs/hs.html#shutdownCallback) の連鎖、ウィンドウ一度取得、復元後の通知初期化、保存成功後の UI 更新に変更。[専用テスト](../extensions/les/tests/timer_persistence_spec.lua#L54) で確認。OS 強制終了時の最終秒は保証しない。

[プロジェクトメモ](../extensions/les/tracking/projectnotes.lua#L68)・[トラックメモ](../extensions/les/tracking/tracknotes.lua#L57)・[統計](../extensions/les/tracking/pluginstats.lua#L53) では、別の形の JSON を空とみなし保存・旧ファイルを隠す問題、統計のフラッシュ失敗でもキャッシュを進める問題を再現。配列/マップのキー型を検査し共通の原子的置換に変更。保存失敗時のディスクとキャッシュ、編集拒否、既存の部分レコード正規化、絵文字メモの実ファイル往復を確認。空配列/空オブジェクトや同名プロジェクトの完全な識別は別課題。

### B10　⑥⑧⑭ 閉じた画面などからの処理（高）

画面を閉じ再表示すると、古い送信元を拒否せず、別の制作メモへの保存や追加 AI 要求等に進めた。通常の画面操作の範囲で古い通知・フレームの模擬入力を使用。公開サイトからの攻撃成立を示すものではない。

[共通判定](../extensions/les/util/webviewmessage.lua#L4) を設定、メニュー、プロジェクト/トラックメモ、AI チャット/提案の6画面で適用。本文とは別の [ネイティブ情報](../extensions/webview/libwebview_usercontent.m#L206) で現在のウィンドウ・メインフレーム・baseURL なしの文書と一致する送信元を要求。[Apple: frameInfo](https://developer.apple.com/documentation/webkit/wkscriptmessage/frameinfo)・[securityOrigin](https://developer.apple.com/documentation/webkit/wkframeinfo/securityorigin) も参照。旧ウィンドウ・子・外部・情報欠落を拒否、正規入力では保存可。[メモ](../extensions/les/tests/notecontext_spec.lua#L100)、[設定](../extensions/les/tests/settingsgui_lifecycle_spec.lua#L213)、[AI](../extensions/les/tests/ai_async_flows_spec.lua#L172) と C の WebKit 実験。空 origin のみで全ての文書を識別できるという判定ではない。

### B11　⑥⑧⑬⑭ AI 送信とログ（中）

固定 HTTPS 宛ての認証付き送信に既定の転送追従があり、複数の完了通知が処理され得た。設定デバッグ出力やプラグイン検索文字列も必要以上に詳しかった。[AI](../extensions/les/ai/openai.lua#L101) を `doAsyncRequest` の転送無効、完了1回に限定。[同梱 HTTP](../extensions/http/libhttp.m#L180) は60秒指定、[API 仕様](https://www.hammerspoon.org/docs/hs.http.html#doAsyncRequest) も照合。自動再試行なし。上流エラー原文を出さず、[設定](../extensions/les/menus/settingsgui.lua#L640)・[右クリック](../extensions/les/shortcuts/rightclick.lua#L208) の記録を抑制。[HTTP モック](../extensions/les/tests/openai_spec.lua#L50) で 307→遅着200、通信失敗、認証/制限/不正応答、正常応答を分離。実際の漏えい・重複課金は確認されていない。

### B12　①③⑦⑩ 選択先への保存・同梱サンプル（高）

フォルダ選択後にファイル名を付けず、失敗しても成功を表示し得た。[InsertWhere](../extensions/les/lifecycle/reload.lua#L225) は完全なファイルパスに保存、上書き前に確認し、成功時のみ完了表示。[日本語パス・拒否・キャンセル・エラー](../extensions/les/tests/insertwhere_spec.lua#L29) を確認。

隠しサンプル操作では旧確認後に Live の終了とキー送信を行い、教材の大文字小文字と保存先が誤りでも続行した。制作中の Live への影響が大きい。[同梱データ準備](../extensions/les/lifecycle/reload.lua#L15) は確認後に不足するファイルだけを正しい名前で配置し、完了時のみ OS に開くよう依頼。既存編集を保護、Live の判断は Live に委ねる。[3条件の模擬試験](../extensions/les/tests/sample_project_spec.lua#L38) で終了・キー送信なしを確認。実 Live での読込、Max for Live 挿入は未確認。

### B13　⑥⑨⑪⑬⑭ ネイティブ処理・配布内容（中、ビルドログは高）

- [Shortcuts ハンドラ](../Hammerspoon/HSExecuteLuaIntentHandler.m#L12) が共有 Lua の既存値と新しい結果を混同し、複数戻り値が残留し、エラー原文も記録していた。メインスレッドに集約し、テキストの1結果のみ取得してスタック復元、ログは状態番号に限定。[テスト](../scripts/test-les-intent.m#L25) で7条件確認。Siri/Shortcuts 実呼出しは未確認。
- [起動時](../Hammerspoon/MJAppDelegate.m#L203) に Spoons が普通のファイルなら abort する分岐を、競合ファイルを消さず警告して継続する処理へ変更。Foundation の通常・既存・競合3条件で確認。設定リセットの説明も実際のデータ範囲に合わせた。

- [ビルドフェーズ](../Hammerspoon.xcodeproj/project.pbxproj#L7072) は設定読込中のシェルトレースでテスト用の値が出力された。トレースを止め、[同梱処理](../Hammerspoon.xcodeproj/project.pbxproj#L7137) では生成先 LES フォルダに限りテストや前回の残存物を除外。模擬値を用いた前後試験と実ビルドで確認。公開 v1.0.2 にはテスト用ファイル24件。テスト同梱自体は低。実際の秘密の有無は調査・表示せず、漏えいを断定しない。

### B14　⑨⑩⑭ 補助 CLI と Razer 監視（中）

[CLI](../extensions/ipc/cli/hs.m#L681) の先頭行処理は短い／改行なしの入力でも2バイト・次の位置を読み得た。長さ確認と範囲内の走査に修正、補完文字列も複製関数で扱う。[Razer 切断](../extensions/razer/HSRazerManager.m#L193) と [Lua GC](../extensions/razer/librazer.m#L756) は同一監視を解放し得た。[解放](../extensions/razer/HSRazerDevice.m#L210) で先に参照を外して無効化・解放し、二重開始・失敗時も処理。抽出した関数と Foundation 入力7条件の失敗2→0、模擬監視に対する解除2回で解放2→1・無効化1回。実機 disconnect そのものは未確認、解析器の所有権警告は残る。

### B15　③⑤⑫⑬ 復旧・費用・操作案内の不一致（中）

起動修復失敗時に保存先全体の削除を勧め、利用者メモ等の喪失を招き得た。[日英の案内](../extensions/les/util/locale.lua#L758) は退避・権限・空き容量の確認へ変更。

[利用手順](USER_MANUAL.md#L81) と README で配布名・対象・保存ボタン・保存パス・送信情報・更新と復旧を実装と整合。クラッシュ時の最大損失や単価を固定的に保証する表現をやめ、[API の料金条件](https://developers.openai.com/api/docs/pricing/) を案内。日英キーと手順・実装を照合。実 API 請求・全リリースの互換性は対象外。

### B16　①③⑧⑨⑭ プラグイン検索の候補消失、選択・コピーの状態（高／中）

- **高、主要な検索操作の停止**。[検索 UI](USER_MANUAL.md#L262) は通常行・お気に入りから対象を読み込むはずだが、旧実装は行の中に関数を保持。[候補の変換](../extensions/chooser/libchooser.m#L148) と [選択の返却](../extensions/chooser/HSChooser.m#L395) に合わせた [実 LuaSkin 往復](../scripts/test-les-runtime.m#L5) で「unrecognized type function」、候補が不正となった。[検索処理](../extensions/les/menus/chooser.lua#L308) は動作を Lua 内に保持し、各画面専用の行 ID を渡す。修正後は [通常・お気に入り](../scripts/test-les-runtime.lua#L114) の両方が動作。名称が同じ通常行でも対応する検索処理に到達。お気に入り自体は従来どおり名前単位で同名時は先頭。
- **中、別の検索を妨げる**。お気に入りを切り替えた直後に検索を再度開くと、50 ms 後に古い画面が再表示され、旧カテゴリ操作も有効だった。[全ページの参照と世代](../extensions/les/menus/chooser.lua#L185) を共通管理し、前画面を破棄して古い応答を無視。検索や絞り込みの操作名を英日設定に連動。[Lua 回帰試験](../extensions/les/tests/chooser_spec.lua#L44) で確認。編集画面側でも `constructor`、`toString` 等が登録済み扱いで消えたため、登録名を Set で照合。[Node 試験](../extensions/les/tests/ui_keyboard_spec.mjs#L29) で確認。
- **中、操作不能・誤表示**。[AI 名称候補](../extensions/les/ai/namegen.lua#L86) の待機行を選ぶと画面が閉じ、成功行でも [コピーの戻り値](../extensions/pasteboard/libpasteboard.m#L91) が偽のまま成功表示していた。待機行は開いたままにし、閉じた画面を解放、失敗時は再試行を案内。[ネイティブ処理](../extensions/chooser/HSChooser.m#L380) も無効行で選択確定とせず、フォーカス喪失時の取消を維持。[模擬応答](../extensions/les/tests/ai_async_flows_spec.lua#L324) でコピー拒否、再試行、古い応答と状態行を確認。[ウィンドウなしの AppKit 試験](../scripts/test-les-chooser.m#L23) で待機行の選択→フォーカス喪失後、取消の欠落を再現・修正し、通常選択とともに各1回の終了を確認。実クリック・実クリップボード保持・外部サービスは未確認。元のクリップボードは OS 書込成功前に消去され得る。

### B17　①②⑥⑦⑪⑫⑬⑭ 同梱 CLI の削除対象と起動先・履歴（高／中）

- **高、別ファイルの消失**。通常の `hs.ipc.cliUninstall` で、指定先に既にある他のツールとリンクまで無条件で消えた。これは [上流の明示された挙動](https://www.hammerspoon.org/docs/hs.ipc.html#cliUninstall) だが、今回の⑫「他アプリと共有するデータを根拠なく削除しない」に従い、Custom 版の契約を変更。導入時も衝突や途中失敗で文字列 `"broken"` を真として扱えた。[導入・削除](../extensions/ipc/ipc.lua#L196) をシェルから [hs.fs](https://www.hammerspoon.org/docs/hs.fs.html#link) に切替。両方のリンク先を device/inode で照合。異物があれば操作前に止める。2個目の作成失敗時は1個目を再確認し取り消す。状態照会の `"broken"` は維持し、導入/削除は成否を boolean で返す。[分離試験](../scripts/test-les-runtime.lua#L134) で再現・修正確認。同時に第三者が差し替える競合や OS による検査拒否の全ケースは保証しない。
- **中、起動先・通信名の不一致**。本体 Info.plist と異なる旧 ID を [CLI](../extensions/ipc/cli/hs.m#L33) の両 CPU で確認。起動判定、起動要求、設定参照が別アプリ向けで、既定の通信名は上流と競合。実アプリを起動せず、同名登録済みの模擬状態で失敗を確認。[ビルド設定](../Hammerspoon/Build%20Configs/hs.xcconfig#L14) と [本体側](../extensions/ipc/ipc.lua#L469) を製品 ID に統一。上流名を指定する既存連携は [移行が必要](USER_MANUAL.md#L446)。`-m` は維持。通信名は識別用で認証ではない。実送受信や起動確認は未実施。
- **中、履歴の誤保存・例外**。設定名を一律8文字削っていたため、短いファイル名で例外、長い名前で別の場所となった。[履歴処理](../extensions/ipc/cli/hs.m#L421) は明示的な保存設定と有効な設定先がある場合のみ親ディレクトリを用い、リンク、所有者不一致、読込失敗時は保存しない。設定なしの既定先は `~/.les/.cli.history`、既定で保存なし。[実 libedit 試験](../scripts/test-les-cli.m#L6) で正常／拒否条件を確認。実ユーザーの設定・履歴は読み書きせず。

## C. 検証結果

### C1. 実施環境・コード・テスト

- `git status --short --branch`、`git rev-parse HEAD`、`git describe --tags --always`、`git diff --check`。手元の変更とベースを分離。`cmp Podfile.lock Pods/Manifest.lock`、`plutil -lint` で本体 Info・署名権限・LaunchAgent を確認。運用データを参照せず、ダミーのビルド設定とコピー先で Xcode 内の実際の2フェーズを実行。修正前はダミー値出力あり・旧テスト残留あり、修正後は両方なし、必須資材あり。
- Docker の読み取り専用マウント、通信なし。Debian arm64 / Lua 5.4.4、Busted 2.3.0、Luacheck 1.2.0。既存キャッシュにテストイメージがなかったため、リポジトリの Dockerfile.test を使用。

```sh
docker build -f Dockerfile.test -t les-audit:local-20261212 .
docker run --rm --network none -v "$PWD:/app:ro" -w /app les-audit:local-20261212 sh scripts/run-lua-tests.sh
node --test extensions/les/tests/ui_keyboard_spec.mjs
# 当時の test-les-watcher.sh は廃止。現行は bash scripts/test-les-macos.sh --standalone
git diff --check
```

| 検証 | 修正前 | 修正後 |
|---|---:|---:|
| Busted（全 LES 仕様） | 249成功、失敗/エラー0 | 353成功、失敗/エラー/保留0 |
| Luacheck | 警告56、エラー0 | 94ファイル、警告52、エラー0（既存許容62以内） |
| Node WebView | 21成功 | 25成功、失敗0 |
| Live 監視 Bash | 追加試験 | 自己パスのみ/起動済み/Live 不在の3条件成功 |

- **修正前からの失敗**: 上記既存の Lua/Node と基準 Release は成功。警告はあった。**修正の途中**: 追加テストでは先に対象の失敗を確認（例: stale 保存・メモリ混在、JSON 別形式、同秒の退避消失、古い前面情報）。作業中のロケール行の構文、テスト用メタデータ、補助ハーネスのコンパイルや古い関数の戻り値前提は修正。従来のテストが期待していた再構築前のポップアップ削除は、失敗時に元のメニューを失うため、準備成功後の解放と失敗時の維持の両方を実メニュー関数で検証する形に更新。標準の全件実行・最終ビルドで失敗なし。個別 spec を順番指定すると helpers モックのロード順で干渉した組合せがあり、ファイル単位および標準順で確認。順序独立性は保証しない。
- **見送り**: 一時コピーでの Lua 単体の make はリンクエラー。同梱 LuaSkin と Docker で独立確認。Swift 補助コードは既定モードの MainActor 診断後に Swift 6 で実行。実ユーザーと同じバンドルID・権限や起動項目へ作用するホストアプリ付き XCTest / UI Test、実配布版の起動は実行していない。CI の YAML 構文と追加 Bash はローカル確認、外部 CI は起動していない。プロジェクト全体のカバレッジ計測・80% 達成は未確認。

### C2. ビルド・静的解析・ネイティブ検証

専用一時ディレクトリで `git archive HEAD` から必要なソース・固定 Pods を展開、バージョン処理用にローカル bare コピーを指定し、修正対象だけ同期した。既存の HTTP サーバー証明書テンプレートのヘッダを使い、自動生成を避けた。トークン探索先は空の専用フォルダ。以下はそのコピーからの再現用要点（`T` はその一時ルート、`GIT_DIR` / `GIT_WORK_TREE` はコピー用）。

```sh
export GIT_DIR="$T/gitsource" GIT_WORK_TREE="$T/src" HAMMERSPOON_TOKEN_PATH="$T/empty"
common=(-workspace Hammerspoon.xcworkspace -derivedDataPath "$T/DerivedData"
  GCC_INSTRUMENT_PROGRAM_FLOW_ARCS=NO GCC_TREAT_WARNINGS_AS_ERRORS=NO
  CLANG_ENABLE_CODE_COVERAGE=NO MACOSX_DEPLOYMENT_TARGET=12.0
  CODE_SIGN_IDENTITY=- HAMMERSPOON_TOKEN_PATH="$T/empty")
xcodebuild "${common[@]}" -scheme Hammerspoon -configuration Debug \
  -destination 'platform=macOS,arch=arm64' ONLY_ACTIVE_ARCH=YES build
xcodebuild "${common[@]}" -scheme Release -configuration Release \
  -destination 'generic/platform=macOS' build
xcodebuild "${common[@]}" -scheme Release -configuration Release \
  -destination 'generic/platform=macOS' analyze
```

両方 BUILD SUCCEEDED、Release ANALYZE SUCCEEDED。ビルド成功は警告ゼロを意味しない。最初の解析記録676ファイル・両 CPU 合算144件（ローカライズ108、参照12、null 6、C文字列6、ストリーム8、未使用2、assert 2）。B14・B16・B17 の修正後に再解析し、Razer の所有権、CLI のストリーム・CFData 所有権などは引き続き警告。意図的クラッシュ試験コード、エラー関数経由、CF の所有権受渡し等を含み、件数を欠陥数とはしていない。旧通知、ファイル種別、NSWorkspace など非推奨 API あり。最終解析結果は676ファイルで合計142件。C文字列は6→4件、他の分類の合計は同じ。新しい解析結果を集計した後に Release を再ビルドして以下を検証した。

- Release `codesign --verify --deep --strict` 成功、`codesign -dvvv` は adhoc,runtime。`file` と `lipo -archs` で Mach-O 100個が両 CPU、単一のみ0。`dwarfdump --uuid` の本体と dSYM は x86_64 `10057E31-AB06-34CE-8D45-BA85DF305048`、arm64 `375C80D3-D800-3D0F-A3FA-0A6D66193E6C` で一致。LES 必要73ファイルの相対名・内容一致、余分0、tests なし。公開版の dSYM ではない。

- 同梱 LuaSkin と Xcode 生成型を使った [コマンドライン試験](../scripts/test-les-intent.m#L1)。入力と応答生成を試験用に置換。旧版で2値のうち1値残存、既存フレームがある際の結果不一致。修正後は複数/数値/戻り値なし/実行エラー/構文エラー/空入力/別スレッドからの日本語入力で各1回の正しい完了・スタック保持。模擬エラー内容のログ出力なし。コンパイルは作業ツリーから次の形。

```sh
P="$T/DerivedData/Build/Products/Release"
I="$T/DerivedData/Build/Intermediates.noindex/Hammerspoon.build/Release/Hammerspoon.build/DerivedSources/IntentDefinitionGenerated/Intents"
xcrun clang -fobjc-arc -fmodules -F "$P" -framework Foundation -framework Intents \
  -framework LuaSkin -Wl,-rpath,"$P" -I Hammerspoon -I "$I" \
  Hammerspoon/HSExecuteLuaIntentHandler.m "$I/HSExecuteLuaIntent.m" \
  scripts/test-les-intent.m -o "$T/intent-test"
"$T/intent-test"
```

- B16 では実 HSChooser の行選択・フォーカス喪失を直接呼び出し、ウィンドウの非表示だけをカウントに置換。待機行は `result=nil` → `cancel`、通常行は前後とも `choice`。いずれも修正後は非表示1回。実キーイベントは送信していない。 [選択行の仕様](https://www.hammerspoon.org/docs/hs.chooser.html#choices) と [コピー結果の仕様](https://www.hammerspoon.org/docs/hs.pasteboard.html#setContents) を同梱実装と照合した。

```sh
xcrun clang -fobjc-arc -fmodules -F "$P" -framework Cocoa -framework LuaSkin \
  -Wl,-rpath,"$P" -I extensions/chooser extensions/chooser/HSChooser.m \
  scripts/test-les-chooser.m -o "$T/test-chooser"
"$T/test-chooser"
```

- B17: 製品名に空白を含むためビルド中に CLI の定義が分割されて一度の設定変更ではビルドできず、定義全体を引用して修正。両アーキテクチャの `strings -arch` で本体の CFBundleIdentifier と一致、ヘルプで既定通信名も一致。履歴パスは旧処理の抽出試験で9条件中6失敗→0、[直接の回帰試験](../scripts/test-les-cli.m#L6) では無効値・短い設定名・日本語・保存無効と通常パス、実 libedit での新規書込・制限・読込（全て戻り値0、モード600）、ハードリンク・シンボリックリンクの拒否を確認。CLI の main はこの試験では実行せず、製品 CLI は `-h` のみ。man は改行を LF に統一し `mandoc -Tlint` のエラー0、既存の文単位の警告24→21、書式21→19。旧 NSWorkspace API の非推奨警告は継続。

```sh
APP="$P/Live Enhancement Suite Custom.app"
ID=$(plutil -extract CFBundleIdentifier raw -o - "$APP/Contents/Info.plist")
xcrun clang -fobjc-arc -fmodules -framework AppKit -ledit \
  "-DLES_HOST_BUNDLE_ID=\"$ID\"" scripts/test-les-cli.m -o "$T/test-cli"
"$T/test-cli"
"$APP/Contents/Frameworks/hs/hs" -h
```

### C3. macOS上の画面・キーボード操作

Product Design 監査では「プラグインメニューを開く→未分類に移動→競合時に下書きを保つ」を比較。実 Lua 生成 HTML をローカルプレビューで表示し、hs と保存応答は模擬。DOM と macOS のアクセシビリティ情報を参照し Enter で操作した。検証データは「制作 🎧」3件と未分類1件。通常860×640、狭幅440×390。**ネイティブ LES ウィンドウのスクリーンショットではない。**

1. **修正前、開く** — 3件のはずが引用符付きのリバーブ1件だけ。保存すれば見えていない2件を失う。

![01 修正前1件](audit/2026-12-12/01-before.jpg)

2. **修正前、未分類へ移動** — リバーブで Enter。カテゴリが0件、操作位置は Web 領域本体に戻った。

![02 修正前の移動直後](audit/2026-12-12/02-before-move.jpg)

3. **修正後、同じ入力** — テスト音源、リバーブ、お気に入りの3件を確認。

![03 修正後3件](audit/2026-12-12/03-after.jpg)

4. **修正後、同じ Enter** — カテゴリ2・未分類2。次行「お気に入りを上へ」にフォーカス枠。

![04 修正後の移動とフォーカス](audit/2026-12-12/04-after-move.jpg)

5. **狭幅で競合応答** — 日本語のエラー、編集保持、保存ボタンが再有効。左列のカテゴリ名の省略量は改善候補。ファイルの競合防止自体は別途 Lua で試験。

![05 保存競合時の案内](audit/2026-12-12/05-conflict.jpg)

Node では実装内 JS の IME 変換中・通常 Enter・改行・未保存・再試行・二重操作を模擬。[WCAG 2.2](https://www.w3.org/TR/WCAG22/) のキーボード操作、フォーカス順/可視性、名前・状態、ステータス通知を参照。全適合、明暗・コントラスト・透明度・動きの全設定、実日本語 IME、VoiceOver 読み上げ、Accessibility Inspector の合格ではない。

別途 `swift -swift-version 6` で画面を表示しない永続化なしの WKWebView を作成し、`loadHTMLString(..., baseURL:nil)` の実メッセージで対象 view 一致・main=true・host と protocol が空を確認。Hammerspoon 全体を起動した疎通ではない。

### C4. パフォーマンス（目標値の指定なし）

上記 Mac の arm64 ネイティブ CLI（Foundation + 同じ Release LuaSkin、同梱 hs.fs / host / timer / json / hash）。HEAD の LES と修正済みバンドルの LES だけを切替え、それぞれ新規一時保存先、標準出力を抑制。3組（前後、後前、前後）の中央値、単位 ms、各段は指定回数の**合計**。hs.timer.absoluteTime の経過、os.clock の当該プロセス CPU、os.execute 呼出しと fileToTable 回数を記録。

| 条件 | 経過 前→後 | CPU 前→後 | 操作の差 |
|---|---:|---:|---|
| 初回設定生成 1回 | 32.04 → 11.00 | 2.57 → 1.84 | シェル10→3 |
| 妥当な設定と保護済み退避5個、再読込30回 | 585.37 → 5.60 | 28.52 → 5.60 | シェル210→0。経過の範囲577.43〜585.53、5.45〜5.89 |
| 1,200件から別の1件ずつ20回追記 | 109.29 → 100.68 | 51.57 → 42.31 | 設定ファイル読込40→20、シェル20→20 |
| 設定ファイル単純読込100回 | 2.33 → 2.38 | 2.33 → 2.38 | 改善とは判断しない |

GC 後 Lua 使用量の例: 再読込30回 前139→139 KiB、後146→146 KiB、追記20回 前461→493、後478→510。別途 Docker 内の同条件設定再読込30回、FD は前後とも4→4、プロセス RSS は旧2,380→2,456 KiB、新2,396→2,448 KiB（単回）。別プロセスの値で、実常駐メモリ・リークの有無・GUI 初回起動・電力に換算しない。

別に Node 24.16.0 `vm` と `performance.now()` で [編集画面の候補絞り込み](../extensions/les/menus/menuconfiggui.lua#L496) のみを比較。`Test 0`〜`Test 1199` の疑似音源（偶数 Reverb / 奇数 Delay）、先頭100件登録済み。`TEST 11`、`Reverb`、`missing`、空文字で各25回、12回の予熱後に前後順を交替して5組。100回分の中央値31.91→31.72 ms、出力長は各17,077,675文字。改善と判定せず。DOM は代替で、実描画、ネイティブ検索の速度とは別。

### C5. 入手済みの公開物 — 修正ビルドとは別

`gh release view`・`gh release download v1.0.2 --repo bassmicrobe/LESforMacOSCustom` で [2026-11-06 の公開物](https://github.com/bassmicrobe/LESforMacOSCustom/releases/tag/v1.0.2) を検証専用先に取得。以下は検証の要点。`DMG`・`ZIP` は対象ファイル、`APP` は各形式内の同名アプリ、`MNT` は空の一時マウント先。

```sh
shasum -a 256 -c SHA256SUMS
hdiutil verify "$DMG"
codesign --verify --strict --verbose=2 "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature -vvvv "$DMG"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$MNT" "$DMG"
ditto -x -k "$ZIP" "$T/extracted"
# DMG内とZIP展開先のそれぞれについて実施
codesign --verify --deep --strict "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute -vv "$APP"
syspolicy_check distribution "$APP"
hdiutil detach "$MNT"
```

| 項目 | 結果 |
|---|---|
| SHA-256 | SHA256SUMS、GitHub 提示値に一致。DMG `88c03ad90151d4377df2ddc693c1de8e7e0e5dc56e4da454e789cbced5ed45e0`、ZIP `c958b7c05972cc0f4e26978ab4c5bdd0f05998af3d416916bd27fb7de36c69bb`。 |
| 内容 | DMG 構造検証成功。アプリと Applications 導線を確認、読み取り専用マウント解除済み。ZIP 展開版と DMG 内 app で、相対パス/ファイル SHA-256/リンク先491件（リンク11含む）差分0。署名と拡張属性はこの一致とは別。 |
| 署名 | DMG と両 app で strict 検証成功。app は入れ子も確認、Developer ID Application、runtime あり。ZIP は外箱でなく展開した app を評価。 |
| 公証 | DMG と両 app の添付チケット検証成功。notarytool 1.1.4 (43) の確認のみ、提出アカウントの履歴・ログ照会/再提出なし。 |
| Gatekeeper | DMG の open、両 app の execute は accepted / Notarized Developer ID。両 app の syspolicy_check distribution も通過。現環境での評価。 |
| 起動 | 入手時の DMG にブラウザのダウンロード隔離属性は確認されず、削除や付け直しはしていない。隔離付きの初回・オフライン起動と Live 操作は未確認。 |

[Apple 公証](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)、[配布形式](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)、[署名評価](https://developer.apple.com/library/archive/technotes/tn2206/)、[syspolicy_check 導入時の説明](https://developer.apple.com/documentation/macos-release-notes/macos-14-release-notes?changes=_2) を照合。`file`、`lipo`、`otool -arch all -l` で公開版・修正版それぞれリンク重複を除く100個200スライスの最低 OS 指定は10.13/11.0/12.0、12超なし。最低指定は旧 OS 実行証明ではない。[Apple の Rosetta 対応範囲](https://support.apple.com/en-us/102527) は27までと28以降で異なる。本検証の実行は arm64 のみ。

### C6. 更新・削除・復旧（検証用コピーのみ）

- 専用の空の Applications・Backup・Held ディレクトリを作り、`ditto` で公開版を新規コピー→退避→ローカル候補をコピー→候補を退避し旧コピーを戻す→検証フォルダから移動して不在を確認。各段の `codesign --verify --deep --strict` 成功、コピー元とのファイル/リンク差分は0（491→410→491件）。版表示 1.0.2→1.0.0→1.0.2。**バージョン番号が逆転する差し替え試験**であり、自動更新の成功ではない。
- 一時 CLI に同梱 LuaSkin・実 dylib を読み込み、テスト用 HOME、日本語・空白・絵文字のパスを使用。公開版の `assets/menuconfig.ini` を**データとしてのみ**読み込み、パース→正規化→再出力で59件を保持。新規1件→同一再実行0件→全生成→退避からバイト一致で復元。スキャンキャッシュ往復、両メモ保存・再読込・プロジェクトメモ削除、お気に入り反映を確認。 [検証用ホスト](../scripts/test-les-runtime.m#L1) と [回帰シナリオ](../scripts/test-les-runtime.lua#L1) に実行手順を残した。実 hs.libmenubar で2種類の非表示ポップアップを10回生成・解放（ルート12項目、非表示確認）。メニューバー表示や項目選択は行っていない。
- 同じ試験でバンドル内の実 `ipc.lua` を分離環境に読み込んだ。通信先・設定・タイマーは代替して受信口を開かない。通常の専用プレフィックスと空白・日本語・ドル記号・引用符・絵文字を含むパスで、実 `hs.fs` による導入・確認・削除、通常ファイルと別リンクの保護、リンク切れ、2個目の作成失敗と巻き戻し、1個だけ残った自アプリのリンク削除、片方が他アプリの場合は両方を残すことを確認。実 `/usr/local` は使用せず。
- 一部旧キーだけの合成 INI から既定値補完、退避内容一致と mode 600/700、現行版の保存・古い版の拒否・再読込、元の設定退避の復元→再移行を確認。旧プロジェクト名形式のメモ・時間、init.lua 修復時の元本保護は個別テスト。ユーザーの現用コピー、鍵、実データ、バックグラウンドジョブは対象に使っていない。

以下の `P` は C2 の Release 製品ディレクトリ。信頼済みの自前のビルドだけを実行対象とし、サンプル設定は C5 の展開先から読み取る。CLI はユーザー設定を読み込まず、毎回一時 HOME を作成して終了時に削除する。

```sh
P="$T/DerivedData/Build/Products/Release"
NAME="Live Enhancement Suite Custom.app"
xcrun clang -fobjc-arc -fmodules -F "$P" -framework Foundation -framework LuaSkin \
  -Wl,-rpath,"$P" scripts/test-les-runtime.m -o "$T/test-les-runtime"
"$T/test-les-runtime" "$P/$NAME" \
  "$T/extracted/$NAME/Contents/Resources/extensions/hs/les/assets/menuconfig.ini"
```

## D. 改善提案（初回監査時点）

5項目とも追加実装済み。[実装範囲・残る実機検証と配布判定](MACOS_IMPROVEMENTS_2026-12-13.md)を参照。

1. **秘密と送信の選択**。キーを [Keychain](https://developer.apple.com/documentation/security/keychain-services) へ移行する場合は、保存・再取得確認後にだけ旧値を消し、権限拒否や旧版への戻し、退避内の平文の扱いを決める。制作名/メモ送信を実行直前に確認できる選択肢、費用と取り消し限界の表示を検討。外部 API と料金に影響するため無断で仕様を追加していない。
2. **権限と通信**。ATS の全般例外や署名例外は汎用 Lua 拡張の利用範囲・実ユーザーのスクリプト次第。使用する拡張を決め、段階的に制限した署名候補を実機で比較する。`hs.ipc`、Shortcuts、Services、ファイル起動の利用方針、旧登録の移行、Spoon の更新中断時の原本保護も要確認。LES の plist に Spoon の関連付けは確認できず、実利用ルートは未確定。
3. **復旧と保守**。同名プロジェクトの区別は名前だけでは不十分な場合がある。Live から安定した識別子が取れるか確認し、同時編集の協調・ロック、旧ファイルのマッピング、壊れたレコードの隔離、フル生成退避と debug.log の保持期限を決める。自動削除は利用者の復旧可能性とトレードオフ。
4. **画面と常駐負荷**。小幅時のカテゴリ列を伸縮可能にし、階層/区切りの保存方針を選択可能にする。監視は opt-in 時に10秒ごとの確認。イベント通知への置換はログイン直後の取りこぼしや移設時の挙動、Instruments でのCPU・Wakeups の実測を伴わせる。改善率は未測定。

5. **同梱物・診断**。[Lua 既知不具合](https://www.lua.org/bugs.html)、[Sparkle 変更履歴](https://sparkle-project.org/documentation/security-and-reliability/)、[SocketRocket](https://github.com/facebookincubator/SocketRocket/releases) と固定バージョンを継続照合。上流の不具合一覧だけで当該アプリの実害を判定しない。全 SDK のサポート期限・パッチ適用範囲、再配布表示、[ルートの MIT 本文](../LICENSE#L1) と同梱コピーの対応、サンプル音源・デバイスの権利を配布前に点検。LES の COPYING/AUTHORS は確認したが、全ライセンスの同梱・法的適合は未確定。旧 API・英語固定ダイアログは別の互換性変更として整理する。

## E. 未確認・未解決事項と判断

| 現時点ではわかりません | 理由と次に必要な確認 |
|---|---|
| 公開版との差分をどう取り込むべきか、修正版を配布してよいか | 1.0.2 と本作業の基点が異なる。責任者がリリース基点と番号を確定し、差分を統合、対応する Xcode/CI と署名環境でビルド。許可を得た Developer ID 署名・公証・添付後に同じ検査を再実行。署名環境の変更・新規提出・公開は今回なし。 |
| 実際の初回/更新/削除時の挙動 | 専用 Mac またはテストアカウントで隔離属性を維持した配布物をダウンロードし、Finder からオンライン/オフライン起動。既存設定あり/なし、更新の途中取消、復元、旧版互換性、ログイン/解除、OS 設定表示、残存ジョブを検証。Sparkle は自動確認オフ・フィード空。LES の自動配信サーバー実運用は確認せず。 |
| macOS 12・他の対象 OS、Intel・Rosetta・実 Live の受入 | Apple silicon と対応 Intel Mac、Live 9〜12 のライセンス済み検証環境、専用プロジェクトが必要。右クリック→挿入、保存/別名、ピアノロール、モニター切断、スリープ/ロック復帰、機器再接続、ネットワーク切替、長時間の CPU/RSS/電力と UI 停止を確認。 |
| OS許可・IME・支援技術、実外部連携 | 専用環境で権限ごとの許可/拒否/取消/再許可、通知、入力監視、IME、VoiceOver/Inspector、配色と表示倍率を検証。実 API は専用キー・送信データ・課金枠と許可、診断データやプライバシー説明は運用方針・契約が必要。 |
| 残る解析警告・契約適合・網羅率 | 所有権・ストリーム等の再現、依存 SDK のサポートと権利の確認、CI と実アプリのカバレッジ測定が必要。既存の判定条件を緩めていない。 |

**判断できること**: 修正箇所のローカル検証、限定したネイティブ実行とテストデータ往復、公開版配布物の署名・公証チケット・当該環境での Gatekeeper 評価。専用環境での次の受入試験に進める。

**判断できないこと**: 本修正が公開版に反映済みであること、実制作データを使った継続利用の安全性、全環境での動作、修正版の一般配布可否。配布版の受入を上記の確認で代替しない。
