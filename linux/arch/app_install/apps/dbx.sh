#!/usr/bin/env bash
# 通过 AppManager 安装或更新 DBX 官方 AppImage。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

main() {
    local arch

    # 按 CPU 架构匹配正式版 AppImage，排除同一发布页中附带的 -beta 资产。
    case "$(uname -m)" in
        x86_64) arch=amd64 ;;
        aarch64) arch=arm64 ;;
        *) printf 'DBX 未提供当前架构的 AppImage。\n' >&2; return 1 ;;
    esac
    install_github_appimage DBX.desktop t8y2/dbx "re:DBX_[0-9]+(?:\.[0-9]+)+_${arch}\.AppImage"
}

main "$@"
