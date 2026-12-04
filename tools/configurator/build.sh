#!/usr/bin/env bash
# One-file configurator build with PyInstaller, into output/:
#   xbx-config-<version>-<os>-<cpu>[.exe]   Windows, macOS; Linux --release
#   xbx-config-<version>-linux-<cpu>-local  Linux without --release
# and, for the release builds (Windows, macOS, Linux --release), its
# third-party notices next to it: <file>-THIRD-PARTY-NOTICES.txt. The same
# text is inside the binary (Help → About); notices.py makes it.
# The version comes first: a name ending in ".1" reads as a man page to
# file managers, which then won't run it.
# Work files (venv, PyInstaller's) stay in build/<kind>/: local, release,
# windows.
#
# Usage (from anywhere): tools/configurator/build.sh [-p] [--release|--windows]
#   -p         pristine: recreate the venv and work folder, and delete earlier
#              versions of this file in output/ (same OS, CPU and kind)
#   --release  Linux: build in a Debian 12 container (podman or docker), so
#              the binary runs on Debian 12 (glibc 2.36) and every newer
#              distro; a -local build needs this system's glibc or newer
#   --windows  Linux: the Windows .exe, built with Windows Python under Wine
#              in a container (rootless podman: Wine's prefix belongs to the
#              container's root). The Forgejo workflow uses the same image.
#
# Needs Python 3 with tkinter and venv, and objdump on Linux (--release: only
# podman or docker; --windows: only podman). Containers: containers/. PyInstaller (requirements-build.txt) goes into the
# build's own venv; what goes in the file: xbx-config.spec. PyInstaller
# doesn't cross-build: each OS and CPU builds its own.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
image="xbx-config-build:debian12"

pristine=false
release=false
windows=false
for arg in "$@"; do
	case "$arg" in
	-p) pristine=true ;;
	--release) release=true ;;
	--windows) windows=true ;;
	*) echo "usage: $0 [-p] [--release|--windows]" >&2; exit 2 ;;
	esac
done

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$os" in
mingw* | msys* | cygwin*) os=windows ;;
darwin) os=macos ;;
esac
# inside the --windows image: Windows Python through wine ($PYTHON)
wine=false
if [ -n "${XBX_WINE_BUILD:-}" ]; then
	wine=true
	os=windows
fi

# Report everything missing at once.
missing=()
need_done() {
	[ ${#missing[@]} -eq 0 ] && return
	echo "missing:" >&2
	printf '  - %s\n' "${missing[@]}" >&2
	echo "install them with your system's package manager, then run $0 again" >&2
	exit 1
}

if $release || $windows; then
	$release && $windows && { echo "usage: $0 [-p] [--release|--windows]" >&2; exit 2; }
	opt=--release
	$windows && opt=--windows
	[ "$os" = linux ] || { echo "error: $opt is for Linux; elsewhere run $0" >&2; exit 2; }
	engines=(podman docker)
	containerfile=debian12.Containerfile
	if $windows; then
		engines=(podman)
		containerfile=windows.Containerfile
		image="xbx-config-build:windows"
	fi
	engine=""
	for e in "${engines[@]}"; do
		if command -v "$e" >/dev/null; then
			engine="$e"
			break
		fi
	done
	[ -n "$engine" ] || missing+=("$(printf '%s or ' "${engines[@]}" | sed 's/ or $//') (for $opt)")
	need_done

	echo "image: $image ($engine, from containers/$containerfile; the first build takes minutes)"
	"$engine" build --quiet -t "$image" -f "$here/containers/$containerfile" "$here/containers" >/dev/null
	run=("$engine" run --rm -v "$here:/src:z")
	$release && run+=(-e XBX_RELEASE_BUILD=1)
	if [ "$engine" = docker ]; then
		# rootless podman's root is the user already; docker's isn't
		run+=(--user "$(id -u):$(id -g)" -e HOME=/tmp)
	fi
	args=()
	$pristine && args+=(-p)
	"${run[@]}" "$image" /src/build.sh "${args[@]}" | sed "s#/src/#$here/#g"
	exit 0
fi

python="${PYTHON:-python3}"
if ! command -v "$python" >/dev/null; then
	missing+=("Python 3 ($python)")
else
	"$python" -c "import tkinter" 2>/dev/null || missing+=("Python's tkinter module")
	"$python" -c "import venv, ensurepip" 2>/dev/null ||
		missing+=("Python's venv module (with ensurepip)")
fi
if [ "$os" = linux ] && ! command -v objdump >/dev/null; then
	missing+=("objdump (binutils; PyInstaller needs it on Linux)")
fi
need_done

# inside the --release container: the release kind
kind=release
suffix=""
if [ "$os" = linux ] && [ -z "${XBX_RELEASE_BUILD:-}" ]; then
	kind=local
	suffix="-local"
fi
# own folder: the --windows and --release containers share build/
$wine && kind=windows
out="$here/output"
venv="$here/build/$kind/venv"
work="$here/build/$kind/pyinstaller"

target="$os-$(uname -m)$suffix" # e.g. linux-x86_64-local
# from $here: Git Bash doesn't convert a path inside the -c code for Windows Python
# tr: Windows Python ends lines with \r\n (Git Bash drops the \r; Wine doesn't)
version="$(cd "$here" && "$python" -c "import xbxconfig; print(xbxconfig.__version__)" | tr -d '\r')"
name="xbx-config-$version-$target"

if $pristine; then
	rm -rf "$venv" "$work"
	# earlier versions of this file only: same OS, CPU and kind
	for f in "$out"/xbx-config-*-"$target" "$out"/xbx-config-*-"$target".exe \
		"$out"/xbx-config-*-"$target"-THIRD-PARTY-NOTICES.txt; do
		[ -e "$f" ] || continue
		echo "removed: $f"
		rm -f "$f"
	done
fi

# -f: Linux doesn't see Wine's .exe as executable
if [ ! -f "$venv/bin/python" ] && [ ! -f "$venv/Scripts/python.exe" ]; then
	echo "venv: $venv"
	"$python" -m venv "$venv"
fi
vpy=("$venv/bin/python")
[ -f "${vpy[0]}" ] || vpy=("$venv/Scripts/python.exe")
$wine && vpy=(wine "${vpy[@]}")
if ! "${vpy[@]}" -m pip install --quiet --disable-pip-version-check \
	-r "$here/requirements-build.txt"; then
	echo "error: pip couldn't install requirements-build.txt (no internet?)" >&2
	exit 1
fi

echo "configurator $version -> $out/$name"

pyinstaller() {
	XBX_BUILD_NAME="$name" XBX_BUILD_KIND="$kind" "${vpy[@]}" -m PyInstaller --noconfirm --clean --log-level WARN \
		--distpath "$out" --workpath "$work" "$here/xbx-config.spec"
}
if $wine; then
	# Wine's C runtime (UCRT) DLLs aren't files PyInstaller can find: it warns
	# for each. Windows 10+ has them, so PyInstaller leaves them out there too.
	{ pyinstaller 2>&1 1>&3 | { grep -v "could not resolve 'api-ms-win-" || true; } >&2; } 3>&1
else
	pyinstaller
fi

ext=""
[ "$os" = windows ] && ext=".exe" # PyInstaller adds it
echo "built: $out/$name$ext"
if [ "$kind" != local ]; then
	cp "$here/build/$kind/THIRD-PARTY-NOTICES.txt" "$out/$name-THIRD-PARTY-NOTICES.txt"
	echo "notices: $out/$name-THIRD-PARTY-NOTICES.txt"
fi
