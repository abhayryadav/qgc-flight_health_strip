#include "FlightHealthFactGroup.h"

#include <algorithm>

#include "AppMessages.h"
#include "BatteryFactGroupListModel.h"
#include "FlyViewSettings.h"
#include "MAVLinkLib.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VehicleGPSFactGroup.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(FlightHealthLog, "Vehicle.FlightHealth")

bool FlightHealthAlertLatch::update(int level, qint64 nowMs)
{
    if (level == FlightHealthFactGroup::Unknown) {
        return false;
    }

    if (level > _alertedLevel) {
        _alertedLevel = level;
        _betterSinceMs = -1;
        return true;
    }

    if (level == _alertedLevel) {
        _betterSinceMs = -1;
    } else if (_betterSinceMs < 0) {
        _betterSinceMs = nowMs;
    } else if ((nowMs - _betterSinceMs) >= RecoveryHoldMs) {
        _alertedLevel = level;
        _betterSinceMs = -1;
    }

    return false;
}

void FlightHealthAlertLatch::reset()
{
    _alertedLevel = FlightHealthFactGroup::Ok;
    _betterSinceMs = -1;
}

FlightHealthFactGroup::FlightHealthFactGroup(Vehicle* vehicle, QObject* parent)
    : FactGroup(0, QStringLiteral(":/json/Vehicle/FlightHealthFact.json"), parent), _vehicle(vehicle)
{
    _addFact(&_batteryStatusFact);
    _addFact(&_gpsStatusFact);
    _addFact(&_linkStatusFact);
    _addFact(&_overallStatusFact);
    _addFact(&_batteryPercentFact);
    _addFact(&_gpsSatellitesFact);
    _addFact(&_linkLossPercentFact);

    _batteryPercentFact.setRawValue(qQNaN());
    _linkLossPercentFact.setRawValue(qQNaN());

    _clock.start();

    // Evaluation starts with the first MAVLink message (see handleMessage), so offline/planning
    // vehicles never run the timers.
    _evaluateTimer.setInterval(EvaluateIntervalMs);
    (void) connect(&_evaluateTimer, &QTimer::timeout, this, &FlightHealthFactGroup::_evaluate);

    _graceTimer.setSingleShot(true);
    _graceTimer.setInterval(QGC::runningUnitTests() ? TestStartupGraceMs : StartupGraceMs);
    (void) connect(&_graceTimer, &QTimer::timeout, this, [this]() {
        _alertsEnabled = true;
        _evaluate();
    });

    if (!_vehicle) {
        qCWarning(FlightHealthLog) << "Created without a vehicle; health will stay Unknown";
        return;
    }

    VehicleLinkManager* const linkManager = _vehicle->vehicleLinkManager();
    if (linkManager) {
        (void) connect(linkManager, &VehicleLinkManager::communicationLostChanged, this,
                       &FlightHealthFactGroup::_evaluate);
    }
}

FlightHealthFactGroup::Level FlightHealthFactGroup::evaluateBattery(double percent, int chargeState,
                                                                    const Thresholds& thresholds)
{
    Level percentLevel = Unknown;
    if (!qIsNaN(percent)) {
        if (percent <= thresholds.batteryCriticalPercent) {
            percentLevel = Critical;
        } else if (percent <= thresholds.batteryWarningPercent) {
            percentLevel = Warning;
        } else {
            percentLevel = Ok;
        }
    }

    // The autopilot's own battery failsafe state wins if it is worse than the percentage alone.
    Level chargeLevel = Unknown;
    switch (chargeState) {
        case MAV_BATTERY_CHARGE_STATE_OK:
        case MAV_BATTERY_CHARGE_STATE_CHARGING:
            chargeLevel = Ok;
            break;
        case MAV_BATTERY_CHARGE_STATE_LOW:
            chargeLevel = Warning;
            break;
        case MAV_BATTERY_CHARGE_STATE_CRITICAL:
        case MAV_BATTERY_CHARGE_STATE_EMERGENCY:
        case MAV_BATTERY_CHARGE_STATE_FAILED:
        case MAV_BATTERY_CHARGE_STATE_UNHEALTHY:
            chargeLevel = Critical;
            break;
        default:
            break;
    }

    return std::max(percentLevel, chargeLevel);
}

FlightHealthFactGroup::Level FlightHealthFactGroup::evaluateGps(bool telemetryAvailable, int satellites, int fixType,
                                                                const Thresholds& thresholds)
{
    if (!telemetryAvailable) {
        return Unknown;
    }
    if ((fixType < GPS_FIX_TYPE_3D_FIX) || (satellites < thresholds.gpsCriticalSatellites)) {
        return Critical;
    }
    if (satellites < thresholds.gpsWarningSatellites) {
        return Warning;
    }
    return Ok;
}

