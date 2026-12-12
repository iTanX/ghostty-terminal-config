# 供应用安装脚本复用：配置 deb-transfer 仓库并安装指定软件包。

configure_deb_transfer_repo() (
    local repo_url='https://wk-debt.frankchan.eu.org:8443/pacman'
    local fingerprint='B3D5B80D501B3540CC535D6DF1BB527E938180A1'
    local repos key_dir public_key downloaded_fingerprint

    # 1. 查询 Pacman 的有效配置，包含通过 Include 加载的仓库。
    repos="$(pacman-conf --repo-list)"
    if grep -Fxq deb-transfer <<< "$repos"; then
        return 0
    fi

    # 2. 下载仓库公钥，仅接受部署时核对的主密钥指纹。
    key_dir="$(mktemp -d)"
    trap 'find "$key_dir" -depth -delete' EXIT
    public_key="$key_dir/public-key.gpg"
    curl --fail --silent --show-error --location --retry 3 --connect-timeout 15 \
        --proto '=https' --proto-redir '=https' --output "$public_key" "$repo_url/public-key.gpg"
    downloaded_fingerprint="$(gpg --batch --no-options --homedir "$key_dir" \
        --with-colons --show-keys "$public_key" |
        awk -F: '$1 == "pub" {primary = 1} $1 == "fpr" && primary {print $10; primary = 0}')"
    if [[ "$downloaded_fingerprint" != "$fingerprint" ]]; then
        printf 'deb-transfer 仓库公钥指纹不匹配，无法导入。\n' >&2
        return 1
    fi

    # 3. 在锁内复查仓库，完成公钥导入和本地签名后再追加配置。
    # 公钥文件由当前用户打开，经标准输入交给 pacman-key。
    # shellcheck disable=SC2024
    sudo flock /run/deb-transfer-pacman.lock bash -euo pipefail -c '
        repos="$(pacman-conf --repo-list)"
        if grep -Fxq deb-transfer <<< "$repos"; then
            exit 0
        fi
        pacman-key --add -
        pacman-key --lsign-key "$2"
        printf "\n[deb-transfer]\nSigLevel = PackageRequired DatabaseRequired TrustedOnly\nServer = %s\n" "$1" \
            >> /etc/pacman.conf
    ' bash "$repo_url" "$fingerprint" < "$public_key"
)

install_deb_transfer_package() {
    local package="$1" old_package
    shift

    # 1. 检查运行环境和可能占用同一路径的旧软件包。
    if [[ "$EUID" -eq 0 || "$(uname -sm)" != 'Linux x86_64' ]]; then
        printf '请在 x86_64 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    for old_package in "$@"; do
        if pacman -Q "$old_package" >/dev/null 2>&1; then
            printf '已安装可能冲突的 %s，请先移除该软件包后重试。\n' "$old_package" >&2
            return 1
        fi
    done

    # 2. 确保仓库已配置，再同步索引、升级系统并从指定仓库安装。
    configure_deb_transfer_repo
    sudo pacman -Syu --needed --noconfirm "deb-transfer/$package"
}
