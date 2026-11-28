#!/usr/bin/env bash

plasma_distro() (
    source /etc/os-release
    local entry
    for entry in "$ID" ${ID_LIKE:-}; do
        case "$entry" in
            arch|cachyos|manjaro) echo arch; return ;;
            fedora) echo fedora; return ;;
            debian|ubuntu) echo debian; return ;;
        esac
    done
    echo "Supported package managers: pacman (Arch), DNF (Fedora), and APT (Debian)." >&2
    return 1
)

package_versions() {
    local package rows status version
    case "$(plasma_distro)" in
        arch) LC_ALL=C pacman -Q "$@" ;;
        fedora) LC_ALL=C rpm -q --queryformat '%{NAME} %{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' "$@" ;;
        debian)
            rows=$(LC_ALL=C dpkg-query -W -f='${db:Status-Status} ${binary:Package} ${Version}\n' "$@") || return
            while read -r status package version; do
                [[ "$status" == installed ]] || return 1
                printf '%s %s\n' "$package" "$version"
            done <<< "$rows"
            ;;
        *) return 1 ;;
    esac
}

plasma_packages() {
    case "$(plasma_distro)" in
        arch) package_versions plasma-desktop plasma-workspace libplasma qt6-base qt6-declarative kconfig ;;
        fedora) package_versions plasma-desktop plasma-workspace libplasma qt6-qtbase qt6-qtdeclarative kf6-kconfig ;;
        debian) package_versions plasma-desktop plasma-workspace libplasma7 libqt6core6t64 libqt6qml6 libkf6configcore6 ;;
        *) return 1 ;;
    esac
}

plasma_version() {
    local package=$1 row version
    if [[ "$package" == kconfig ]]; then
        case "$(plasma_distro)" in
            fedora) package=kf6-kconfig ;;
            debian) package=libkf6configcore6 ;;
        esac
    fi
    row=$(package_versions "$package") || return
    version=${row#* }
    version=${version#*:}
    if [[ "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+)([-+~.]|$) ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
    else
        printf 'Cannot read upstream version for %s.\n' "$package" >&2
        return 1
    fi
}

check_plasma_version() {
    local desktop workspace
    desktop=$(plasma_version plasma-desktop) || return
    workspace=$(plasma_version plasma-workspace) || return
    if [[ ! "$desktop" =~ ^6\.([0-9]+)\.[0-9]+$ ]] ||
        (( BASH_REMATCH[1] < 7 )) || [[ "${desktop%.*}" != "${workspace%.*}" ]]; then
        echo "This plugin requires Plasma Desktop and Workspace 6.7 or newer in the same Plasma release series." >&2
        return 1
    fi
}

plasma_key() {
    local packages digest
    packages=$(plasma_packages) || return
    digest=$(printf '%s\n' "$packages" | sha256sum) || return
    printf '%s\n' "${digest%% *}"
}
