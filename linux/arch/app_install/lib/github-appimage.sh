# 从 GitHub Releases 下载、校验，并交给 AppManager 安装或更新。

source "$(dirname -- "${BASH_SOURCE[0]}")/appmanager.sh"

install_github_appimage() (
    local desktop_id="$1" repo="$2" pattern="$3"
    shift 3
    local manager installed asset url digest release_tag temp_dir archive update_url
    update_url="https://github.com/$repo"

    # 1. 准备 AppManager 并检查当前安装。
    prepare_appmanager manager "$@"
    installed="$(appmanager_installed_path "$desktop_id")"
    asset="$(github_appimage_asset "$repo" "$pattern")"
    IFS=$'\t' read -r url digest release_tag <<< "$asset"
    if [[ -f "$installed" ]] && appimage_matches_sha256 "$installed" "$digest"; then
        printf '%s 已是上游当前版本。\n' "${repo##*/}"
    else
        # 2. 下载并校验后，由 AppManager 复用同一应用的安装记录。
        temp_dir="$(mktemp -d -- "$APPMANAGER_CACHE_DIR/download.XXXXXXXX")"
        trap 'rm -rf -- "$temp_dir"' EXIT
        archive="$temp_dir/${url##*/}"
        download_verified_appimage "$url" "$archive" "$digest"
        appmanager_install_image "$manager" "$archive" "$desktop_id" "$installed" "$digest"
    fi

    # 3. 写入 AppManager 更新链接和版本标签，确保后续可在图形界面或命令行检查更新。
    appmanager_set_update_link "$desktop_id" "$update_url" "$release_tag"
    printf '%s 已就绪，AppManager 更新源：%s\n' "${repo##*/}" "$update_url"
)
