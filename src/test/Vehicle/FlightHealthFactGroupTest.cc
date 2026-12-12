#include "FlightHealthFactGroupTest.h"

#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include "FlightHealthFactGroup.h"
#include "MAVLinkLib.h"
#include "MockLink.h"
#include "UnitTest.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

namespace {

using Level = FlightHealthFactGroup::Level;

const FlightHealthFactGroup::Thresholds kDefaults{};

int linkAlertCount(const QSignalSpy& spy)
{
    int count = 0;
    for (const QList<QVariant>& args : spy) {
        if (args.at(0).toInt() == FlightHealthFactGroup::Link) {
            count++;
        }
    }
    return count;
}

bool hasActiveAlert(const FlightHealthFactGroup* health, int metric)
{
    for (const QVariant& alert : health->activeAlerts()) {
        if (alert.toMap().value(QStringLiteral("metric")).toInt() == metric) {
            return true;
        }
    }
    return false;
}

}  // namespace

void FlightHealthFactGroupTest::_testBatteryLevel_data()
{
    QTest::addColumn<double>("percent");
    QTest::addColumn<int>("chargeState");
    QTest::addColumn<int>("expected");

    const double nan = qQNaN();
    QTest::newRow("no data") << nan << int(MAV_BATTERY_CHARGE_STATE_UNDEFINED) << int(FlightHealthFactGroup::Unknown);
    QTest::newRow("full") << 90.0 << int(MAV_BATTERY_CHARGE_STATE_UNDEFINED) << int(FlightHealthFactGroup::Ok);
    QTest::newRow("just above warning") << 31.0 << int(MAV_BATTERY_CHARGE_STATE_OK) << int(FlightHealthFactGroup::Ok);
    QTest::newRow("at warning") << 30.0 << int(MAV_BATTERY_CHARGE_STATE_OK) << int(FlightHealthFactGroup::Warning);
    QTest::newRow("at critical") << 15.0 << int(MAV_BATTERY_CHARGE_STATE_OK) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("autopilot low wins") << 80.0 << int(MAV_BATTERY_CHARGE_STATE_LOW)
                                        << int(FlightHealthFactGroup::Warning);
    QTest::newRow("autopilot emergency wins")
        << 50.0 << int(MAV_BATTERY_CHARGE_STATE_EMERGENCY) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("percent worse than state")
        << 10.0 << int(MAV_BATTERY_CHARGE_STATE_LOW) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("state only") << nan << int(MAV_BATTERY_CHARGE_STATE_CRITICAL)
                                << int(FlightHealthFactGroup::Critical);
}

void FlightHealthFactGroupTest::_testBatteryLevel()
{
    QFETCH(double, percent);
    QFETCH(int, chargeState);
    QFETCH(int, expected);

    QCOMPARE(int(FlightHealthFactGroup::evaluateBattery(percent, chargeState, kDefaults)), expected);
}

void FlightHealthFactGroupTest::_testGpsLevel_data()
{
    QTest::addColumn<bool>("telemetry");
    QTest::addColumn<int>("satellites");
    QTest::addColumn<int>("fixType");
    QTest::addColumn<int>("expected");

    QTest::newRow("no telemetry") << false << 0 << 0 << int(FlightHealthFactGroup::Unknown);
    QTest::newRow("good 3D") << true << 12 << int(GPS_FIX_TYPE_3D_FIX) << int(FlightHealthFactGroup::Ok);
    QTest::newRow("at warning threshold") << true << 8 << int(GPS_FIX_TYPE_3D_FIX) << int(FlightHealthFactGroup::Ok);
    QTest::newRow("below warning") << true << 7 << int(GPS_FIX_TYPE_3D_FIX) << int(FlightHealthFactGroup::Warning);
    QTest::newRow("below critical") << true << 4 << int(GPS_FIX_TYPE_3D_FIX) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("2D fix only") << true << 12 << int(GPS_FIX_TYPE_2D_FIX) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("no fix") << true << 0 << int(GPS_FIX_TYPE_NO_FIX) << int(FlightHealthFactGroup::Critical);
    QTest::newRow("RTK fixed") << true << 20 << int(GPS_FIX_TYPE_RTK_FIXED) << int(FlightHealthFactGroup::Ok);
}

void FlightHealthFactGroupTest::_testGpsLevel()
{
    QFETCH(bool, telemetry);
    QFETCH(int, satellites);
    QFETCH(int, fixType);
    QFETCH(int, expected);

    QCOMPARE(int(FlightHealthFactGroup::evaluateGps(telemetry, satellites, fixType, kDefaults)), expected);
}

void FlightHealthFactGroupTest::_testLinkLevel_data()
{
    QTest::addColumn<bool>("heardFrom");
    QTest::addColumn<bool>("commLost");
    QTest::addColumn<qint64>("silenceMs");
    QTest::addColumn<double>("lossPercent");
    QTest::addColumn<int>("expected");

    QTest::newRow("never heard") << false << false << qint64(0) << 0.0 << int(FlightHealthFactGroup::Unknown);
    QTest::newRow("healthy") << true << false << qint64(100) << 0.0 << int(FlightHealthFactGroup::Ok);
    QTest::newRow("silence at limit") << true << false << qint64(2000) << 0.0 << int(FlightHealthFactGroup::Ok);
    QTest::newRow("silence over limit") << true << false << qint64(2001) << 0.0 << int(FlightHealthFactGroup::Warning);
    QTest::newRow("packet loss") << true << false << qint64(100) << 10.0 << int(FlightHealthFactGroup::Warning);
    QTest::newRow("comm lost") << true << true << qint64(4000) << 0.0 << int(FlightHealthFactGroup::Critical);
}

