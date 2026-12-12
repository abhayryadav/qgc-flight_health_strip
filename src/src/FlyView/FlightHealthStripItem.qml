import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// One cell of the FlightHealthStrip: icon, metric name, value and the status as text, so the
/// state is readable without relying on color alone.
RowLayout {
    id: item

    spacing: ScreenTools.defaultFontPixelWidth / 2

    property string iconSource
    property string title
    property string valueText
    property var    statusFact: null
    property color  color

    QGCColoredImage {
        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
        Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.2
        source:                 item.iconSource
        sourceSize.height:      height
        fillMode:               Image.PreserveAspectFit
        color:                  item.color
    }

    ColumnLayout {
        spacing: 0

        QGCLabel {
            text:       item.title + "  " + item.valueText
            font.bold:  true
        }

        QGCLabel {
            text:           item.statusFact ? item.statusFact.enumStringValue : qsTr("Unknown")
            color:          item.color
            font.pointSize: ScreenTools.smallFontPointSize
        }
    }
}
