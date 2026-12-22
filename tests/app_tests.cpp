#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

QVariantMap named(const QVariantList &plugins, const QString &id) {
    for (const QVariant &plugin : plugins)
        if (plugin.toMap().value("id") == id)
            return plugin.toMap();
    return {};
}

// A desktop with two plugins of the user's, one from Omarchy, and Omarchy
// commands that answer from files and log how they were called.
struct Desktop {
    QTemporaryDir dir;
    QByteArray path = qgetenv("PATH");

    Desktop() {
        QDir(dir.path()).mkpath("bin");
        QDir(dir.path()).mkpath("omarchy/plugins/me.notes");
        QDir(dir.path()).mkpath("omarchy/plugins/me.timer/.git");
        write(file("omarchy/plugins/me.timer/.git/config"),
              "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = https://example.com/timer.git\n");
        const QByteArray plugins = file("omarchy/plugins").toUtf8();
        write(file("catalog.json"), R"([
            {"id": "omarchy.clock", "name": "Clock", "kinds": ["bar-widget"], "firstParty": true, "sourceDir": "/usr/clock"},
            {"id": "omarchy.lock", "name": "Lock", "kinds": ["service"], "firstParty": true, "sourceDir": "/usr/lock"},
            {"id": "me.timer", "name": "Timer", "kinds": ["service"], "firstParty": false, "sourceDir": ")" + plugins + R"(/me.timer"},
            {"id": "me.notes", "name": "Notes", "description": "Jot things down", "kinds": ["bar-widget"], "firstParty": false,
             "sourceDir": ")" + plugins + R"(/me.notes", "barWidget": {"defaults": {"size": 3}, "schema": [
                {"key": "size", "type": "integer", "label": "Size", "min": 1, "max": 9},
                {"key": "color", "type": "enum", "label": "Color", "options": ["red", {"value": "blue", "label": "Deep blue"}], "defaultValue": "red"},
                {"key": "title", "type": "string"},
                {"key": "odd", "type": "hologram"}]}}])");
        write(file("states.json"), R"([{"id": "me.timer", "enabled": true, "canDisable": true},
                                       {"id": "omarchy.clock", "enabled": true, "canDisable": true}])");
        layout(R"({"left": [], "center": ["omarchy.clock"], "right": [{"id": "x"}, {"id": "me.notes", "color": "blue"}]})");
        command("omarchy-plugin-catalog", "cat " + file("catalog.json").toUtf8());
        command("omarchy-plugin-list", "cat " + file("states.json").toUtf8());
        for (const char *name : {"omarchy-plugin-enable", "omarchy-plugin-disable", "omarchy-bar"})
            command(name, log());
        for (const char *name : {"omarchy-plugin-add", "omarchy-plugin-update", "omarchy-plugin-remove",
                                 "omarchy-plugin-validate", "omarchy-shell"})
            command(name, log());
        qputenv("PATH", file("bin").toUtf8() + ":" + path);
    }
    ~Desktop() { qputenv("PATH", path); }

    QString file(const QString &name) const { return dir.path() + "/" + name; }
    void layout(const QByteArray &json) { write(file("omarchy/shell.json"), R"({"bar": {"layout": )" + json + "}}"); }
    void command(const QString &name, const QByteArray &body) {
        const QString script = file("bin/" + name);
        write(script, "#!/bin/bash\n" + body + "\n");
        QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    }
    QByteArray log() const { return "echo \"${0##*/} $*\" >> " + file("calls").toUtf8(); }
    QStringList calls() const {
        QFile calls(file("calls"));
        return calls.open(QIODevice::ReadOnly)
            ? QString::fromUtf8(calls.readAll()).split('\n', Qt::SkipEmptyParts) : QStringList();
    }
};

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class AppTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Basic"); }

    void listsPluginsAndWhereTheyAre() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"));
        QTRY_VERIFY(backend.loaded());
        QCOMPARE(backend.error(), QString());

        // The user's own come first, by name, and Omarchy's services are left out.
        QStringList ids;
        for (const QVariant &plugin : backend.plugins())
            ids << plugin.toMap().value("id").toString();
        QCOMPARE(ids, QStringList({"me.notes", "me.timer", "omarchy.clock"}));

        const QVariantMap notes = named(backend.plugins(), "me.notes");
        QCOMPARE(notes["section"].toString(), QString("right"));
        QCOMPARE(notes["index"].toInt(), 1);
        QVERIFY(notes["enabled"].toBool() && notes["installed"].toBool());
        // A service has no place on the bar, and Omarchy's can't be removed.
        QVERIFY(named(backend.plugins(), "me.timer")["enabled"].toBool());
        QVERIFY(!named(backend.plugins(), "omarchy.clock")["installed"].toBool());
    }

    void followsChangesMadeElsewhere() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"));
        QTRY_VERIFY(backend.loaded());
        for (const char *section : {"left", "right", "left"}) {
            desktop.layout("{\"" + QByteArray(section) + "\": [{\"id\": \"me.notes\"}]}");
            QTRY_COMPARE(named(backend.plugins(), "me.notes")["section"].toString(), QString(section));
        }
        desktop.layout("{}");
        QTRY_VERIFY(!named(backend.plugins(), "me.notes")["enabled"].toBool());
    }

    void saysWhenTheShellIsNotAnswering() {
        Desktop desktop;
        desktop.command("omarchy-plugin-list", "exit 1");
        Backend backend(desktop.file("omarchy"));
        QTRY_COMPARE(backend.error(), QString("The Omarchy shell is not answering."));
        desktop.command("omarchy-plugin-list", "cat " + desktop.file("states.json").toUtf8());
        backend.refresh();
        QTRY_VERIFY(backend.loaded());
        QTRY_COMPARE(backend.error(), QString());
    }

    void turnsAPluginBackOnWhereItWas() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());

        backend.setEnabled("me.notes", false);
        QVERIFY(!named(backend.plugins(), "me.notes")["enabled"].toBool());
        desktop.layout(R"({"right": [{"id": "x"}, {"id": "y"}]})");
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls(), QStringList{"omarchy-plugin-disable me.notes"});

        // A new window still knows the place and the settings.
        Backend later(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(later.loaded());
        later.setEnabled("me.notes", true);
        QTRY_VERIFY(!later.busy());
        QCOMPARE(desktop.calls().mid(1), QStringList({"omarchy-plugin-enable me.notes --section right --index 1",
                                                      "omarchy-bar set me.notes color \"blue\" --json"}));
    }

    void leavesAPluginOnWhenItsSettingsCannotBeKept() {
        Desktop desktop;
        QVERIFY(write(desktop.file("state"), "a file where the folder should be"));
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        backend.setEnabled("me.notes", false);
        QVERIFY(!backend.error().isEmpty());
        QVERIFY(!backend.busy());
        QVERIFY(named(backend.plugins(), "me.notes")["enabled"].toBool());
    }

    void movesAlongTheBar() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        const auto after = [&](const std::function<void()> &change) {
            QFile::remove(desktop.file("calls"));
            change();
            [&] { QTRY_VERIFY(!backend.busy()); }();
            return desktop.calls().join('|');
        };
        QCOMPARE(after([&] { backend.nudge("me.notes", -1); }), QString("omarchy-bar move me.notes --section right --index 0"));
        // Nothing comes after the last section.
        QCOMPARE(after([&] { backend.nudge("me.notes", 1); }), QString());
        // Past the start of a section it goes to the end of the one before.
        QCOMPARE(after([&] { backend.nudge("omarchy.clock", -1); }),
                 QString("omarchy-bar move omarchy.clock --section centerBegin --index 0"));
        QCOMPARE(after([&] { backend.moveTo("me.notes", "left"); }), QString("omarchy-bar move me.notes --section left"));
        QCOMPARE(after([&] { backend.moveTo("me.notes", "right"); }), QString());
    }

    void showsWhyACommandFailed() {
        Desktop desktop;
        desktop.command("omarchy-plugin-disable", "echo Working; echo 'omarchy-plugin-disable: it is stuck' >&2; exit 1");
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        backend.setEnabled("me.timer", false);
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(backend.error(), QString("it is stuck"));
        // The switch goes back.
        QVERIFY(named(backend.plugins(), "me.timer")["enabled"].toBool());
    }

    void readsAndChangesSettings() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());

        // From the bar, then the setting's default, then the widget's. A type
        // the app doesn't know is left out.
        const QVariantList settings = named(backend.plugins(), "me.notes")["settings"].toList();
        QCOMPARE(settings.size(), 3);
        QCOMPARE(settings[0].toMap()["value"].toInt(), 3);
        QCOMPARE(settings[1].toMap()["value"].toString(), QString("blue"));
        QCOMPARE(settings[1].toMap()["options"].toList()[0].toMap()["label"].toString(), QString("red"));
        QCOMPARE(settings[1].toMap()["options"].toList()[1].toMap()["label"].toString(), QString("Deep blue"));
        QCOMPARE(settings[2].toMap()["label"].toString(), QString("title"));

        backend.setSetting("me.notes", "size", 3);
        QVERIFY(!backend.busy());
        backend.setSetting("me.notes", "size", 5);
        backend.setSetting("me.notes", "title", "it's \"here\"");
        backend.setSetting("me.notes", "unknown", true);
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls(), QStringList({"omarchy-bar set me.notes size 5 --json",
                                               "omarchy-bar set me.notes title \"it's \\\"here\\\"\" --json"}));
    }

    void addsAPlugin() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        QSignalSpy added(&backend, &Backend::added);

        backend.add(" https://example.com/new.git ");
        QTRY_COMPARE(added.size(), 1);
        QCOMPARE(desktop.calls(), QStringList{"omarchy-plugin-add https://example.com/new.git --yes"});

        // A folder is checked, then copied under its id.
        QVERIFY(QDir(desktop.dir.path()).mkpath("mine"));
        QVERIFY(write(desktop.file("mine/manifest.json"), R"({"id": "me.new"})"));
        backend.add(desktop.file("mine"));
        QTRY_COMPARE(added.size(), 2);
        QVERIFY(QFile::exists(desktop.file("omarchy/plugins/me.new/manifest.json")));
        backend.add(desktop.file("mine"));
        QCOMPARE(backend.error(), QString("me.new is already installed."));
        QTRY_VERIFY(!backend.busy());
    }

    void addsNothingThatFailsTheCheck() {
        Desktop desktop;
        desktop.command("omarchy-plugin-validate", "echo \"omarchy-plugin-validate: invalid plugin id\" >&2; exit 1");
        QVERIFY(QDir(desktop.dir.path()).mkpath("bad"));
        QVERIFY(write(desktop.file("bad/manifest.json"), R"({"id": "../../escaped"})"));
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        QSignalSpy added(&backend, &Backend::added);
        backend.add(desktop.file("bad"));
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(backend.error(), QString("invalid plugin id"));
        QCOMPARE(added.size(), 0);
        QVERIFY(!QFile::exists(desktop.file("escaped")));
        backend.add(desktop.file("nowhere"));
        QVERIFY(backend.error().startsWith("There is no folder at"));
    }

    void updatesAndRemovesOnlyWhatItCan() {
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));
        QTRY_VERIFY(backend.loaded());
        QCOMPARE(named(backend.plugins(), "me.timer")["source"].toString(), QString("https://example.com/timer.git"));
        backend.update("me.notes");
        backend.remove("omarchy.clock");
        QVERIFY(!backend.busy());
        backend.update("me.timer");
        backend.remove("me.notes");
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls(), QStringList({"omarchy-plugin-update me.timer --yes", "omarchy-plugin-remove me.notes --yes"}));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Desktop desktop;
        Backend backend(desktop.file("omarchy"), desktop.file("state"));

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QObject *root = window;
        const auto view = [&] { return root->property("view").toString(); };
        const auto text = [&](const char *name) {
            auto *label = item(window->contentItem(), name);
            return label ? label->property("text").toString() : QString();
        };
        const auto click = [&](const QString &name) {
            auto *target = item(window->contentItem(), name);
            QVERIFY2(target, qPrintable(name));
            QTest::mouseClick(window, Qt::LeftButton, {},
                              target->mapToScene(QPointF(target->width() / 2, target->height() / 2)).toPoint());
        };
        const auto selected = [&] { return root->property("selectedId").toString(); };

        QTRY_COMPARE(selected(), QString("me.notes"));
        QTest::keyClick(window, Qt::Key_F1);
        QCOMPARE(view(), QString("help"));
        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(view(), QString("list"));
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(selected(), QString("me.timer"));

        // Typing searches, and Escape clears it before it closes the window.
        for (const char letter : {'j', 'o', 't'})
            QTest::keyClick(window, letter);
        QCOMPARE(text("search"), QString("jot"));
        QCOMPARE(selected(), QString("me.notes"));
        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(text("search"), QString());
        QVERIFY(window->isVisible());

        QTest::keyClick(window, Qt::Key_Left, Qt::ShiftModifier);
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls(), QStringList{"omarchy-bar move me.notes --section right --index 0"});
        // The commands here change nothing, so each switch goes back by itself.
        for (int i = 0; i < 2; ++i) {
            click("switch:me.timer");
            QTRY_VERIFY(!backend.busy());
            QCOMPARE(desktop.calls().last(), QString("omarchy-plugin-disable me.timer"));
            QCOMPARE(item(window->contentItem(), "switch:me.timer")->property("checked").toBool(), true);
        }
        QCOMPARE(view(), QString("list"));
        QTest::keyClick(window, Qt::Key_Space);
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls().last(), QString("omarchy-plugin-disable me.notes"));
        QCOMPARE(text("search"), QString());

        // What is typed in a setting is saved for its plugin when going back.
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(view(), QString("details"));
        QCOMPARE(text("title"), QString("Notes"));
        auto *title = item(window->contentItem(), "setting:title");
        QVERIFY(title);
        title->forceActiveFocus();
        QTest::keyClick(window, 'q');
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(desktop.calls().last(), QString("omarchy-bar set me.notes title \"q\" --json"));
        click("row:me.timer");
        QCOMPARE(text("title"), QString("Timer"));
        QVERIFY(!item(window->contentItem(), "setting:title"));

        // Removing asks, and Escape keeps the plugin.
        const int calls = desktop.calls().size();
        QTest::keyClick(window, Qt::Key_Delete);
        QCOMPARE(view(), QString("remove"));
        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(view(), QString("details"));
        QCOMPARE(desktop.calls().size(), calls);

        QTest::keyClick(window, 'n', Qt::ControlModifier);
        QCOMPARE(view(), QString("add"));
        for (const char letter : {'g', 'q', '?'})
            QTest::keyClick(window, letter);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(view(), QString("list"));
        QCOMPARE(desktop.calls().last(), QString("omarchy-plugin-add gq? --yes"));
        QTRY_VERIFY(!backend.busy());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(AppTests)
#include "app_tests.moc"
