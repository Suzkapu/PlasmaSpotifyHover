// SPDX-License-Identifier: AGPL-3.0-only

#include "backend.h"

#include <optional>

#include <KLocalizedString>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDBusObjectPath>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>

namespace
{
// Reads the app ID from the Flatpak sandbox the process runs in. Returns an empty string when the
// process is definitely not in a Flatpak, and nothing when that couldn't be determined.
std::optional<QString> flatpakAppId(uint pid)
{
    const QString root = QStringLiteral("/proc/%1/root").arg(pid);
    QFile info(root + QStringLiteral("/.flatpak-info"));
    if (!info.open(QIODevice::ReadOnly | QIODevice::Text)) {
        // A readable root without the file means a regular process. Anything else, such as the
        // process exiting or a permission error, may succeed on a later try.
        const QDir rootDir(root);
        if (rootDir.exists() && rootDir.isReadable() && !info.exists()) {
            return QString();
        }
        return std::nullopt;
    }
    bool inApplication = false;
    while (!info.atEnd()) {
        const auto line = QString::fromUtf8(info.readLine()).trimmed();
        if (line.startsWith(u'[')) {
            inApplication = line == QLatin1String("[Application]");
        } else if (inApplication && line.startsWith(QLatin1String("name="))) {
            return line.mid(5);
        }
    }
    return std::nullopt;
}
}

QObject *Backend::flatpakPlayer(QAbstractItemModel *players, const QString &appId)
{
    if (!players || appId.isEmpty()) {
        return nullptr;
    }
    const auto roles = players->roleNames();
    const int containerRole = roles.key("container", -1);
    const int multiplexerRole = roles.key("isMultiplexer", -1);
    if (containerRole < 0) {
        return nullptr;
    }
    for (int row = 0; row < players->rowCount(); ++row) {
        const auto index = players->index(row, 0);
        if (multiplexerRole >= 0 && index.data(multiplexerRole).toBool()) {
            continue;
        }
        auto *player = index.data(containerRole).value<QObject *>();
        const uint pid = player ? player->property("instancePid").toUInt() : 0;
        if (pid == 0) {
            continue;
        }
        // Only remember definite answers, so a failed read is retried on the next lookup.
        auto cached = m_flatpakAppIds.find(player);
        if (cached == m_flatpakAppIds.end() || cached->first != pid) {
            const auto id = flatpakAppId(pid);
            if (!id) {
                continue;
            }
            if (cached == m_flatpakAppIds.end()) {
                connect(player, &QObject::destroyed, this, [this, player] {
                    m_flatpakAppIds.remove(player);
                });
                cached = m_flatpakAppIds.insert(player, {pid, *id});
            } else {
                *cached = {pid, *id};
            }
        }
        if (cached->second == appId) {
            QQmlEngine::setObjectOwnership(player, QQmlEngine::CppOwnership);
            return player;
        }
    }
    return nullptr;
}

int Backend::cachedSpotifyLiked(const QString &key) const
{
    return m_spotifyLikedCache.value(key, -1);
}

void Backend::rememberSpotifyLiked(const QString &key, int liked)
{
    if (key.isEmpty() || liked < 0 || liked > 1) {
        return;
    }
    // Bound memory use over a long session; the cache only bridges the first Spotify round trip.
    if (m_spotifyLikedCache.size() >= 500 && !m_spotifyLikedCache.contains(key)) {
        m_spotifyLikedCache.clear();
    }
    m_spotifyLikedCache.insert(key, liked);
}

