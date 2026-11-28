pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

MouseArea {
    id: root

    implicitWidth: rowLayout.implicitWidth + 10 * 2
    implicitHeight: Appearance.sizes.barHeight

    acceptedButtons: Qt.LeftButton
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    property bool popupOpen: false
    property bool closeArmed: false

    onClicked: {
        if (root.popupOpen) {
            root.popupOpen = false;
            root.closeArmed = false;
            closeTimer.stop();
        } else {
            root.popupOpen = true;
            root.closeArmed = false;
            closeTimer.restart();
        }
    }

    Timer {
        id: closeTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (popup.hovered) {
                root.closeArmed = true;
            } else {
                root.popupOpen = false;
                root.closeArmed = false;
            }
        }
    }

    property string displayText: {
        if (HomeAssistant.status === "unauthorized") return "--";
        if (!HomeAssistant.state || HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown") return "--";
        var unit = HomeAssistant.attributes?.unit_of_measurement ?? "";
        var value = HomeAssistant.formatValue(HomeAssistant.state);
        return unit ? (value + " " + unit) : value;
    }

    property string displayIcon: {
        if (HomeAssistant.status === "unauthorized") return "warning";
        if (HomeAssistant.status === "offline") return "cloud_off";
        if (HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown") return "cloud_off";
        return Icons.getHomeAssistantIcon(HomeAssistant.attributes?.icon, HomeAssistant.attributes?.device_class);
    }

    property bool isError: HomeAssistant.status !== "ok" || HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown"

    property real progressValue: {
        var raw = parseFloat(HomeAssistant.state);
        if (HomeAssistant.status !== "ok" || isNaN(raw)) return 0;
        var unit = HomeAssistant.attributes?.unit_of_measurement ?? "";
        var isPercentSensor = unit === "%" || HomeAssistant.attributes?.device_class === "battery";
        if (!isPercentSensor) return 1;
        if (raw < 0) return 0;
        if (raw > 100) return 1;
        return raw / 100;
    }

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent
        spacing: 8

        ClippedFilledCircularProgress {
            id: circProg
            Layout.alignment: Qt.AlignVCenter
            lineWidth: Appearance.rounding.unsharpen
            value: root.progressValue
            implicitSize: 20
            colPrimary: root.isError ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnSecondaryContainer
            accountForLightBleeding: !root.isError
            enableAnimation: false

            Item {
                anchors.centerIn: parent
                width: circProg.implicitSize
                height: circProg.implicitSize

                MaterialSymbol {
                    anchors.centerIn: parent
                    font.weight: Font.DemiBold
                    fill: 1
                    text: root.displayIcon
                    iconSize: Appearance.font.pixelSize.normal
                    color: root.isError ? Appearance.colors.colOnSurfaceVariant : Appearance.m3colors.m3onSecondaryContainer
                }
            }
        }

        StyledText {
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
            text: root.displayText
            Layout.alignment: Qt.AlignVCenter
        }
    }

    HomeAssistantPopup {
        id: popup
        hoverTarget: root
        active: (hoverTarget && hoverTarget.containsMouse) || (hoverTarget && hoverTarget.popupOpen)
    }
}
