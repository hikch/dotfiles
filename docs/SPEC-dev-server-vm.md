# SPEC: iMac の NixOS の VM（dev-server）

## 目的
iMac 2020（Intel、macOS）の UTM に NixOS の VM を作り、iMac から SSH で入れるようにする。dotfiles の Linux 対応（別タスク）の検証の場にする。

## 決定事項（人間、2027-01-02）
- ホスト名 `dev-server`、ユーザー `hu`。
- UTM の Apple Virtualization を先に試す。問題があれば QEMU（HVF）。
- NixOS の最新の安定版（x86_64-linux）。2 vCPU、16GB、可変長のディスク 100GB、Shared Network、GUI なし。Home Manager は使わない。
- Nix のビルドは `max-jobs = 1`、`cores = 2` から始める（CPU 負荷と静音）。
- NixOS の設定は dotfiles と独立した `nixos-config` リポジトリ（Flakes、単一ホスト、モジュール分割なし）。GitHub には Private で作る予定（作成と push は事前に確認）。
- SSH: iMac → VM は公開鍵認証。鍵は iMac に VM 専用のものを作る。VM の受け入れる公開鍵は NixOS の設定で管理。GitHub は HTTPS と gh。MacBook から入るときは別の鍵。秘密鍵・認証情報は Git に入れない。
- UTM の操作は公式の CLI（utmctl）と AppleScript を優先し、GUI の座標操作やキー入力の疑似操作は避ける。

## 範囲外
iMac のディスクの消去、macOS の変更、Jellyfin・Docker Desktop・外付け HDD、Hermes、Tailscale の導入、MacBook の設定、dotfiles の変更（別タスク）。

## 受入条件
- A1: UTM が Homebrew cask で入り、`hosts/iMac-2020.Brewfile` に `cask "utm"` がある。
- A2: NixOS の ISO を公式の配布元から取り、公式の SHA-256 と一致する。
- A3: UTM に VM `dev-server` があり、Apple Virtualization（だめなら QEMU）、2 vCPU、16GB、可変長 100GB、Shared Network。
- A4: VM の NixOS が起動し、iMac から `ssh dev-server` で `hu` としてパスワードなしで入れる。パスワードでの SSH は無効。
- A5: `nixos-config` のローカルリポジトリに、VM で `nixos-rebuild switch --flake` できる設定（flake.nix、flake.lock、configuration.nix、hardware-configuration.nix）があり、VM の状態と一致する。`max-jobs = 1`、`cores = 2`。git・gnumake・fish・devbox・openssh が入る。
- A6: 秘密鍵・パスワードのハッシュ・認証情報がどのリポジトリにも入っていない。
- A7: VM を作り直す手順が nixos-config に残っている（短い README か手順のスクリプト）。
