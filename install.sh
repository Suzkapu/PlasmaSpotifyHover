#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/plasma-spotify-hover"
drop_in="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/plasma-plasmashell.service.d/90-spotify-hover.conf"

source ./plasma-versions.sh
source ./dependencies.sh

publish_plugin() {
    local key=$1 plugin_dir temp
    local plugin="plasma/applets/org.kde.plasma.taskmanager.so"
    ./build.sh
    if [[ "$(plasma_key)" != "$key" ]]; then
        echo "Plasma packages changed during the build. Retry with the new versions." >&2
        return 1
    fi
    plugin_dir="$data_dir/builds/$key/plasma/applets"
    mkdir -p -- "$plugin_dir"
    temp=$(mktemp -- "$plugin_dir/.taskmanager.XXXXXX")
    if ! install -m755 "build/$key/plugins/$plugin" "$temp" ||
        ! mv -fT -- "$temp" "$plugin_dir/org.kde.plasma.taskmanager.so"; then
        rm -f -- "$temp"
        return 1
    fi
}

case "${1:-enable}" in
    enable|reconnect)
        for path in "$data_dir" "$PWD"; do
            if [[ "$path" == *['"%\$']* || "$path" == *$'\n'* ]]; then
                echo "Unsupported characters in the installation or project path." >&2
                exit 1
            fi
        done
        check_plasma_version
        ensure_build_dependencies
        publish_plugin "$(plasma_key)"

        auth_command=connect
        if [[ "${1:-}" == reconnect ]]; then
            auth_command=reconnect
        fi
        echo "Checking Spotify authorization…"
        python3 spotify-library.py "$auth_command"

        install -Dm644 spotify-library.py "$data_dir/spotify-library.py"
        install -Dm644 plasma-versions.sh "$data_dir/plasma-versions.sh"
        install -Dm755 launch-plasma.sh "$data_dir/launch-plasma.sh"
        mkdir -p -- "$(dirname -- "$drop_in")"
        printf '[Service]\nExecStart=\nExecStart="%s/launch-plasma.sh" "%s"\n' "$data_dir" "$PWD" > "$drop_in"
        ;;
    refresh)
        [[ -f "$drop_in" ]] || exit 0
        key=$(plasma_key)
        if [[ ! -f "$data_dir/builds/$key/plasma/applets/org.kde.plasma.taskmanager.so" ]]; then
            publish_plugin "$key"
            if [[ -f "$drop_in" ]]; then
                systemctl --user --no-block try-restart plasma-plasmashell.service
            fi
        fi
        exit 0
        ;;
    disable|uninstall)
        rm -f -- "$drop_in"
        systemctl --user stop plasma-spotify-hover-rebuild.service 2>/dev/null || true
        if [[ "$1" == uninstall ]]; then
            rm -rf -- "$data_dir/builds"
            rm -f -- "$data_dir/plugins/plasma/applets/org.kde.plasma.taskmanager.so" \
                "$data_dir/launch-plasma.sh" "$data_dir/plasma-versions.sh" "$data_dir/spotify-library.py"
        fi
        ;;
    *)
        echo "Usage: $0 [enable|reconnect|disable|uninstall]" >&2
        exit 2
        ;;
esac
echo "Applying the Plasma service configuration…"
systemctl --user daemon-reload
systemctl --user restart plasma-plasmashell.service
echo "Plasma reloaded."