FlightHealthFactGroup::Level FlightHealthFactGroup::evaluateLink(bool heardFrom, bool communicationLost,
                                                                 qint64 silenceMs, double lossPercent,
                                                                 const Thresholds& thresholds)
{
    if (communicationLost) {
        return Critical;
    }
    if (!heardFrom) {
        return Unknown;
    }
    if ((silenceMs > thresholds.linkWarningSilenceMs) || (lossPercent >= thresholds.linkWarningLossPercent)) {
        return Warning;
    }
    return Ok;
}

void FlightHealthFactGroup::handleMessage(Vehicle* /*vehicle*/, const mavlink_message_t& /*message*/)
{
    _lastMessageMs = _clock.elapsed();

    if (!_evaluateTimer.isActive()) {
        _setTelemetryAvailable(true);
        _evaluateTimer.start();
        _graceTimer.start();
    }
}

FlightHealthFactGroup::Thresholds FlightHealthFactGroup::_readThresholds() const
{
    Thresholds thresholds;
    FlyViewSettings* const s = SettingsManager::instance()->flyViewSettings();
    if (!s) {
        return thresholds;
    }

    thresholds.batteryWarningPercent = s->healthBatteryWarningPercent()->rawValue().toDouble();
    thresholds.batteryCriticalPercent = s->healthBatteryCriticalPercent()->rawValue().toDouble();
    thresholds.gpsWarningSatellites = s->healthGpsWarningSatellites()->rawValue().toInt();
    thresholds.gpsCriticalSatellites = s->healthGpsCriticalSatellites()->rawValue().toInt();
    thresholds.linkWarningLossPercent = s->healthLinkWarningLossPercent()->rawValue().toDouble();
    thresholds.linkWarningSilenceMs = qRound(s->healthLinkWarningSilence()->rawValue().toDouble() * 1000.0);
    return thresholds;
}

FlightHealthFactGroup::Level FlightHealthFactGroup::_evaluateBatteries(const Thresholds& thresholds)
{
    Level worst = Unknown;
    double lowestPercent = qQNaN();

    QmlObjectListModel* const batteries = _vehicle->batteries();
    for (int i = 0; batteries && (i < batteries->count()); i++) {
        BatteryFactGroup* const battery = qobject_cast<BatteryFactGroup*>(batteries->get(i));
        if (!battery) {
            continue;
        }
        const double percent = battery->percentRemaining()->rawValue().toDouble();
        const int chargeState = battery->chargeState()->rawValue().toInt();
        worst = std::max(worst, evaluateBattery(percent, chargeState, thresholds));
        if (!qIsNaN(percent)) {
            lowestPercent = qIsNaN(lowestPercent) ? percent : std::min(lowestPercent, percent);
        }
    }

    _setFactValue(_batteryPercentFact, lowestPercent);
    return worst;
}

FlightHealthFactGroup::Level FlightHealthFactGroup::_evaluateGpsFacts(const Thresholds& thresholds)
{
    VehicleGPSFactGroup* const gps = qobject_cast<VehicleGPSFactGroup*>(_vehicle->gpsFactGroup());
    if (!gps) {
        return Unknown;
    }

    const int satellites = gps->count()->rawValue().toInt();
    const int fixType = gps->lock()->rawValue().toInt();
    if (gps->telemetryAvailable()) {
        _setFactValue(_gpsSatellitesFact, satellites);
    }
    return evaluateGps(gps->telemetryAvailable(), satellites, fixType, thresholds);
}

double FlightHealthFactGroup::_updateLossPercent()
{
    const LossSample sample{_vehicle->messagesReceived(), _vehicle->messagesLost()};
    if (!_lossSamples.isEmpty()) {
        const LossSample& previous = _lossSamples.constLast();
        if ((sample.received < previous.received) || (sample.lost < previous.lost)) {
            _lossSamples.clear();  // Vehicle::resetCounters() was called
        }
    }

    _lossSamples.append(sample);
    while (_lossSamples.size() > (LossWindowSamples + 1)) {
        _lossSamples.removeFirst();
    }

    const LossSample& oldest = _lossSamples.constFirst();
    const quint64 received = sample.received - oldest.received;
    const quint64 lost = sample.lost - oldest.lost;
    const quint64 total = received + lost;
    if (total < static_cast<quint64>(LossWindowMinMessages)) {
        return 0.0;
    }
    return (100.0 * static_cast<double>(lost)) / static_cast<double>(total);
}

void FlightHealthFactGroup::_evaluate()
{
    if (!_vehicle) {
        return;
    }

    const qint64 nowMs = _clock.elapsed();
    const Thresholds thresholds = _readThresholds();

    const VehicleLinkManager* const linkManager = _vehicle->vehicleLinkManager();
    const bool communicationLost = linkManager && linkManager->communicationLost();
    const bool heardFrom = _lastMessageMs >= 0;
    _silenceMs = heardFrom ? (nowMs - _lastMessageMs) : 0;
    _silenceWarning = _silenceMs > thresholds.linkWarningSilenceMs;
    const double lossPercent = _updateLossPercent();
    _setFactValue(_linkLossPercentFact, heardFrom ? QVariant(lossPercent) : QVariant(qQNaN()));
    _lossPercent = lossPercent;

    const Level battery = _evaluateBatteries(thresholds);
    const Level gps = _evaluateGpsFacts(thresholds);
    const Level link = evaluateLink(heardFrom, communicationLost, _silenceMs, lossPercent, thresholds);

    _updateMetric(Battery, battery, nowMs);
    _updateMetric(Gps, gps, nowMs);
    _updateMetric(Link, link, nowMs);
    _setFactValue(_overallStatusFact, static_cast<int>(std::max({battery, gps, link})));
}

