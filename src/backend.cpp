#include "backend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QProcess>
#include <QStandardPaths>

#include <algorithm>

namespace {

QString entryId(const QJsonValue &entry) {
    return entry.isObject() ? entry.toObject().value("id").toString() : entry.toString();
}

QJsonObject readObject(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

} // namespace

Backend::Backend(const QString &configDirectory,
                 QObject *parent)
    : QObject(parent),
      m_configDirectory(!configDirectory.isEmpty() ? configDirectory
                        : QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/omarchy") {
    // One change to the bar rewrites its file several times.
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(150);
    connect(&m_debounce, &QTimer::timeout, this, &Backend::refresh);
    const auto changed = [this] { m_debounce.start(); };
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, changed);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, changed);
    refresh();
}

void Backend::watch() {
    // Saving replaces the file, which ends the watch on the old one.
    for (const QString &path : {m_configDirectory, m_configDirectory + "/plugins", m_configDirectory + "/shell.json"})
        if (QFileInfo::exists(path) && !m_watcher.files().contains(path) && !m_watcher.directories().contains(path))
            m_watcher.addPath(path);
}

QJsonObject Backend::readConfig() const {
    return readObject(m_configDirectory + "/shell.json");
}

void Backend::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

void Backend::start(const QStringList &command, const Done &done) {
    auto *process = new QProcess(this);
    process->setStandardInputFile(QProcess::nullDevice());
    connect(process, &QProcess::errorOccurred, this, [this, process, done, command](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        process->deleteLater();
        done(false, {}, tr("%1 was not found. This app needs Omarchy 4.").arg(command.first()));
    });
    connect(process, &QProcess::finished, this, [process, done](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        const QString error = QString::fromUtf8(process->readAllStandardError()).trimmed();
        done(status == QProcess::NormalExit && code == 0, process->readAllStandardOutput(), error);
    });
    process->start(command.first(), command.mid(1));
}

void Backend::refresh() {
    if (m_refreshing) {
        m_refreshAgain = true;
        return;
    }
    m_refreshing = true;
    watch();

    const auto finish = [this](const QString &error) {
        m_refreshing = false;
        if (!error.isEmpty() || m_readFailed)
            setError(error);
        m_readFailed = !error.isEmpty();
        if (m_refreshAgain) {
            m_refreshAgain = false;
            refresh();
            return;
        }
    };
    start({"omarchy-plugin-catalog"}, [this, finish](bool ok, const QByteArray &catalog, const QString &error) {
        if (!ok)
            return finish(error.isEmpty() ? tr("The plugins could not be read.") : error);
        start({"omarchy-plugin-list", "--json"}, [this, finish, catalog](bool ok, const QByteArray &states, const QString &) {
            if (!ok)
                return finish(tr("The Omarchy shell is not answering."));
            const QVariantList plugins = describe(QJsonDocument::fromJson(catalog).array(),
                                                  QJsonDocument::fromJson(states).array(), readConfig(),
                                                  m_configDirectory + "/plugins");
            if (!m_loaded || plugins != m_plugins) {
                m_loaded = true;
                m_plugins = plugins;
                emit pluginsChanged();
            }
            finish({});
        });
    });
}

QVariantList Backend::describe(const QJsonArray &catalog, const QJsonArray &states, const QJsonObject &config,
                               const QString &pluginDirectory) {
    QHash<QString, QJsonObject> stateOf;
    for (const QJsonValue &state : states)
        stateOf[state.toObject().value("id").toString()] = state.toObject();

    struct Place {
        QString section;
        int index = -1;
        QJsonObject entry;
    };
    QHash<QString, Place> placeOf;
    const QJsonObject layout = config.value("bar").toObject().value("layout").toObject();
    for (auto it = layout.begin(); it != layout.end(); ++it) {
        const QJsonArray entries = it.value().toArray();
        for (int i = 0; i < entries.size(); ++i)
            if (const QString id = entryId(entries[i]); !placeOf.contains(id))
                placeOf[id] = {it.key(), i, entries[i].toObject()};
    }

    QVariantList result;
    for (const QJsonValue &value : catalog) {
        const QJsonObject item = value.toObject();
        const QString id = item.value("id").toString();
        const QJsonArray kinds = item.value("kinds").toArray();
        const bool widget = kinds.contains("bar-widget");
        const bool builtIn = item.value("firstParty").toBool();
        // Omarchy's own services, such as the lock screen, are parts of the
        // desktop rather than add-ons, so only its bar widgets are listed.
        if (id.isEmpty() || (builtIn && !widget))
            continue;

        const Place place = placeOf.value(id);
        const QJsonObject barWidget = item.value("barWidget").toObject();
        const QString folder = item.value("sourceDir").toString();
        const bool installed = !builtIn && QFileInfo(folder).absolutePath() == QFileInfo(pluginDirectory).absoluteFilePath();
        QVariantMap plugin{
            {"id", id},
            {"name", item.value("name").toString(id)},
            {"description", item.value("description").toString()},
            {"builtIn", builtIn},
            {"widget", widget},
            {"enabled", widget ? place.index >= 0 : stateOf.value(id).value("enabled").toBool()},
            {"canDisable", stateOf.value(id).value("canDisable").toBool(true)},
            {"section", place.section},
            {"index", place.index},
            {"entry", place.entry.toVariantMap()},
            {"folder", folder},
            {"installed", installed},
        };
        result << plugin;
    }
    std::sort(result.begin(), result.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap left = a.toMap(), right = b.toMap();
        if (left["builtIn"] != right["builtIn"])
            return right["builtIn"].toBool();
        return left["name"].toString().localeAwareCompare(right["name"].toString()) < 0;
    });
    return result;
}
