import qs.services
import qs.modules.common
import qs.modules.common.widgets

import Quickshell
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    property bool hovered: false

    Item {
        id: wrapper
        anchors.centerIn: parent
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight

        ColumnLayout {
            id: columnLayout
            anchors.centerIn: parent
            spacing: 5

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 6

            MaterialSymbol {
                fill: 0
                font.weight: Font.Medium
                text: Icons.getHomeAssistantIcon(HomeAssistant.attributes?.icon, HomeAssistant.attributes?.device_class)
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSurfaceVariant
            }

            StyledText {
                text: Config.options.homeAssistant.displayName?.trim() ? Config.options.homeAssistant.displayName : (HomeAssistant.attributes?.friendly_name ?? Config.options.homeAssistant.entityId)
                font {
                    weight: Font.Medium
                    pixelSize: Appearance.font.pixelSize.normal
                }
                color: Appearance.colors.colOnSurfaceVariant
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            text: {
                if (HomeAssistant.status === "unauthorized") return Translation.tr("Token rejected — check Settings");
                if (HomeAssistant.status === "offline") return Translation.tr("Offline");
                if (HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown") return HomeAssistant.state;
                var unit = HomeAssistant.attributes?.unit_of_measurement ?? "";
                var value = HomeAssistant.formatValue(HomeAssistant.state);
                return unit ? (value + " " + unit) : value;
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            text: {
                var d = new Date(HomeAssistant.lastUpdated);
                if (isNaN(d)) return "";
                var hh = String(d.getHours()).padStart(2, "0");
                var mm = String(d.getMinutes()).padStart(2, "0");
                var ss = String(d.getSeconds()).padStart(2, "0");
                return Translation.tr("Last updated: %1:%2:%3").arg(hh).arg(mm).arg(ss);
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            RippleButton {
                buttonText: Translation.tr("Refresh")
                onClicked: HomeAssistant.fetchState()
            }

            RippleButton {
                buttonText: Translation.tr("Open in HA")
                onClicked: {
                    var baseUrl = Config.options.homeAssistant.baseUrl.replace(/\/$/, "");
                    var entityId = Config.options.homeAssistant.entityId;
                    Quickshell.execDetached(["xdg-open", baseUrl + "/history?entity_id=" + encodeURIComponent(entityId)]);
                    if (hoverTarget) {
                        hoverTarget.popupOpen = false;
                        hoverTarget.closeArmed = false;
                    }
                }
            }
        }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            z: 999
            onContainsMouseChanged: {
                root.hovered = containsMouse;
                if (!containsMouse && hoverTarget && hoverTarget.closeArmed) {
                    hoverTarget.popupOpen = false;
                    hoverTarget.closeArmed = false;
                }
            }
        }
    }
}
