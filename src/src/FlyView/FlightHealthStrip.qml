import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Compact battery / GPS / link health strip for the Fly View. Values and levels come from the
/// active vehicle's FlightHealthFactGroup (C++), this file only renders them.
Rectangle {
    id: root

    width:          stripRow.width + _margin * 2
    height:         stripRow.height + _margin * 2
    radius:         ScreenTools.defaultFontPixelHeight / 2
    color:          Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.85)
    border.color:   levelColor(_health ? _health.overallStatus.rawValue : FlightHealthFactGroup.Unknown)
    border.width:   1

    property var vehicle: null

    readonly property var  _health: vehicle ? vehicle.flightHealth : null
    readonly property real _margin: ScreenTools.defaultFontPixelWidth * 0.75

    function levelColor(level) {
        switch (level) {
        case FlightHealthFactGroup.Ok:          return qgcPal.colorGreen
        case FlightHealthFactGroup.Warning:     return qgcPal.colorOrange
        case FlightHealthFactGroup.Critical:    return qgcPal.colorRed
        default:                                return qgcPal.colorGrey
        }
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    RowLayout {
        id:                 stripRow
        anchors.centerIn:   parent
        spacing:            ScreenTools.defaultFontPixelWidth * 1.5

        FlightHealthStripItem {
            objectName: "flightHealthBattery"
            iconSource: "/qmlimages/Battery.svg"
            title:      qsTr("Battery")
            statusFact: root._health ? root._health.batteryStatus : null
            valueText:  {
                if (!root._health || isNaN(root._health.batteryPercent.rawValue)) {
                    return "--"
                }
                return root._health.batteryPercent.valueString + "%"
            }
            color:      root.levelColor(statusFact ? statusFact.rawValue : FlightHealthFactGroup.Unknown)
        }

        FlightHealthStripItem {
            objectName: "flightHealthGps"
            iconSource: "/qmlimages/Gps.svg"
            title:      qsTr("GPS")
            statusFact: root._health ? root._health.gpsStatus : null
            valueText:  (statusFact && statusFact.rawValue !== FlightHealthFactGroup.Unknown)
                            ? qsTr("%1 sats").arg(root._health.gpsSatellites.rawValue) : "--"
            color:      root.levelColor(statusFact ? statusFact.rawValue : FlightHealthFactGroup.Unknown)
        }

        FlightHealthStripItem {
            objectName: "flightHealthLink"
            iconSource: "/qmlimages/TelemRSSI.svg"
            title:      qsTr("Link")
            statusFact: root._health ? root._health.linkStatus : null
            valueText:  {
                if (!statusFact || statusFact.rawValue === FlightHealthFactGroup.Unknown) {
                    return "--"
                }
                if (statusFact.rawValue === FlightHealthFactGroup.Critical) {
                    return qsTr("Lost")
                }
                const loss = root._health.linkLossPercent.rawValue
                return isNaN(loss) ? "--" : qsTr("%1% loss").arg(loss.toFixed(0))
            }
            color:      root.levelColor(statusFact ? statusFact.rawValue : FlightHealthFactGroup.Unknown)
        }
    }
}