void FlightHealthFactGroup::_updateMetric(int metric, Level level, qint64 nowMs)
{
    Fact* const statusFacts[] = {&_batteryStatusFact, &_gpsStatusFact, &_linkStatusFact};
    _setFactValue(*statusFacts[metric], static_cast<int>(level));

    if (level == Unknown) {
        return;
    }

    ActiveAlert& alert = _activeAlerts[metric];
    bool alertsChanged = false;

    const bool recovered = (alert.level != Unknown) && (level < alert.level);
    const bool warningExpired = (alert.level == Warning) && ((nowMs - alert.raisedMs) >= WarningAlertDisplayMs);
    if (recovered || warningExpired) {
        alert = ActiveAlert();
        alertsChanged = true;
    }

    // During the startup grace period the latch is left at Ok, so any state that is still bad when
    // the grace period ends raises its alert then.
    if (_alertsEnabled && _latches[metric].update(level, nowMs)) {
        alert.level = level;
        alert.message = _alertMessage(metric, level);
        alert.raisedMs = nowMs;
        alertsChanged = true;
        qCDebug(FlightHealthLog) << "alert metric:" << metric << "level:" << level << "message:" << alert.message;
        emit healthAlert(metric, level, alert.message);
    }

    if (alertsChanged) {
        emit activeAlertsChanged();
    }
}

QString FlightHealthFactGroup::_alertMessage(int metric, int level) const
{
    const bool critical = level == Critical;

    switch (metric) {
        case Battery: {
            const double percent = _batteryPercentFact.rawValue().toDouble();
            if (qIsNaN(percent)) {
                return critical ? tr("Battery critical (reported by autopilot)")
                                : tr("Battery low (reported by autopilot)");
            }
            const QString value = QString::number(percent, 'f', 0);
            return critical ? tr("Battery critical: %1% remaining").arg(value)
                            : tr("Battery low: %1% remaining").arg(value);
        }
        case Gps: {
            VehicleGPSFactGroup* const gps = qobject_cast<VehicleGPSFactGroup*>(_vehicle->gpsFactGroup());
            const int satellites = _gpsSatellitesFact.rawValue().toInt();
            const int fixType = gps ? gps->lock()->rawValue().toInt() : GPS_FIX_TYPE_NO_GPS;
            if (critical && (fixType < GPS_FIX_TYPE_3D_FIX)) {
                return tr("GPS lost: no 3D fix (%1 satellites)").arg(satellites);
            }
            return critical ? tr("GPS critical: only %1 satellites").arg(satellites)
                            : tr("GPS degraded: %1 satellites").arg(satellites);
        }
        case Link:
            if (critical) {
                return tr("Telemetry link lost");
            }
            if (_silenceWarning) {
                return tr("Telemetry link degraded: no data for %1 s")
                    .arg(QString::number(_silenceMs / 1000.0, 'f', 1));
            }
            return tr("Telemetry link degraded: %1% packet loss").arg(QString::number(_lossPercent, 'f', 0));
        default:
            return QString();
    }
}

QVariantList FlightHealthFactGroup::activeAlerts() const
{
    QList<int> metrics;
    for (int metric = Battery; metric <= Link; metric++) {
        if (_activeAlerts[metric].level != Unknown) {
            metrics.append(metric);
        }
    }
    std::stable_sort(metrics.begin(), metrics.end(),
                     [this](int a, int b) { return _activeAlerts[a].level > _activeAlerts[b].level; });

    QVariantList result;
    for (const int metric : metrics) {
        result.append(QVariantMap{
            {QStringLiteral("metric"), metric},
            {QStringLiteral("level"), _activeAlerts[metric].level},
            {QStringLiteral("message"), _activeAlerts[metric].message},
        });
    }
    return result;
}

void FlightHealthFactGroup::dismissAlert(int metric)
{
    if ((metric < Battery) || (metric > Link)) {
        qCWarning(FlightHealthLog) << "Invalid metric:" << metric;
        return;
    }
    if (_activeAlerts[metric].level == Unknown) {
        return;
    }
    _activeAlerts[metric] = ActiveAlert();
    emit activeAlertsChanged();
}

void FlightHealthFactGroup::_setFactValue(Fact& fact, const QVariant& value)
{
    const QVariant current = fact.rawValue();
    const bool bothNaN =
        (value.typeId() == QMetaType::Double) && qIsNaN(value.toDouble()) && qIsNaN(current.toDouble());
    if (bothNaN || (current == value)) {
        return;
    }
    fact.setRawValue(value);
}
