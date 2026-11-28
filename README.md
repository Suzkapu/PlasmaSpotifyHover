# Plasma Spotify Hover

A patch for KDE Plasma Desktop that adds a timeline and a heart to the existing Spotify taskbar hover preview. The timeline uses the MPRIS player Plasma already matches to the task, or for Flatpak Spotify, which Plasma can’t match itself, the player running in the `com.spotify.Client` sandbox. Click or drag to seek, or use the arrow keys when the slider has focus. A filled heart means the song is in your Spotify Liked Songs. Click the outline to save it or the filled heart to remove it. The heart is dimmed while its first status check for a song runs or while a change is saving.

## Install on Arch, Fedora, or Debian

From this project directory, run:

```sh
./install.sh
```

Use a KDE session managed by `plasma-plasmashell.service` with matching Plasma Desktop and Workspace release series, Plasma 6.7 or newer, Qt 6.10 or newer, and KDE Frameworks 6.26 or newer. Debian 13’s stock Plasma 6.3 is too old.

The installer detects the distro, checks which build dependencies are installed, and passes only the missing ones to pacman, DNF, or APT. The package manager will ask before installing them. The installer records the directly requested packages it added in `$XDG_DATA_HOME/plasma-spotify-hover/build-dependencies-installed` (default `~/.local/share`). It then builds the plugin against your installed Plasma Desktop release. It opens your [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) for first-time setup. Create or select an app with Web API access, add the loopback redirect URI printed in the terminal, and paste the app’s Client ID into the installer. Spotify requires Premium for Development Mode app owners.

The installer then opens Spotify’s consent page. Approve library access in your browser. After authorization succeeds, the installer puts the helper and plugin in your user data directory, enables the override, and restarts Plasma. The panel and desktop may briefly disappear during the restart. The installer reuses your existing Client ID and asks for library read access once if you are upgrading from the save-only version. If your Spotify session expires, click the sign-in button that replaces the heart in the hover preview. Finish signing in and approving access in your browser. The heart returns when the preview refreshes your Liked Songs status. To configure a different developer app, run `./install.sh reconnect`.

Play a song and hover over the Spotify taskbar entry. Keep **Show media and volume controls in tooltip** enabled in Task Manager settings. Seeking works locally. The timeline and heart work with the native Spotify Linux client and the Flathub Flatpak (`com.spotify.Client`). Local files, ads, and episodes may lack a usable track URI.

## Plasma upgrades

Keep this checkout in place after installing. On the next Plasma start after a tracked package changes, the launcher starts KDE’s stock panel and rebuilds the plugin in the background against the matching upstream KDE tag. If the build succeeds, Plasma reloads once to load the new plugin. If the patch no longer applies or the build fails, the stock panel stays active. See rebuild logs with `journalctl --user -u plasma-spotify-hover-rebuild.service`.

Built on CachyOS with Plasma 6.8.3. The patch also applies to upstream Plasma 6.7.4. Fedora and Debian installer paths were checked with simulated package-manager responses. Rebuilding requires network access for uncached source tags, Git, CMake, Ninja, a C++ compiler, and the Qt and KDE libraries listed in [CMakeLists.txt](CMakeLists.txt). On Arch, if Extra CMake Modules is missing, the builder fetches the matching KDE Frameworks release into the checkout’s build directory.

## Uninstall

```sh
./install.sh uninstall
```

This removes the Plasma service override and installed plugin files, stops any background rebuild, and reloads KDE’s stock panel. System packages and the dependency record are retained because other software may use them. Use `./install.sh disable` to restore the stock panel while keeping the plugin files. The Spotify refresh token lives in a user-only file called `spotify.json` under `${XDG_CONFIG_HOME:-~/.config}/plasma-spotify-hover/`. Remove it or revoke access in Spotify account settings to disconnect the account.

## Implementation notes

- Plasma packages the QML tooltip in a compiled Task Manager plugin shared by Task Manager and Icons-Only Task Manager. The patch applies to the [matching KDE source](https://github.com/KDE/plasma-desktop/tree/v6.8.2/applets/taskmanager).
- Flatpak Spotify reports the MPRIS desktop entry `spotify` through `xdg-dbus-proxy`, so Plasma can’t match it to the `com.spotify.Client` task by name or PID. The plugin then picks the player whose D-Bus peer has `name=com.spotify.Client` in `/proc/<pid>/root/.flatpak-info`, so a native client running at the same time is never chosen.
- Seeking follows KDE’s [Media Controller implementation](https://github.com/KDE/plasma-workspace/blob/v6.8.2/applets/mediacontroller/ExpandedRepresentation.qml) and the [MPRIS interface](https://specifications.freedesktop.org/mpris/latest/Player_Interface.html).
- The [Spotify library status API](https://developer.spotify.com/documentation/web-api/reference/check-library-contains) supplies the heart state. The [remove endpoint](https://developer.spotify.com/documentation/web-api/reference/remove-library-items) handles unliking. The GNOME [Spotify Controller](https://github.com/NarkAgni/spotify-controller/blob/640d3f6a5fe26e78bb75a58c64538ec1804ca7e0/core/playlist.js) was reviewed for comparison. Its heart stores favorites locally. This project implements the account save using Spotify’s [Save Items to Library](https://developer.spotify.com/documentation/web-api/reference/save-library-items) endpoint.

## License

The project’s original code is licensed under the [GNU Affero General Public License v3.0](LICENSE). The KDE files modified by the patch retain their upstream GPL and LGPL notices. Their license texts are included in this repository.
