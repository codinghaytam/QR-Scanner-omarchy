#pragma once

#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

#include <functional>

// The plugins of the Omarchy shell. Omarchy's own commands do the work, so the
// app and the command line always agree.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList plugins READ plugins NOTIFY pluginsChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY pluginsChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    // Tests pass temp directories in place of the user's Omarchy settings.
    explicit Backend(const QString &configDirectory = {},
                     QObject *parent = nullptr);

    QVariantList plugins() const { return m_plugins; }
    bool loaded() const { return m_loaded; }
    QString error() const { return m_error; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void clearError() { setError({}); }

    static QVariantList describe(const QJsonArray &catalog, const QJsonArray &states, const QJsonObject &config,
                                 const QString &pluginDirectory);

signals:
    void pluginsChanged();
    void errorChanged();

private:
    using Done = std::function<void(bool ok, const QByteArray &output, const QString &error)>;
    void start(const QStringList &command, const Done &done);
    void setError(const QString &error);
    void watch();
    QJsonObject readConfig() const;

    QString m_configDirectory;
    QVariantList m_plugins;
    bool m_loaded = false;
    bool m_refreshing = false;
    bool m_refreshAgain = false;
    bool m_readFailed = false;
    QString m_error;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
