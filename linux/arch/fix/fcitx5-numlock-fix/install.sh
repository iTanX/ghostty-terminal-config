#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$(realpath -- "$0")")"
package=packages/fcitx5-5.1.23-1.1-x86_64.pkg.tar.zst
package_version=5.1.23-1.1

if [[ $# -gt 1 || ( $# -eq 1 && $1 != --check ) ]]; then
    printf '用法：%s [--check]\n' "$0" >&2
    exit 2
fi

sha256sum --check SHA256SUMS
if [[ $(uname -m) != x86_64 ]] || [[ ! -f /etc/arch-release ]]; then
    printf '此安装包适用于 Arch Linux x86_64。\n' >&2
    exit 1
fi

if [[ ${1:-} == --check ]]; then
    pacman -Qip "$package"
    exit 0
fi

if installed=$(pacman -Q fcitx5 2>/dev/null); then
    installed_version=${installed#fcitx5 }
    if (( $(vercmp "$installed_version" "$package_version") > 0 )); then
        printf '现有 Fcitx5 %s 比本地包 %s 更新，已停止安装以避免降级。\n' \
            "$installed_version" "$package_version" >&2
        exit 1
    fi
fi

sudo pacman -U -- "$package"
pacman -Q fcitx5
printf '安装完成。请注销 GNOME 后重新登录，再测试小键盘。\n'
