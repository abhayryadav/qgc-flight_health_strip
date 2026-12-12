#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QLoggingCategory>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <array>

#include "FactGroup.h"

Q_DECLARE_LOGGING_CATEGORY(FlightHealthLog)

class Vehicle;

/// Suppresses duplicate health alerts for one metric.
///
/// An alert fires only when the metric becomes strictly worse than the level that was last alerted.
/// The latched level is lowered only after the metric has stayed better for RecoveryHoldMs, so a
/// value flapping around a threshold does not re-raise the same alert.
class FlightHealthAlertLatch
{
public:
    static constexpr qint64 RecoveryHoldMs = 5000;

    /// @param level  current level as a FlightHealthFactGroup::Level value
    /// @return true if a new alert must be raised for @p level
    [[nodiscard]] bool update(int level, qint64 nowMs);

    [[nodiscard]] int alertedLevel() const { return _alertedLevel; }

    void reset();

private:
    int _alertedLevel = 1;  ///< FlightHealthFactGroup::Ok
    qint64 _betterSinceMs = -1;
};

/// Computes OK / Warning / Critical health for battery, GPS and telemetry link of one vehicle from
/// its existing Facts (batteries, gps, VehicleLinkManager) and raises de-duplicated alerts when
/// health gets worse. Thresholds come from FlyViewSettings so they are user-configurable.
class FlightHealthFactGroup : public FactGroup
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
    Q_PROPERTY(Fact* batteryStatus READ batteryStatus CONSTANT)
    Q_PROPERTY(Fact* gpsStatus READ gpsStatus CONSTANT)
    Q_PROPERTY(Fact* linkStatus READ linkStatus CONSTANT)
    Q_PROPERTY(Fact* overallStatus READ overallStatus CONSTANT)
    Q_PROPERTY(Fact* batteryPercent READ batteryPercent CONSTANT)
    Q_PROPERTY(Fact* gpsSatellites READ gpsSatellites CONSTANT)
    Q_PROPERTY(Fact* linkLossPercent READ linkLossPercent CONSTANT)
    /// Active alerts, most severe first: list of { metric, level, message }
    Q_PROPERTY(QVariantList activeAlerts READ activeAlerts NOTIFY activeAlertsChanged)

public:
    explicit FlightHealthFactGroup(Vehicle* vehicle, QObject* parent = nullptr);

    /// Ordered so that a larger value is worse; Unknown means no telemetry yet.
    enum Level
    {
        Unknown = 0,
        Ok = 1,
        Warning = 2,
        Critical = 3,
    };
    Q_ENUM(Level)

    enum Metric
    {
        Battery = 0,
        Gps = 1,
        Link = 2,
    };
    Q_ENUM(Metric)

    struct Thresholds
    {
        double batteryWarningPercent = 30.0;   ///< Warning at or below
        double batteryCriticalPercent = 15.0;  ///< Critical at or below
        int gpsWarningSatellites = 8;          ///< Warning below
        int gpsCriticalSatellites = 5;         ///< Critical below
        double linkWarningLossPercent = 10.0;  ///< Warning at or above
        int linkWarningSilenceMs = 2000;       ///< Warning when no message for longer than this
    };

    static Level evaluateBattery(double percent, int chargeState, const Thresholds& thresholds);
    static Level evaluateGps(bool telemetryAvailable, int satellites, int fixType, const Thresholds& thresholds);
    static Level evaluateLink(bool heardFrom, bool communicationLost, qint64 silenceMs, double lossPercent,
                              const Thresholds& thresholds);

    static constexpr int EvaluateIntervalMs = 500;
    static constexpr int StartupGraceMs = 10000;         ///< No alerts while initial telemetry settles
    static constexpr int TestStartupGraceMs = 500;
    static constexpr int WarningAlertDisplayMs = 10000;  ///< Critical alerts stay until dismissed or recovered
    static constexpr int LossWindowSamples = 10;         ///< EvaluateIntervalMs * 10 = 5 s loss window
    static constexpr int LossWindowMinMessages = 10;

    Fact* batteryStatus() { return &_batteryStatusFact; }

    Fact* gpsStatus() { return &_gpsStatusFact; }

    Fact* linkStatus() { return &_linkStatusFact; }

    Fact* overallStatus() { return &_overallStatusFact; }

    Fact* batteryPercent() { return &_batteryPercentFact; }

    Fact* gpsSatellites() { return &_gpsSatellitesFact; }

    Fact* linkLossPercent() { return &_linkLossPercentFact; }

    QVariantList activeAlerts() const;

    /// Hides the banner for @p metric. The alert is not raised again unless the metric gets worse.
    Q_INVOKABLE void dismissAlert(int metric);

    // Overrides from FactGroup
    void handleMessage(Vehicle* vehicle, const mavlink_message_t& message) final;

signals:
    void activeAlertsChanged();
    /// Emitted once per health degradation (never for duplicates).
    void healthAlert(int metric, int level, const QString& message);

private slots:
    void _evaluate();

private:
    struct ActiveAlert
    {
        int level = Unknown;
        QString message;
        qint64 raisedMs = 0;
    };

    struct LossSample
    {
        quint64 received = 0;
        quint64 lost = 0;
    };

    Thresholds _readThresholds() const;
    Level _evaluateBatteries(const Thresholds& thresholds);
    Level _evaluateGpsFacts(const Thresholds& thresholds);
    double _updateLossPercent();
    QString _alertMessage(int metric, int level) const;
    void _updateMetric(int metric, Level level, qint64 nowMs);
    static void _setFactValue(Fact& fact, const QVariant& value);

    Vehicle* _vehicle = nullptr;
    QTimer _evaluateTimer;
    QTimer _graceTimer;
    QElapsedTimer _clock;
    qint64 _lastMessageMs = -1;
    qint64 _silenceMs = 0;
    double _lossPercent = 0.0;
    bool _silenceWarning = false;
    bool _alertsEnabled = false;
    QList<LossSample> _lossSamples;

    std::array<FlightHealthAlertLatch, 3> _latches;
    std::array<ActiveAlert, 3> _activeAlerts;

    Fact _batteryStatusFact = Fact(0, QStringLiteral("batteryStatus"), FactMetaData::valueTypeUint8);
    Fact _gpsStatusFact = Fact(0, QStringLiteral("gpsStatus"), FactMetaData::valueTypeUint8);
    Fact _linkStatusFact = Fact(0, QStringLiteral("linkStatus"), FactMetaData::valueTypeUint8);
    Fact _overallStatusFact = Fact(0, QStringLiteral("overallStatus"), FactMetaData::valueTypeUint8);
    Fact _batteryPercentFact = Fact(0, QStringLiteral("batteryPercent"), FactMetaData::valueTypeDouble);
    Fact _gpsSatellitesFact = Fact(0, QStringLiteral("gpsSatellites"), FactMetaData::valueTypeUint32);
    Fact _linkLossPercentFact = Fact(0, QStringLiteral("linkLossPercent"), FactMetaData::valueTypeDouble);
};
