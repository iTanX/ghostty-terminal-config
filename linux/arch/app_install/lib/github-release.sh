# 解析 GitHub 稳定版 AppImage，并校验下载文件。

github_appimage_asset() {
    /usr/bin/python3 -I - "$1" "$2" <<'PY'
from fnmatch import fnmatchcase
from urllib.error import HTTPError
from urllib.request import Request, urlopen
import json
import re
import sys

repo, pattern = sys.argv[1:]
base = f"https://github.com/{repo}/releases"
prefix = base + "/download/"

def open_github(url):
    return urlopen(Request(url, headers={"User-Agent": "arch-app-install"}), timeout=30)

# 公开 API 限流时，从官方发布页读取同一份下载地址、SHA-256 和版本标签。
try:
    with open_github(f"https://api.github.com/repos/{repo}/releases/latest") as response:
        release = json.load(response)
        assets = release["assets"]
        tag_name = release.get("tag_name") or ""
except HTTPError as error:
    if error.code not in (403, 429):
        raise
    with open_github(base + "/latest") as response:
        release_url = response.geturl()
    tag_prefix = base + "/tag/"
    if not release_url.startswith(tag_prefix):
        sys.exit("无法从 GitHub 发布页确定最新稳定版。")
    tag_name = release_url[len(tag_prefix):].split("?", 1)[0].split("#", 1)[0]
    with open_github(base + "/expanded_assets/" + tag_name) as response:
        rows = response.read().decode().split("</li>")
    assets = []
    for row in rows:
        for href in re.findall(r'href="(/[^"]+\.AppImage)"', row):
            url = "https://github.com" + href
            digest = re.search(r'value="(sha256:[0-9a-f]{64})"', row)
            if url.startswith(prefix):
                assets.append(dict(name=href.rsplit("/", 1)[1], browser_download_url=url,
                                   digest=digest[1] if digest else ""))

# 支持以 re: 前缀传入正则表达式，用于在同一发布页排除 beta 等同名变体。
if pattern.startswith("re:"):
    regex = re.compile(pattern[3:])
    matches = [asset for asset in assets if regex.fullmatch(asset["name"])]
else:
    matches = [asset for asset in assets if fnmatchcase(asset["name"], pattern)]
if len(matches) != 1:
    sys.exit(f"最新稳定版中未找到唯一匹配的 AppImage：{pattern}")
asset = matches[0]
name, url, digest = asset["name"], asset["browser_download_url"], asset.get("digest") or ""
if not (re.fullmatch(r"[A-Za-z0-9._-]+\.AppImage", name)
        and url.startswith(prefix) and url.endswith("/" + name)
        and re.fullmatch(r"sha256:[0-9a-f]{64}", digest)):
    sys.exit(f"AppImage 缺少有效的 GitHub 下载地址或 SHA-256：{name}")
print(url, digest.removeprefix("sha256:"), tag_name, sep="\t")
PY
}

appimage_matches_sha256() {
    local checksum
    checksum="$(sha256sum < "$1")" || return 1
    [[ "${checksum%% *}" == "$2" ]]
}

download_verified_appimage() {
    local url="$1" archive="$2" digest="$3"

    printf '正在下载 %s……\n' "${archive##*/}"
    curl --fail --location --retry 3 --connect-timeout 15 --remove-on-error \
        --proto '=https' --proto-redir '=https' --output "$archive" "$url"
    if ! appimage_matches_sha256 "$archive" "$digest"; then
        printf '%s 的 SHA-256 校验失败。\n' "${archive##*/}" >&2
        return 1
    fi
}
