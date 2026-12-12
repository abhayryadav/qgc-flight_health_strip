pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Shows the active health alerts raised by the vehicle's FlightHealthFactGroup.
/// De-duplication and expiry are done in C++; this view only renders the list and lets the
/// user dismiss an alert.
Column {
    id: root

    spacing: ScreenTools.defaultFontPixelHeight / 4

    property var vehicle: null

    readonly property var _health: vehicle ? vehicle.flightHealth : null

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    Repeater {
        model: root._health ? root._health.activeAlerts : []

        delegate: Rectangle {
            id: banner

            required property var modelData

            readonly property bool _critical: modelData.level === FlightHealthFactGroup.Critical

            objectName: "flightHealthAlert" + modelData.metric
            width:      bannerRow.width + ScreenTools.defaultFontPixelWidth * 2
            height:     bannerRow.height + ScreenTools.defaultFontPixelHeight / 2
            radius:     ScreenTools.defaultFontPixelHeight / 4
            color:      banner._critical ? qgcPal.colorRed : qgcPal.colorOrange
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined

            // Fade in so a new alert is noticed without being jarring.
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 250 } }

            RowLayout {
                id:                 bannerRow
                anchors.centerIn:   parent
                spacing:            ScreenTools.defaultFontPixelWidth

                QGCLabel {
                    text:           banner._critical ? qsTr("CRITICAL") : qsTr("WARNING")
                    color:          "white"
                    font.bold:      true
                }

                QGCLabel {
                    text:           banner.modelData.message
                    color:          "white"
                    font.pointSize: ScreenTools.mediumFontPointSize
                }

                QGCLabel {
                    text:           "✕"
                    color:          "white"
                    font.bold:      true

                    QGCMouseArea {
                        anchors.fill:       parent
                        anchors.margins:    -ScreenTools.defaultFontPixelWidth
                        onClicked:          root._health.dismissAlert(banner.modelData.metric)
                    }
                }
            }
        }
    }
}
