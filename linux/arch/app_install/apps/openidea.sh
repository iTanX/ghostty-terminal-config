#!/usr/bin/env bash
# 通过 AppManager 安装或更新 OpenIDEA 官方 AppImage。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

main() {
    local arch

    # 按 CPU 架构匹配官方稳定版 AppImage。
    case "$(uname -m)" in
        x86_64) arch=amd64 ;;
        aarch64) arch=aarch64 ;;
        *) printf 'OpenIDEA 未提供当前架构的 AppImage。\n' >&2; return 1 ;;
    esac
    install_github_appimage OpenIDEA.desktop l0ng-ai/openidea "OpenIDEA_*_${arch}.AppImage"
    # Tauri 打包的 .DirIcon 指向 128x128 图标，提取包内 256x256 图标到 hicolor 主题供高分屏使用。
    appmanager_install_hicolor_icon OpenIDEA.desktop usr/share/icons/hicolor/256x256@2/apps/openidea.png 256x256 openidea.png
}

main "$@"
