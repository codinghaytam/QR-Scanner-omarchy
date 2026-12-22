#pragma once

#include <QEventLoopLocker>
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QQueue>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

#include <functional>
#include <memory>

// The plugins of the Omarchy shell. Omarchy's own commands do the work, so the
// app and the command line always agree.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList plugins READ plugins NOTIFY pluginsChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY pluginsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    // Tests pass temp directories in place of the user's Omarchy settings.
    explicit Backend(const QString &configDirectory = {},
                     const QString &stateDirectory = {},
                     QObject *parent = nullptr);

    QVariantList plugins() const { return m_plugins; }
    bool loaded() const { return m_loaded; }
    bool busy() const { return m_running || m_stale; }
    QString error() const { return m_error; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void clearError() { setError({}); }
    // Turning a plugin off drops its place and settings from the bar, so they
    // are kept here and put back when it is turned on again.
    Q_INVOKABLE void setEnabled(const QString &id, bool enabled);
    Q_INVOKABLE void moveTo(const QString &id, const QString &section);
    // Move one place along the bar, into the next section at the end of one.
    Q_INVOKABLE void nudge(const QString &id, int step);
    Q_INVOKABLE void setSetting(const QString &id, const QString &key, const QVariant &value);
    // A git address, or a plugin folder on this machine.
    Q_INVOKABLE void add(const QString &source);
    Q_INVOKABLE void update(const QString &id);
    Q_INVOKABLE void remove(const QString &id);

    static QVariantList describe(const QJsonArray &catalog, const QJsonArray &states, const QJsonObject &config,
                                 const QString &pluginDirectory);

signals:
    void pluginsChanged();
    void busyChanged();
    void errorChanged();
    void added();

private:
    using Done = std::function<void(bool ok, const QByteArray &output, const QString &error)>;
    void start(const QStringList &command, const Done &done);
    void enqueue(const QList<QStringList> &commands, const std::function<void()> &finished = {});
    void runNext();
    QVariantMap plugin(const QString &id) const;
    void patch(const QString &id, const QVariantMap &values);
    int sectionLength(const QString &section) const;
    void setError(const QString &error);
    void watch();
    QJsonObject readConfig() const;

    QString m_configDirectory;
    QString m_stateFile;
    QVariantList m_plugins;
    bool m_loaded = false;
    bool m_refreshing = false;
    bool m_refreshAgain = false;
    bool m_readFailed = false;
    QString m_error;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;

    struct Job {
        QStringList command;
        std::function<void()> finished;
        bool last = false;
    };
    QQueue<Job> m_jobs;
    bool m_running = false;
    // Closing the window lets the queue finish first.
    std::unique_ptr<QEventLoopLocker> m_keepRunning;
    // The plugins haven't been read since the last command.
    bool m_stale = false;
};
