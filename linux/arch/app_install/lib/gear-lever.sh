# 供 AppImage 安装脚本复用：准备 Gear Lever 并设置集成选项。

# 将启动命令和集成目录写入调用方的变量。
# shellcheck disable=SC2034
prepare_gear_lever() {
    local -n launcher="$1" destination="$2"
    local gear_id='it.mijorus.gearlever' scope
    local -a gear_settings

    # 1. 复用现有 Gear Lever，或从已配置的 Flathub 安装。
    if command -v gearlever >/dev/null 2>&1; then
        launcher=(gearlever)
        gear_settings=(gsettings)
    elif command -v flatpak >/dev/null 2>&1; then
        if ! flatpak info "$gear_id" >/dev/null 2>&1; then
            if flatpak remotes --user --columns=name | grep -Fx flathub >/dev/null; then
                scope=--user
            elif flatpak remotes --system --columns=name | grep -Fx flathub >/dev/null; then
                scope=--system
            else
                printf '未配置 Flathub，请先添加 Flathub 软件源。\n' >&2
                return 1
            fi
            flatpak install "$scope" --assumeyes flathub "$gear_id"
        fi
        launcher=(flatpak run "$gear_id")
        gear_settings=(flatpak run --command=gsettings "$gear_id")
    else
        printf '缺少 Gear Lever 和 Flatpak，请先完成系统的 Flatpak 设置。\n' >&2
        return 1
    fi

    # 2. 设置 AppImage 默认目录，并启用移动导入。
    destination="${HOME}/.local/opt/AppImages"
    mkdir -p -- "$destination"
    "${gear_settings[@]}" set "$gear_id" appimages-default-folder "$destination"
    "${gear_settings[@]}" set "$gear_id" move-appimage-on-integration true
}
