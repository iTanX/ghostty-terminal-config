#!/usr/bin/env bash
# 通过 AppManager 安装或更新 draw.io 官方 AppImage。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

main() {
    local arch

    # 按 CPU 架构匹配官方稳定版 AppImage。
    case "$(uname -m)" in
        x86_64) arch=x86_64 ;;
        aarch64) arch=arm64 ;;
        *) printf 'draw.io 未提供当前架构的 AppImage。\n' >&2; return 1 ;;
    esac
    install_github_appimage drawio.desktop jgraph/drawio-desktop "drawio-${arch}-*.AppImage"
}

main "$@"
