#!/usr/bin/env bash
# Package revisions also matter on rolling releases, even when the KDE tag stays the same.
plasma_packages() {
    LC_ALL=C pacman -Q plasma-desktop plasma-workspace libplasma qt6-base qt6-declarative kconfig
}

plasma_version() {
    local package version
    package=$(pacman -Q "$1") || return
    version=${package#* }
    version=${version#*:}
    printf '%s\n' "${version%-*}"
}

plasma_key() {
    local packages digest
    packages=$(plasma_packages) || return
    digest=$(printf '%s\n' "$packages" | sha256sum) || return
    printf '%s\n' "${digest%% *}"
}
