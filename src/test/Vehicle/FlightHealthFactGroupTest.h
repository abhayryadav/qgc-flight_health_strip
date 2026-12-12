#pragma once

#include "BaseClasses/VehicleTestManualConnect.h"

/// Tests FlightHealthFactGroup: the battery/GPS/link level rules, alert de-duplication, and
/// the end-to-end comm-loss alert on a MockLink ArduPilot vehicle.
class FlightHealthFactGroupTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _testBatteryLevel_data();
    void _testBatteryLevel();
    void _testGpsLevel_data();
    void _testGpsLevel();
    void _testLinkLevel_data();
    void _testLinkLevel();
    void _testAlertLatchSuppressesDuplicates();
    void _testCommLostRaisesSingleAlert();
};
