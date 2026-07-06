# Claude Code Setup (WSL Ubuntu)

`setup.sh` は WSL 上の Ubuntu に Claude Code の実行環境を整えるセットアップスクリプトです。

## 実行内容

1. WSL / Ubuntu / WSL2カーネル / sudo権限 / ディスク空き容量（HOME配下10GB以上）の確認
2. Windows側のビルド番号確認（`powershell.exe` が使える場合のみ）
3. `apt-get update`（および任意で `apt-get upgrade`）
4. 必要パッケージのインストール（`ca-certificates`, `curl`, `git`, `wget`, `build-essential`, `gnupg`）
5. インターネット接続確認（github.comへの疎通）
6. `nvm` の導入（未導入の場合。GitHub Releaseの最新タグを取得し、失敗時はフォールバックバージョンを使用）
7. Node.js LTS の導入（既存バージョンが `REQUIRED_NODE_MAJOR` 未満の場合。LTSでも満たさない場合は該当メジャーバージョンを明示インストール）
8. Claude Code の導入（`npm install -g @anthropic-ai/claude-code`、未導入の場合のみ）
9. VSCodeの `code` コマンドが使える場合、WSL拡張（`ms-vscode-remote.remote-wsl`）の導入を試行（任意で日本語化拡張も）
10. 作業フォルダ（デフォルト `$HOME/claude-work`）の作成
11. セットアップ結果のサマリー表示

Claude Codeの初回認証は対話式のため、このスクリプトでは自動ログインは行いません。

## 実行方法

```bash
chmod +x setup.sh
./setup.sh
```

## 任意設定（環境変数）

| 環境変数 | デフォルト | 説明 |
|---|---|---|
| `RUN_APT_UPGRADE` | `1` | `0` にすると `apt-get upgrade` をスキップ |
| `INSTALL_VSCODE_JA` | `0` | `1` にするとVSCode日本語化拡張も導入 |
| `WORKDIR` | `$HOME/claude-work` | 作業フォルダのパス |
| `REQUIRED_NODE_MAJOR` | `22` | 必要なNode.jsのメジャーバージョン |
| `NVM_FALLBACK_VERSION` | `v0.40.5` | nvmの最新タグ取得に失敗した場合のフォールバックバージョン |

例:

```bash
RUN_APT_UPGRADE=0 ./setup.sh
INSTALL_VSCODE_JA=1 ./setup.sh
WORKDIR="$HOME/my-claude-work" ./setup.sh
```
