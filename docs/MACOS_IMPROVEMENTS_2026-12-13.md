# LES Custom — 改善提案 D1〜D5 の対応記録

2026-12-13 JST / [監査記録](MACOS_AUDIT_2026-12-12.md#L327)の追加対応。対象は `codex/audit-ui-ux-security-performance` の `0db777f8` に対する変更。**5分野とも実装済み。一般配布は保留**。公開済み v1.0.2 の更新・署名・公証ではない。利用者の設定、鍵、退避、OS の許可、ログイン項目は操作していない。

## D1　キーとAI送信

- [Keychain Services](https://developer.apple.com/documentation/security/keychain-services) を用い、[ネイティブ側](../extensions/host/LESOpenAIKey.h#L38)で新規項目を追加し、読み戻したバイト列と比較。[設定](../extensions/les/ai/credentials.lua#L47)の保存は同じ編集版であることを条件にし、失敗時は作業用の項目だけを取り消す。成功後に古い参照先を削除し、削除失敗は警告する。保存処理をメインスレッド外で行う。起動直後に勝手に移行しない。
- [設定画面](../extensions/les/menus/settingsgui.lua#L375)で旧キーの移行を明示的に選択。現行 INI のキーは参照 ID に置き換える。移行しない場合の平文利用は互換目的で継続。旧バックアップの中身は書き換えない。旧版では再入力。キーの削除と発行元での失効は別。手順は[利用ガイド](USER_MANUAL.md#ai-機能)。
- チャット、提案2種類、要約の[送信直前](../extensions/les/ai/openai.lua#L101)に項目の種類・接続先・費用の可能性・送信後の取消限界を確認する。既定はキャンセル。許可待ちの間に画面やキー、モデルが変われば送信しない。試験は模擬ストアと模擬通信で追加、再取得不一致、保存競合、取消、再試行、画面破棄を確認。実鍵と課金APIは未使用。

## D2　権限と外部連携

- Release の利用目的を LES 本体の Live 操作に限定。[署名設定](../Hammerspoon/Hammerspoon.entitlements#L5)から JIT・未署名コード・ライブラリ検証の除外などを取り除き、Apple Events のみを残した。ローカル生成物にデバッグ用の権限が加わることを検知し Release で自動追加を無効化。Debug は別管理。[ATS 全般例外](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowsarbitraryloads)も削除。App Sandbox の導入や OS のユーザー同意の代替ではない。
- [既定 IPC](../extensions/ipc/ipc.lua#L318)、[Shortcuts](../Hammerspoon/HSExecuteLuaIntentHandler.m#L12)、[Services・ファイル・Spoon](../Hammerspoon/MJAppDelegate.m#L56)は個別に明示有効化。クラッシュ送信は既定無効。ポート名では送信元を認証できない。独自 Lua の任意ポート、独自プラグイン、非 HTTPS 通信やデバイス系拡張の互換性は保証しない。
- Spoon は確認後、リンク等を拒否し `init.lua` を検査、[同一ボリュームで交換](../Hammerspoon/MJFileUtils.m#L37)して更新前のフォルダを退避。模擬試験で拒否時の原本保持、更新、IPC無効・許可・撤回、Shortcuts の拒否と許可時の完了回数・スタックを確認。Finder からの関連付け、OS の実サービス起動、Developer ID での機能別許可や旧拡張との共存は未確認。

## D3　プロジェクトと保存の復旧

- Live が有効なローカルの `.als` を AXDocument として返す場合は[パスから SHA-256 で ID を生成](../extensions/les/tracking/projectidentity.lua#L8)。表示名と分離し、旧記録の引き継ぎを選択可能にした。同名別ファイル、引継ぎ拒否、対応表が壊れたときの書込み停止、フォーカス変更を試験。パスは保存・送信しない。移動や改名は別セットになり得る。AXDocument 非提供・未保存なら従来のタイトル単位。どの Live 版が提供するかは実機確認が必要。
- 設定、メニュー、作業時間、統計、メモの更新は[固定の .lock](../extensions/les/util/fileguard.lua#L17)を用いて協調し、部分的な破損は[原本の隔離](../extensions/les/util/recovery.lua#L8)に成功してから修復する。読めない全体は上書きしない。別プロセスによる同じロックの取得は書込み中に拒否し、解放後に許可された。外部エディタに同じロックの使用を強制するものではない。
- [保持方針](../extensions/les/util/retention.lua#L31)：debug.log と .1、.2 は各 1 MiB を目安に満杯で停止。フル生成退避は最新10件と過去30日を除くものを整理候補として通知。いずれも自動削除しない。

## D4　操作性と常駐処理

- [編集画面](../extensions/les/menus/menuconfiggui.lua)で列幅をドラッグ・左右キー・Home/End で変更、Enter で初期幅に戻す。[階層・区切りを維持](../extensions/les/util/menuconfiglayout.lua)するのが既定。明示的なフラット化は確認と退避付き。同名の別親カテゴリは[実メニュー](../extensions/les/menus/plugin.lua#L50)でも区別。
- 実 Lua が生成した HTML を非永続 WKWebView に入れ、合成入力で日本語 幅320/440/860、英語 320/440/672/860、高さ390の初期・End・Home・Enter 計28状態を測定。広幅で見つかったはみ出しを修正後、対象列・操作行の横あふれなし。幅440で167→208→120→167 px。実マウス、VoiceOver は未確認。
- Live 連動は任意。10秒間隔のシェル監視を廃止し、[同梱 CLI の通知監視](../extensions/ipc/cli/LESWatcher.h#L27)で起動・終了・復帰を観察。登録後に初期状態を取得。同じセッション中の手動終了を尊重。[旧登録](../extensions/les/lifecycle/reload.lua#L136)の移行・移設・停止失敗は模擬試験。停止に失敗しても旧ファイルを変更していた失敗例を追加し修正。失敗後は再読込で再試行。実ログイン項目は変更していない。
- 分離した[監視試験](../scripts/test-les-watcher.m#L20)を最適化ビルドし、実通知の代わりに専用通知センター、空の起動アプリ一覧、同じ RunLoop 待機を使用。無通知31秒、単体／Instruments Time Profiler 起動の順で CPU 合計（getrusage）182 / 184 µs、割込み wakeups 1 / 1、platform idle wakeups 0 / 0（TASK_POWER_INFO）、初回照会1回ずつ。特定プロセスの短時間測定。旧版との改善率、Live 稼働時や長時間の電力は未測定。

## D5　同梱物・診断・継続検査

- [Podfile.lock](../Podfile.lock#L1) と Pods/Manifest.lock を照合。ASCIImage 1.0.0、CocoaAsyncSocket 7.6.5、CocoaHTTPServer 2.3（fork）、CocoaLumberjack 3.8.5、MIKMIDI 1.7.1、ORSSerialPort 2.1、PocketSocket 1.0.1、SocketRocket 0.7.0、Sparkle 2.9.6。後者は[上流の修正記録](https://sparkle-project.org/documentation/security-and-reliability/)に該当版がある。[SocketRocket 0.7.1](https://github.com/facebookincubator/SocketRocket/releases/tag/0.7.1) の変更には非推奨 API 対応等があり、[Lua 5.4.7](https://www.lua.org/bugs.html#5.4.7) には上流の不具合記録がある。これだけでは LES での実害・修正済み範囲を断定できず、依存の一括更新は行わない。
- [同梱処理](../scripts/bundle-les-notices.sh)でルートの MIT 本文、CREDITS、LES の COPYING/AUTHORS、Lua 本文、拡張・Pods のライセンスと acknowledgements を Resources/Notices に配置。[検査](../scripts/verify-les-bundle.sh)でソース・生成物を照合。[ハッシュ台帳](les-distribution.sha256)にロック、Lua ヘッダ、音源6点、デバイス1点、サンプル1点を固定。変更時に台帳だけ再生成せず、上流の差分・許諾・出典を確認すること。ハッシュは権利の証明でも全ソースの完全性検査でもない。全 SDK の保守期限・適用パッチと資産別の再配布証跡は要確認。
- 初期化失敗時の意図的なクラッシュ経路を除去。Lua 異常内容をログへそのまま出さず、設定リセット・Spoon・復旧・起動確認等を日英対応。アプリ起動・設定ファイルオープンなどの旧 API を置換。CLI の空回りをセマフォ待ちに変え、読み込み途中のエラーは実行しない。
- [macos-14 廃止](https://blog.github.com/changelog/2026-10-01-github-actions-macos-14-runner-image-retirement/)に対応して[macos-15](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) / Xcode 16.4 を指定。ブランチ向けのビルドではローカル署名で検査、タグ配布の Developer ID・公証・Gatekeeper 検査は維持。別ランナーの公開ジョブではリポジトリを明示。タグ作成・公開は行っていない。

## 検証と残件

- [初回の環境と隔離手順](MACOS_AUDIT_2026-12-12.md#L11)を継続。Mac17,3 / M5 arm64 / macOS 27.2.1 / Xcode 27.2。テスト用コピーを使い、鍵のないローカル署名。Debug arm64、Release Universal、Release analyze 成功。生成物 1.0.0 (7048) / macOS 12.0。LES 77ファイルがソースと一致、テスト混入なし。実体100の Universal Mach-O 計200スライスの最低OSはいずれも12以下。本体と dSYM の UUID は両 CPU 一致。Intel で実行した結果ではない。
- Docker の Lua 395成功、Luacheck 104ファイル・警告43・エラー0。Node 29成功。ネイティブ分離試験成功。LuaSkin から同梱設定・メモ・統計・スキャン・59項目のメニュー・10回のポップアップ再構築・CLI リンクの競合と復旧を確認。
- Xcode 静的解析676ファイル・両CPU合算で前回142件→132件。今回追加時の CLI の null 警告は初期化失敗分岐を追加して解消。残りはローカライズ106、参照8、null 6、C文字列4、ストリーム4、未使用2、assert 2。テスト用クラッシュ関数、上流 Lua・SQLite、IPC・Razer の所有権など。再現未確認の警告を不具合数として扱わない。全体の網羅率は未測定。
- 主な再実行コマンド（リポジトリ直下。ビルドは[初回の隔離条件](MACOS_AUDIT_2026-12-12.md#L181)を使用。DD はその DerivedData の絶対パス）：

```sh
docker run --rm --network none -v "$PWD:/app:ro" -w /app les-audit:local-20261212 sh scripts/run-lua-tests.sh
node --test extensions/les/tests/ui_keyboard_spec.mjs
bash scripts/test-les-macos.sh "$DD"
xcrun clang -O2 -fobjc-arc -fmodules -framework AppKit '-DLES_HOST_BUNDLE_ID="org.les.Live-Enhancement-Suite-Custom"' scripts/test-les-watcher.m -o "$DD/watcher-prof"
"$DD/watcher-prof" --profile
xcrun xctrace record --template "Time Profiler" --time-limit 36s --output "$DD/watcher.trace" --target-stdout - --launch -- "$DD/watcher-prof" --profile
```

次の受入は専用 Mac で、Live が AXDocument を提供する条件、ログイン・復帰、移行拒否と旧版への復旧、権限を絞った署名候補の拡張互換性を確認する。[未確認事項](MACOS_AUDIT_2026-12-12.md#L338)と公開版との履歴差、再配布許諾の確認を済ませてから配布を判断する。
