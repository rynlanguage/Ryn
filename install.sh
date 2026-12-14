#!/usr/bin/env bash
set -euo pipefail

repository="${RYN_REPOSITORY:-rynlanguage/Ryn}"
api_url="https://api.github.com/repos/${repository}/releases/latest"
[[ -n "${HOME:-}" || -n "${RYN_INSTALL_DIR:-}" ]] || { printf 'Ryn installer: HOME is not set; set RYN_INSTALL_DIR and RYN_HOME explicitly.
' >&2; exit 1; }
install_dir="${RYN_INSTALL_DIR:-${HOME}/.local/bin}"
ryn_home="${RYN_HOME:-${HOME}/.local/share/ryn}"

# Asks a yes/no question on the controlling terminal (stdin is often the script itself, via `curl | bash`,
# so it must not be read). Without a terminal the answer is always no.
ask_yes_no() {
    local reply=""
    if { exec 3</dev/tty; } 2>/dev/null; then
        printf '%s [y/N] ' "$1" >&3
        read -r reply <&3 || reply=""
        exec 3<&-
    fi
    [[ "$reply" == [yY]* ]]
}

on_path() {
    case ":$PATH:" in
        *":$1:"*) return 0 ;;
        *) return 1 ;;
    esac
}

# Creates a directory up front, so a permission problem is reported (and can be fixed with sudo, when the
# user agrees at a terminal) before anything is downloaded.
ensure_dir() {
    if mkdir -p "$1" 2>/dev/null; then
        return 0
    fi
    printf 'Ryn installer: cannot create %s (permission denied).
' "$1" >&2
    if ask_yes_no "Create it with sudo and hand it to your user?"; then
        sudo mkdir -p "$1" && sudo chown "$(id -un):$(id -gn)" "$1" && return 0
    fi
    return 1
}

fail() {
    printf 'Ryn installer: %s\n' "$*" >&2
    exit 1
}

for command_name in curl python3 tar sha256sum install; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command not found: $command_name"
done

[[ "$(uname -s)" == Linux ]] || fail 'this release currently provides a Bash installer for Linux only.'
case "$(uname -m)" in
    x86_64|amd64) ;;
    *) fail "Linux $(uname -m) does not have a published Ryn binary yet." ;;
esac

ensure_dir "$ryn_home" || fail "cannot create the Ryn home directory $ryn_home; rerun with a writable RYN_HOME."
ensure_dir "$install_dir" || fail "cannot create the install directory $install_dir; rerun with a writable RYN_INSTALL_DIR (the default $HOME/.local/bin usually works)."
install_dir="$(cd "$install_dir" && pwd)"

token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ -z "$token" ]] && command -v gh >/dev/null 2>&1; then
    token="$(gh auth token --hostname github.com 2>/dev/null || true)"
fi

api_headers=(-H 'Accept: application/vnd.github+json')
asset_headers=(-H 'Accept: application/octet-stream')
if [[ -n "$token" ]]; then
    api_headers+=(-H "Authorization: Bearer $token")
    asset_headers+=(-H "Authorization: Bearer $token")
fi

release_json="$(curl -fsSL "${api_headers[@]}" "$api_url")" || fail 'could not read the latest GitHub release; authenticate with `gh auth login` if the repository is private.'
asset_info="$(REPOSITORY="$repository" RELEASE_JSON="$release_json" python3 - <<'PY'
import json
import os
import re
import sys

repository = os.environ["REPOSITORY"]
release = json.loads(os.environ["RELEASE_JSON"])
tag = release.get("tag_name", "")
match = re.fullmatch(r"v(\d+\.\d+\.\d+)", tag)
if not match:
    sys.exit(f"latest release tag is not a stable Ryn version: {tag!r}")

version = match.group(1)
archive_name = f"ryn-{version}-linux-x86_64.tar.gz"
assets = {asset.get("name"): asset.get("url", "") for asset in release.get("assets", [])}
archive_url = assets.get(archive_name, "")
checksum_url = assets.get(archive_name + ".sha256", "")
prefix = f"https://api.github.com/repos/{repository}/releases/assets/"
if not archive_url.startswith(prefix) or not checksum_url.startswith(prefix):
    sys.exit(f"release {tag} is missing its Linux x86_64 archive or checksum")

print(tag)
print(archive_name)
print(archive_url)
print(checksum_url)
PY
)" || fail 'could not find the Linux x86_64 archive in the latest release.'
mapfile -t release_fields <<< "$asset_info"
tag="${release_fields[0]}"
archive_name="${release_fields[1]}"
archive_url="${release_fields[2]}"
checksum_url="${release_fields[3]}"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
archive_path="$work_dir/$archive_name"
checksum_path="$work_dir/$archive_name.sha256"
curl -fsSL "${asset_headers[@]}" "$archive_url" -o "$archive_path" || fail 'could not download the Linux archive.'
curl -fsSL "${asset_headers[@]}" "$checksum_url" -o "$checksum_path" || fail 'could not download the release checksum.'