int Backend::requestSpotifyLike(const QString &playerName, const QString &title, const QString &artist, int desired)
{
    if (m_spotifyBusy || m_spotifyNeedsSignIn || desired < -1 || desired > 1) {
        return 0;
    }
    const int requestId = ++m_spotifyRequest;
    // Keep the last confirmed state visible while a write is pending.
    m_spotifyLiked = desired < 0 ? -1 : 1 - desired;
    m_spotifyBusy = true;
    m_spotifyStatus.clear();
    Q_EMIT spotifyStatusChanged();

    // Read the track from the player shown in this tooltip, not whichever Spotify owns the default name.
    static const QRegularExpression playerPattern(QStringLiteral("^spotify(?:\\.[A-Za-z0-9_]+)*$"));
    const auto service = QStringLiteral("org.mpris.MediaPlayer2.")
        + (playerPattern.match(playerName).hasMatch() ? playerName : QStringLiteral("spotify"));
    auto request = QDBusMessage::createMethodCall(service,
                                                  QStringLiteral("/org/mpris/MediaPlayer2"),
                                                  QStringLiteral("org.freedesktop.DBus.Properties"),
                                                  QStringLiteral("Get"));
    request << QStringLiteral("org.mpris.MediaPlayer2.Player") << QStringLiteral("Metadata");
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(request, 3000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, title, artist, desired](QDBusPendingCallWatcher *watcher) {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            finishSpotifyRequest(-1, i18n("Could not read the current Spotify track"));
            return;
        }

        const auto metadata = qdbus_cast<QVariantMap>(reply.value().variant());
        auto artists = metadata.value(QStringLiteral("xesam:artist")).toStringList();
        if (artists.isEmpty()) {
            artists = metadata.value(QStringLiteral("xesam:albumArtist")).toStringList();
        }
        if (metadata.value(QStringLiteral("xesam:title")).toString() != title || artists.join(QStringLiteral(", ")) != artist) {
            finishSpotifyRequest(-1, i18n("The track changed. Check Liked Songs again."));
            return;
        }

        static const QRegularExpression trackPattern(QStringLiteral(
            "^(?:spotify:track:|/com/spotify/track/|https://open\\.spotify\\.com/track/)([A-Za-z0-9]{22})(?:\\?[^#]*)?$"));
        auto match = trackPattern.match(metadata.value(QStringLiteral("xesam:url")).toString());
        if (!match.hasMatch()) {
            const auto id = metadata.value(QStringLiteral("mpris:trackid"));
            const auto path = id.value<QDBusObjectPath>().path();
            match = trackPattern.match(path.isEmpty() ? id.toString() : path);
        }
        if (!match.hasMatch()) {
            finishSpotifyRequest(-1, i18n("This item has no Spotify track ID"));
            return;
        }

        const auto action = desired < 0 ? QStringLiteral("status") : (desired == 1 ? QStringLiteral("save") : QStringLiteral("remove"));
        runSpotifyHelper({action, QStringLiteral("spotify:track:") + match.captured(1)});
    });
    return requestId;
}

void Backend::signInToSpotify()
{
    if (m_spotifyBusy || !m_spotifyNeedsSignIn) {
        return;
    }

    m_spotifyBusy = true;
    m_spotifyStatus = i18n("Finish signing in to Spotify in your browser.");
    Q_EMIT spotifyStatusChanged();
    runSpotifyHelper({QStringLiteral("reconnect-panel")}, true);
}

void Backend::runSpotifyHelper(const QStringList &arguments, bool signingIn)
{
    const auto helper = QStandardPaths::locate(QStandardPaths::GenericDataLocation, QStringLiteral("plasma-spotify-hover/spotify-library.py"));
    if (helper.isEmpty()) {
        finishSpotifyRequest(-1, i18n("Install the Spotify library helper first"));
        return;
    }

    auto process = new QProcess(this);
    auto timeout = new QTimer(process);
    timeout->setSingleShot(true);
    connect(timeout, &QTimer::timeout, process, &QProcess::kill);
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            finishSpotifyRequest(-1, i18n("Could not start the Spotify library helper"));
            process->deleteLater();
        }
    });
    connect(process, &QProcess::finished, this, [this, process, signingIn](int code, QProcess::ExitStatus status) {
        const auto detail = QString::fromUtf8(process->readAllStandardError()).trimmed().left(180);
        const auto result = process->readAllStandardOutput().trimmed();
        const bool success = status == QProcess::NormalExit && code == 0;
        if (signingIn && success) {
            m_spotifyNeedsSignIn = false;
            finishSpotifyRequest(-1);
            Q_EMIT spotifySignedIn();
        } else if (!signingIn && status == QProcess::NormalExit && code == 3) {
            m_spotifyNeedsSignIn = true;
            finishSpotifyRequest(-1, i18n("Sign in to Spotify again."));
        } else if (success && (result == "0" || result == "1")) {
            finishSpotifyRequest(result == "1" ? 1 : 0);
        } else {
            const auto fallback = signingIn ? i18n("Could not finish Spotify sign-in") : i18n("Could not update Spotify Liked Songs");
            finishSpotifyRequest(-1, detail.isEmpty() ? fallback : detail);
        }
        process->deleteLater();
    });
    auto command = arguments;
    command.prepend(helper);
    process->start(QStringLiteral("python3"), command);
    timeout->start(signingIn ? 200000 : 20000);
}

void Backend::finishSpotifyRequest(int liked, const QString &message)
{
    m_spotifyBusy = false;
    m_spotifyLiked = liked;
    m_spotifyStatus = message;
    Q_EMIT spotifyStatusChanged();
}
