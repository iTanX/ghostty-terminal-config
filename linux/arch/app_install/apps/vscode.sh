#!/usr/bin/env bash
# 从 deb-transfer 仓库安装或更新 Visual Studio Code，并将桌面显示名称缩短为 VSCode。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/deb-transfer.sh"

# 通过用户级桌面入口覆盖系统入口，将 [Desktop Entry] 段的显示名称改为 VSCode，
# 避免后续 pacman 升级软件包时还原名称。
set_vscode_desktop_name() (
    local apps_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/applications"
    local src_desktop dst_desktop temp_desktop

    # 1. 定位软件包安装的系统级桌面入口文件。
    if [[ -f /usr/share/applications/com.microsoft.VSCode.desktop ]]; then
        src_desktop=/usr/share/applications/com.microsoft.VSCode.desktop
    elif [[ -f /usr/share/applications/code.desktop ]]; then
        src_desktop=/usr/share/applications/code.desktop
    else
        printf '未找到 Visual Studio Code 的系统桌面入口文件。\n' >&2
        return 1
    fi

    dst_desktop="${apps_dir}/$(basename -- "$src_desktop")"
    mkdir -p -- "$apps_dir"

    # 2. 仅替换 [Desktop Entry] 段的 Name 字段并移除本地化 Name[...]，保留右键动作等其余段。
    temp_desktop="$(mktemp -- "${apps_dir}/.vscode-desktop.XXXXXXXX")"
    trap 'rm -f -- "$temp_desktop"' EXIT
    awk '
        function flush_name() {
            if (!name_written) {
                print "Name=VSCode"
                name_written = 1
            }
        }
        /^[[:space:]]*\[.*\][[:space:]]*$/ {
            if (in_entry) {
                flush_name()
            }
            section = $0
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", section)
            in_entry = (section == "[Desktop Entry]")
            print
            next
        }
        in_entry && /^[[:space:]]*Name[[:space:]]*=/ {
            flush_name()
            next
        }
        in_entry && /^[[:space:]]*Name\[[^]]+\][[:space:]]*=/ {
            next
        }
        { print }
        END {
            if (in_entry) {
                flush_name()
            }
        }
    ' "$src_desktop" > "$temp_desktop"

    # 3. 仅在内容有变化时原子替换目标文件，并刷新用户级桌面入口缓存。
    if [[ ! -f "$dst_desktop" ]] || ! cmp -s -- "$temp_desktop" "$dst_desktop"; then
        chmod 0644 -- "$temp_desktop"
        mv -f -- "$temp_desktop" "$dst_desktop"
        update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
    fi
)

main() {
    install_deb_transfer_package deb-transfer-code code visual-studio-code-bin
    set_vscode_desktop_name
}

main "$@"