expected_hash="$(awk 'NR == 1 { print $1 }' "$checksum_path")"
[[ "$expected_hash" =~ ^[[:xdigit:]]{64}$ ]] || fail 'the release checksum file is malformed.'
printf '%s  %s\n' "$expected_hash" "$archive_path" | sha256sum --check --status || fail 'the downloaded archive failed its SHA-256 check.'

version="${tag#v}"
directory="ryn-$version-linux-x86_64"
# The listing is read in full before it is searched: `grep -q` exits at the first match and
# would close the pipe early, so `pipefail` would report the killed `tar` instead of the match.
archive_listing="$(tar -tzf "$archive_path")" || fail 'the downloaded archive is not readable.'
grep -Fxq -- "$directory/ryn" <<<"$archive_listing" || fail 'the release archive does not contain the Ryn executable.'
grep -Fxq -- "$directory/rync" <<<"$archive_listing" || fail 'the release archive does not contain the Ryn compiler.'
# `ryn` finds `rync` and `stdlib` next to itself, so the whole directory is installed, and `ryn` is linked into the bin
# directory (the link is followed to the real location when it runs).
tar -xzf "$archive_path" -C "$work_dir" || fail 'the archive could not be extracted.'
[[ "$("$work_dir/$directory/ryn" --version)" == "ryn $version" ]] || fail 'the downloaded executable reported an unexpected version.'

rm -rf "$ryn_home/$version.new"
mv "$work_dir/$directory" "$ryn_home/$version.new"
rm -rf "$ryn_home/$version"
mv "$ryn_home/$version.new" "$ryn_home/$version"
ln -sfn "$ryn_home/$version/ryn" "$install_dir/ryn.new"
mv -f "$install_dir/ryn.new" "$install_dir/ryn"

# Make sure the install directory ends up on PATH for future shells. That needs no privilege in the usual
# `~/.local/bin` case (teach the shell startup files that exist), and only when that is impossible do we
# ask -- at a terminal, never silently -- to fall back to a sudo symlink in /usr/local/bin.
path_ready=0
sudo_linked=0
if on_path "$install_dir"; then
    path_ready=1
else
    # `.profile` is the POSIX login file shells on Debian-likes read; make sure it carries the block
    # (creating it when missing), then the interactive rc files that already exist.
    if [[ ! -f "$HOME/.profile" ]] && {
        printf '# Ryn CLI PATH\n'
        printf 'case ":$PATH:" in\n'
        printf '    *:"%s":*) ;;\n' "$install_dir"
        printf '    *) export PATH="%s:$PATH" ;;\n' "$install_dir"
        printf 'esac\n'
    } > "$HOME/.profile" 2>/dev/null; then
        path_ready=1
    fi
    for startup_file in "$HOME/.profile" "$HOME/.bashrc" "$HOME/.zshrc"; do
        [[ -f "$startup_file" ]] || continue
        if grep -Fq '# Ryn CLI PATH' "$startup_file" 2>/dev/null; then
            path_ready=1
            continue
        fi
        if {
            printf '\n# Ryn CLI PATH\n'
            printf 'case ":$PATH:" in\n'
            printf '    *:"%s":*) ;;\n' "$install_dir"
            printf '    *) export PATH="%s:$PATH" ;;\n' "$install_dir"
            printf 'esac\n'
        } >> "$startup_file" 2>/dev/null; then
            path_ready=1
        fi
    done
    fish_file="$HOME/.config/fish/config.fish"
    if [[ -f "$fish_file" ]]; then
        if grep -Fq '# Ryn CLI PATH' "$fish_file" 2>/dev/null; then
            path_ready=1
        elif printf '\n# Ryn CLI PATH\nset -gx PATH "%s" $PATH\n' "$install_dir" >> "$fish_file" 2>/dev/null; then
            path_ready=1
        fi
    fi
fi
if [[ $path_ready -eq 0 ]] && ask_yes_no "Add a 'ryn' symlink in /usr/local/bin with sudo so the command is on PATH?"; then
    if sudo ln -sfn "$ryn_home/$version/ryn" "/usr/local/bin/ryn" && sudo ln -sfn "$ryn_home/$version/rync" "/usr/local/bin/rync"; then
        sudo_linked=1
        printf 'Linked /usr/local/bin/ryn and /usr/local/bin/rync with sudo.\n'
    fi
fi

printf 'Installed Ryn %s to %s (linked from %s/ryn)\n' "$version" "$ryn_home/$version" "$install_dir"
if on_path "$install_dir" || [[ $sudo_linked -eq 1 ]]; then
    printf 'Run: ryn --version\n'
elif [[ $path_ready -eq 1 ]]; then
    printf 'Added %s to PATH in your shell startup files: open a new terminal, or run: %s/ryn --version\n' "$install_dir" "$install_dir"
else
    printf 'To use `ryn` by name, add its directory to PATH, e.g.: export PATH="%s:$PATH"\n' "$install_dir"
    printf 'Then run: ryn --version\n'
fi
