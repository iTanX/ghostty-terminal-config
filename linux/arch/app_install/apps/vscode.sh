#!/usr/bin/env bash
# 使用 Yay 从 AUR 安装微软官方 VSCode 二进制包。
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

    # 2. 拒绝与官方二进制包冲突的 Arch 开源构建，避免安装时被动卸载。
    if pacman -Q code >/dev/null 2>&1; then
        printf '已安装冲突的 code 包，请先执行 sudo pacman -Rns code 后重试。\n' >&2
        return 1
    fi

    # 3. 安装 AUR 当前版本；已是同版本时跳过重新安装。
    yay -S --aur --needed --noconfirm visual-studio-code-bin

    # 4. 确认安装完成后再提示结果。
    if ! pacman -Q visual-studio-code-bin >/dev/null 2>&1; then
        printf 'VSCode 安装后未在 Pacman 数据库中找到。\n' >&2
        return 1
    fi
    printf 'VSCode 安装完成。\n'
}

main "$@"
