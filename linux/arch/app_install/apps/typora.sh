#!/usr/bin/env bash
# 使用 Yay 从 AUR 安装 Typora 的官方 Linux 包重新打包版。
set -euo pipefail

main() {
    # 1. 检查运行身份及 Yay 依赖。
    if [[ "$EUID" -eq 0 ]]; then
        printf '请以普通用户运行，不要使用 sudo。\n' >&2
        return 1
    fi
    if ! command -v yay >/dev/null 2>&1; then
        printf '缺少 yay，请先安装 yay 后重新运行。\n' >&2
        return 1
    fi

    # 2. 安装 AUR 当前版本；已是同版本时跳过重新安装。
    yay -S --aur --needed --noconfirm typora

    # 3. 确认安装完成后再提示结果和许可要求。
    if ! pacman -Q typora >/dev/null 2>&1; then
        printf 'Typora 安装后未在 Pacman 数据库中找到。\n' >&2
        return 1
    fi
    printf 'Typora 安装完成；完整功能需购买许可证。\n'
}

main "$@"
