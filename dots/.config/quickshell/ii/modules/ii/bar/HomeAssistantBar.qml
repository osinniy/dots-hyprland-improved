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
    hoverEnabled: true
    property bool popupPinned: false

    onClicked: {
        popupPinned = !popupPinned;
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

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent
        spacing: 4

        MaterialSymbol {
            fill: 1
            text: root.displayIcon
            iconSize: Appearance.font.pixelSize.normal
            color: root.isError ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnLayer1
            Layout.alignment: Qt.AlignVCenter
        }

        StyledText {
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.isError ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnLayer1
            text: root.displayText
            Layout.alignment: Qt.AlignVCenter
        }
    }

    HomeAssistantPopup {
        id: popup
        hoverTarget: root
        active: (hoverTarget && hoverTarget.containsMouse) || (hoverTarget && hoverTarget.popupPinned)
    }
}
