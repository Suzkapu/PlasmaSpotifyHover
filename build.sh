#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
source ./plasma-versions.sh

if (( $# > 1 )); then
    echo "Usage: $0 [path-to-KDE-plasma-desktop-checkout]" >&2
    exit 2
fi

key=$(plasma_key)
version=$(plasma_version plasma-desktop)
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || "$version" != "$(plasma_version plasma-workspace)" ]]; then
    echo "Install matching Plasma Desktop and Workspace releases before building." >&2
    exit 1
fi

mkdir -p build
exec 9>build/build.lock
flock 9

tag="v$version"
upstream="$PWD/build/upstream"
if (( $# == 1 )); then
    upstream=$(realpath -- "$1")
elif [[ ! -d "$upstream/.git" ]]; then
    git init -q "$upstream"
fi
if ! git -C "$upstream" rev-parse --verify --quiet "refs/tags/$tag^{commit}" >/dev/null; then
    if (( $# == 1 )); then
        echo "The supplied KDE checkout needs tag $tag." >&2
        exit 1
    fi
    git -C "$upstream" fetch --depth 1 https://github.com/KDE/plasma-desktop.git "refs/tags/$tag:refs/tags/$tag"
fi

source_dir="$PWD/build/source-$key"
build_dir="$PWD/build/$key"
mkdir -p "$source_dir"
git -C "$upstream" archive "$tag" applets/taskmanager kcms/recentFiles | tar -x -C "$source_dir"
cp CMakeLists.txt "$source_dir/"
cp spotify.cpp "$source_dir/applets/taskmanager/"
if ! (cd "$source_dir" && GIT_CEILING_DIRECTORIES="$PWD/.." git apply "$OLDPWD/taskmanager.patch"); then
    echo "The Task Manager patch needs updating for Plasma $version." >&2
    exit 1
fi

if [[ -z "${ECM_DIR:-}" && ! -f /usr/share/ECM/cmake/ECMConfig.cmake ]]; then
    frameworks=$(plasma_version kconfig)
    ecm="$PWD/build/ecm-$frameworks"
    if [[ ! -f "$ecm/install/share/ECM/cmake/ECMConfig.cmake" ]]; then
        mkdir -p "$ecm"
        if [[ ! -d "$ecm/source/.git" ]]; then
            git clone --depth 1 --branch "v$frameworks" https://github.com/KDE/extra-cmake-modules.git "$ecm/source"
        fi
        cmake -S "$ecm/source" -B "$ecm/build" -G Ninja -DBUILD_TESTING=OFF -DBUILD_HTML_DOCS=OFF -DBUILD_MAN_DOCS=OFF -DCMAKE_INSTALL_PREFIX="$ecm/install"
        cmake --build "$ecm/build" --target install
    fi
    export ECM_DIR="$ecm/install/share/ECM/cmake"
fi

cmake -S "$source_dir" -B "$build_dir" -G Ninja -DCMAKE_BUILD_TYPE=Release -DEXPECTED_PLASMA_VERSION="$version" -DECM_DIR="${ECM_DIR:-/usr/share/ECM/cmake}"
cmake --build "$build_dir" --parallel "${BUILD_JOBS:-4}"