void FlightHealthFactGroupTest::_testLinkLevel()
{
    QFETCH(bool, heardFrom);
    QFETCH(bool, commLost);
    QFETCH(qint64, silenceMs);
    QFETCH(double, lossPercent);
    QFETCH(int, expected);

    QCOMPARE(int(FlightHealthFactGroup::evaluateLink(heardFrom, commLost, silenceMs, lossPercent, kDefaults)),
             expected);
}

void FlightHealthFactGroupTest::_testAlertLatchSuppressesDuplicates()
{
    constexpr qint64 hold = FlightHealthAlertLatch::RecoveryHoldMs;
    FlightHealthAlertLatch latch;

    QVERIFY(!latch.update(FlightHealthFactGroup::Ok, 0));
    QVERIFY(!latch.update(FlightHealthFactGroup::Unknown, 10));

    QVERIFY(latch.update(FlightHealthFactGroup::Warning, 100));              // degradation -> alert
    QVERIFY(!latch.update(FlightHealthFactGroup::Warning, 200));             // same level -> no duplicate

    QVERIFY(!latch.update(FlightHealthFactGroup::Ok, 300));                  // brief recovery...
    QVERIFY(!latch.update(FlightHealthFactGroup::Warning, 300 + hold - 1));  // ...and back: still a duplicate

    QVERIFY(latch.update(FlightHealthFactGroup::Critical, 1000 + hold));     // worse again -> alert

    QVERIFY(!latch.update(FlightHealthFactGroup::Ok, 2000 + hold));
    QVERIFY(!latch.update(FlightHealthFactGroup::Ok, 2000 + (2 * hold)));      // stayed OK for the hold time
    QCOMPARE(latch.alertedLevel(), int(FlightHealthFactGroup::Ok));
    QVERIFY(latch.update(FlightHealthFactGroup::Warning, 2001 + (2 * hold)));  // a genuinely new degradation
}

void FlightHealthFactGroupTest::_testCommLostRaisesSingleAlert()
{
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(_vehicle);
    QVERIFY(_mockLink);

    FlightHealthFactGroup* const health = _vehicle->flightHealthFactGroup();
    QVERIFY(health);
    QVERIFY(_vehicle->getFactGroup(QStringLiteral("flightHealth")) == health);

    QSignalSpy initialConnectSpy(_vehicle, &Vehicle::initialConnectComplete);
    QVERIFY_TRUE_WAIT(initialConnectSpy.count() > 0 || _vehicle->isInitialConnectComplete(), TestTimeout::mediumMs());

    // Same as VehicleLinkManagerTest: comm loss makes MavCommandQueue give up any pending command.
    ignoreLogMessage("Vehicle.MavCommandQueue", QtWarningMsg,
                     QRegularExpression("Giving up sending command after max retries:"));

    QTRY_COMPARE_WITH_TIMEOUT(health->linkStatus()->rawValue().toInt(), int(FlightHealthFactGroup::Ok),
                              TestTimeout::mediumMs());
    QTRY_VERIFY_WITH_TIMEOUT(health->batteryStatus()->rawValue().toInt() != FlightHealthFactGroup::Unknown,
                             TestTimeout::mediumMs());
    QTRY_VERIFY_WITH_TIMEOUT(health->gpsStatus()->rawValue().toInt() != FlightHealthFactGroup::Unknown,
                             TestTimeout::mediumMs());

    QSignalSpy alertSpy(health, &FlightHealthFactGroup::healthAlert);
    QVERIFY(alertSpy.isValid());

    const int commLostTimeoutMs =
        VehicleLinkManager::kTestCommLostDetectionTimeoutMs + (2 * FlightHealthFactGroup::EvaluateIntervalMs);

    // First loss: exactly one Critical link alert, shown in the banner list.
    _mockLink->setCommLost(true);
    QTRY_COMPARE_WITH_TIMEOUT(health->linkStatus()->rawValue().toInt(), int(FlightHealthFactGroup::Critical),
                              commLostTimeoutMs);
    QTRY_COMPARE_WITH_TIMEOUT(linkAlertCount(alertSpy), 1, TestTimeout::shortMs());
    QVERIFY(hasActiveAlert(health, FlightHealthFactGroup::Link));

    // Recovery clears the banner.
    _mockLink->setCommLost(false);
    QTRY_VERIFY_WITH_TIMEOUT(health->linkStatus()->rawValue().toInt() != FlightHealthFactGroup::Critical,
                             TestTimeout::mediumMs());
    QTRY_VERIFY_WITH_TIMEOUT(!hasActiveAlert(health, FlightHealthFactGroup::Link), TestTimeout::shortMs());

    // Losing the link again within the recovery hold time is the same incident: no duplicate alert.
    _mockLink->setCommLost(true);
    QTRY_COMPARE_WITH_TIMEOUT(health->linkStatus()->rawValue().toInt(), int(FlightHealthFactGroup::Critical),
                              commLostTimeoutMs);
    QCOMPARE(linkAlertCount(alertSpy), 1);

    _mockLink->setCommLost(false);
    _disconnectMockLink();
}

UT_REGISTER_TEST(FlightHealthFactGroupTest, TestLabel::Integration, TestLabel::Vehicle)
