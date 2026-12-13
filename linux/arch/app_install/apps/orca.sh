#!/usr/bin/env bash
# 通过 AppManager 安装或更新 Orca 官方 AppImage。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

main() {
    local pattern

    # 按 CPU 架构匹配官方稳定版 AppImage。
    case "$(uname -m)" in
        x86_64) pattern='orca-linux.AppImage' ;;
        aarch64) pattern='orca-linux-arm64.AppImage' ;;
        *) printf 'Orca 未提供当前架构的 AppImage。\n' >&2; return 1 ;;
    esac
    install_github_appimage orca-ide.desktop stablyai/orca "$pattern"
}

main "$@"
