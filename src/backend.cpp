#include "backend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>

#include <algorithm>

namespace {

// In the order they run along the bar. The tray's drawer is apart from them.
const QStringList sections{"left", "centerBegin", "center", "centerEnd", "right"};

QString entryId(const QJsonValue &entry) {
    return entry.isObject() ? entry.toObject().value("id").toString() : entry.toString();
}

QJsonObject readObject(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// What a failed command has to say, without git's progress and the names of
// the scripts.
QString reason(const QString &output) {
    static const QRegularExpression said("^(?:omarchy-[a-z-]+|fatal|error): (.+)$", QRegularExpression::MultilineOption);
    QStringList lines;
    for (auto it = said.globalMatch(output); it.hasNext();)
        lines << it.next().captured(1);
    return lines.isEmpty() ? output.trimmed().section('\n', -1) : lines.join('\n');
}

QString toJson(const QJsonValue &value) {
    // QJsonDocument only writes arrays and objects, so unwrap an array of one.
    const QByteArray json = QJsonDocument(QJsonArray{value}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(json.mid(1, json.size() - 2));
}

// The options of a setting as {value, label}, whether the manifest lists plain
// words or objects.
QVariantList options(const QJsonArray &list) {
    QVariantList result;
    for (const QJsonValue &option : list) {
        const QJsonObject object = option.toObject();
        const QString value = option.isObject() ? object.value("value").toString() : option.toString();
        result << QVariantMap{{"value", value}, {"label", object.value("label").toString(value)}};
    }
    return result;
}

QVariantList settings(const QJsonArray &schema, const QJsonObject &entry, const QJsonObject &defaults) {
    static const QStringList known{"integer", "boolean", "enum", "string", "path", "multiselect"};
    QVariantList result;
    for (const QJsonValue &item : schema) {
        QVariantMap setting = item.toObject().toVariantMap();
        const QString key = setting.value("key").toString();
        if (key.isEmpty() || !known.contains(setting.value("type").toString()))
            continue;
        setting["options"] = options(item.toObject().value("options").toArray());
        const QJsonValue fallback = item.toObject().value("defaultValue");
        setting["value"] = (entry.contains(key) ? entry.value(key)
                            : fallback.isUndefined() ? defaults.value(key) : fallback).toVariant();
        if (setting.value("label").toString().isEmpty())
            setting["label"] = key;
        result << setting;
    }
    return result;
}

} // namespace

Backend::Backend(const QString &configDirectory,
                 const QString &stateDirectory,
                 QObject *parent)
    : QObject(parent),
      m_configDirectory(!configDirectory.isEmpty() ? configDirectory
                        : QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/omarchy") {
    const QString state = !stateDirectory.isEmpty() ? stateDirectory
        : QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + "/omarchy-addons";
    m_stateFile = state + "/removed-entries.json";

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
    // Reading halfway through would show a state that is about to change. The
    // last command reads the plugins again.
    if (m_running)
        return;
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
        if (m_stale) {
            m_stale = false;
            emit busyChanged();
        }
    };
    start({"omarchy-plugin-catalog"}, [this, finish](bool ok, const QByteArray &catalog, const QString &error) {
        if (!ok)
            return finish(error.isEmpty() ? tr("The plugins could not be read.") : error);
        start({"omarchy-plugin-list", "--json"}, [this, finish, catalog](bool ok, const QByteArray &states, const QString &) {
            if (!ok)
                return finish(tr("The Omarchy shell is not answering."));
            if (m_running)
                return finish({});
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
        plugin["settings"] = settings(barWidget.value("schema").toArray(), place.entry, barWidget.value("defaults").toObject());
        QString source;
        if (installed && QFileInfo(folder + "/.git").isDir())
            source = QSettings(folder + "/.git/config", QSettings::IniFormat).value("remote \"origin\"/url").toString();
        plugin["source"] = source;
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

QVariantMap Backend::plugin(const QString &id) const {
    for (const QVariant &plugin : m_plugins)
        if (plugin.toMap().value("id") == id)
            return plugin.toMap();
    return {};
}

// Show a change at once. Reading the plugins afterwards corrects it if the
// command failed.
void Backend::patch(const QString &id, const QVariantMap &values) {
    for (QVariant &plugin : m_plugins) {
        QVariantMap map = plugin.toMap();
        if (map.value("id") != id)
            continue;
        map.insert(values);
        plugin = map;
        emit pluginsChanged();
        return;
    }
}

int Backend::sectionLength(const QString &section) const {
    return readConfig().value("bar").toObject().value("layout").toObject().value(section).toArray().size();
}

// Run commands one after another, since each changes the same file. A failure
// drops the rest of its batch.
void Backend::enqueue(const QList<QStringList> &commands, const std::function<void()> &finished) {
    for (int i = 0; i < commands.size(); ++i)
        m_jobs.enqueue({commands[i], finished, i == commands.size() - 1});
    if (!m_running) {
        setError({});
        m_running = true;
        m_keepRunning = std::make_unique<QEventLoopLocker>();
        emit busyChanged();
        runNext();
    }
}

void Backend::runNext() {
    if (m_jobs.isEmpty()) {
        m_running = false;
        m_keepRunning.reset();
        m_stale = true;
        refresh();
        return;
    }
    const Job job = m_jobs.dequeue();
    start(job.command, [this, job](bool ok, const QByteArray &output, const QString &error) {
        if (!ok) {
            const QString text = reason(error.isEmpty() ? QString::fromUtf8(output) : error);
            setError(text.isEmpty() ? tr("The change could not be made.") : text);
            for (bool last = job.last; !last && !m_jobs.isEmpty();)
                last = m_jobs.dequeue().last;
        } else if (job.last && job.finished) {
            job.finished();
        }
        runNext();
    });
}

void Backend::setEnabled(const QString &id, bool enabled) {
    const QVariantMap current = plugin(id);
    if (current.isEmpty() || current.value("enabled").toBool() == enabled)
        return;

    QJsonObject saved = readObject(m_stateFile);
    if (!enabled) {
        if (current.value("widget").toBool()) {
            saved[id] = QJsonObject{{"section", current.value("section").toString()},
                                    {"index", current.value("index").toInt()},
                                    {"entry", QJsonObject::fromVariantMap(current.value("entry").toMap())}};
            QDir().mkpath(QFileInfo(m_stateFile).path());
            QSaveFile file(m_stateFile);
            file.setDirectWriteFallback(false);
            const QByteArray json = QJsonDocument(saved).toJson();
            if (!file.open(QIODevice::WriteOnly) || file.write(json) != json.size() || !file.commit())
                return setError(tr("The settings of %1 could not be saved, so it was left on.").arg(current.value("name").toString()));
        }
        patch(id, {{"enabled", false}});
        return enqueue({{"omarchy-plugin-disable", id}});
    }

    QStringList enable{"omarchy-plugin-enable", id};
    QList<QStringList> commands;
    const QJsonObject before = saved.value(id).toObject();
    if (const QString section = before.value("section").toString(); !section.isEmpty()) {
        const int index = std::min(before.value("index").toInt(), sectionLength(section));
        enable << "--section" << section << "--index" << QString::number(index);
    }
    commands << enable;
    const QJsonObject entry = before.value("entry").toObject();
    for (auto it = entry.begin(); it != entry.end(); ++it)
        if (it.key() != "id")
            commands << QStringList{"omarchy-bar", "set", id, it.key(), toJson(it.value()), "--json"};
    patch(id, {{"enabled", true}});
    enqueue(commands);
}

void Backend::moveTo(const QString &id, const QString &section) {
    const QVariantMap current = plugin(id);
    // A place is counted from what was read, so wait for the last move to land.
    if (busy() || !current.value("enabled").toBool() || current.value("section") == section)
        return;
    QStringList command{"omarchy-bar", "move", id, "--section", section};
    // Start on the side nearest the clock.
    if (section == "centerEnd" || section == "right")
        command << "--index" << "0";
    enqueue({command});
}

void Backend::nudge(const QString &id, int step) {
    const QVariantMap current = plugin(id);
    QString section = current.value("section").toString();
    if (busy() || section.isEmpty() || (step != 1 && step != -1))
        return;
    int index = current.value("index").toInt() + step;
    if (index < 0 || index >= sectionLength(section)) {
        const int next = sections.indexOf(section) + step;
        if (!sections.contains(section) || next < 0 || next >= sections.size())
            return;
        section = sections[next];
        index = step > 0 ? 0 : sectionLength(section);
    }
    enqueue({{"omarchy-bar", "move", id, "--section", section, "--index", QString::number(index)}});
}

void Backend::setSetting(const QString &id, const QString &key, const QVariant &value) {
    const QVariantMap current = plugin(id);
    if (!current.value("enabled").toBool())
        return;
    QVariantList settings = current.value("settings").toList();
    const auto setting = std::find_if(settings.begin(), settings.end(),
                                      [&](const QVariant &one) { return one.toMap().value("key") == key; });
    if (setting == settings.end() || setting->toMap().value("value") == value)
        return;
    QVariantMap changed = setting->toMap();
    changed["value"] = value;
    *setting = changed;
    QVariantMap entry = current.value("entry").toMap();
    entry[key] = value;
    patch(id, {{"settings", settings}, {"entry", entry}});
    enqueue({{"omarchy-bar", "set", id, key, toJson(QJsonValue::fromVariant(value)), "--json"}});
}

void Backend::add(const QString &source) {
    QString from = source.trimmed();
    if (from.startsWith("file://"))
        from = from.mid(7);
    if (from == "~" || from.startsWith("~/"))
        from = QDir::homePath() + from.mid(1);
    if (from.isEmpty())
        return;

    const auto finished = [this] { emit added(); };
    if (!from.startsWith('/'))
        return enqueue({{"omarchy-plugin-add", from, "--yes"}}, finished);

    const QFileInfo folder(from);
    if (!folder.isDir())
        return setError(tr("There is no folder at %1.").arg(from));
    const QString id = readObject(from + "/manifest.json").value("id").toString();
    if (!plugin(id).isEmpty() || (!id.isEmpty() && QFileInfo::exists(m_configDirectory + "/plugins/" + id)))
        return setError(tr("%1 is already installed.").arg(id));
    // The check refuses an id that could leave the plugin folder, and links.
    enqueue({{"omarchy-plugin-validate", from},
             {"mkdir", "-p", m_configDirectory + "/plugins"},
             {"cp", "-rT", "--", from, m_configDirectory + "/plugins/" + id},
             {"omarchy-shell", "shell", "rescanPlugins"}},
            finished);
}

void Backend::update(const QString &id) {
    const QVariantMap current = plugin(id);
    // The command takes the folder's name, which can differ from the id.
    if (!current.value("source").toString().isEmpty())
        enqueue({{"omarchy-plugin-update", QFileInfo(current.value("folder").toString()).fileName(), "--yes"}});
}

void Backend::remove(const QString &id) {
    const QVariantMap current = plugin(id);
    if (current.value("installed").toBool())
        enqueue({{"omarchy-plugin-remove", QFileInfo(current.value("folder").toString()).fileName(), "--yes"}});
}
