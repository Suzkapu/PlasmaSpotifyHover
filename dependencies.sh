#!/usr/bin/env bash

ensure_build_dependencies() {
    local distro package
    local -a required missing=() install_command
    distro=$(plasma_distro) || return
    required=(git cmake tar util-linux)
    case "$distro" in
        arch)
            required+=(gcc ninja python libplasma qt6-base qt6-declarative
                kconfig kcoreaddons kglobalaccel ki18n kio kitemmodels knotifications kservice kwindowsystem kxmlgui
                plasma-activities plasma-activities-stats libksysguard)
            install_command=(pacman -S --needed)
            ;;
        fedora)
            required+=(gcc-c++ ninja-build python3 extra-cmake-modules
                qt6-qtbase-devel qt6-qtdeclarative-devel libplasma-devel plasma-workspace-devel
                plasma-activities-devel plasma-activities-stats-devel libksysguard-devel
                kf6-kconfig-devel kf6-kcoreaddons-devel kf6-kglobalaccel-devel kf6-ki18n-devel
                kf6-kio-devel kf6-kitemmodels-devel kf6-knotifications-devel kf6-kservice-devel kf6-kwindowsystem-devel kf6-kxmlgui-devel)
            install_command=(dnf install)
            ;;
        debian)
            required+=(g++ ninja-build python3 extra-cmake-modules
                qt6-base-dev qt6-declarative-dev libplasma-dev plasma-workspace-dev
                libplasmaactivities-dev libplasmaactivitiesstats-dev libksysguard-dev
                libkf6config-dev libkf6coreaddons-dev libkf6globalaccel-dev libkf6i18n-dev
                libkf6kio-dev libkf6itemmodels-dev libkf6notifications-dev libkf6service-dev libkf6windowsystem-dev libkf6xmlgui-dev)
            install_command=(apt-get install)
            ;;
    esac

    for package in "${required[@]}"; do
        if ! package_versions "$package" >/dev/null 2>&1; then
            missing+=("$package")
        fi
    done
    if (( ${#missing[@]} == 0 )); then
        return
    fi
    printf 'Missing build dependencies: %s\n' "${missing[*]}"
    sudo "${install_command[@]}" "${missing[@]}" || return
    mkdir -p "$data_dir"
    printf '%s\n' "${missing[@]}" >> "$data_dir/build-dependencies-installed"
}
