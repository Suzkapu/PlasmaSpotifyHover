#!/usr/bin/env bash
data_dir="$(dirname -- "${BASH_SOURCE[0]}")"
source "$data_dir/plasma-versions.sh"
project=$1

if key=$(plasma_key); then
    plugin_dir="$data_dir/builds/$key"
    if [[ -f "$plugin_dir/plasma/applets/org.kde.plasma.taskmanager.so" ]]; then
        export QT_PLUGIN_PATH="$plugin_dir${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
    elif [[ -x "$project/install.sh" ]]; then
        # Start the stock panel immediately while a separate service builds the replacement.
        systemd-run --user --no-block --collect --unit=plasma-spotify-hover-rebuild \
            --expand-environment=no --property=Type=exec --property=RuntimeMaxSec=10min \
            "$project/install.sh" refresh
    fi
fi

exec /usr/bin/plasmashell --no-respawn
