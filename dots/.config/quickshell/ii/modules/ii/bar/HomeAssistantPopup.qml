import qs.services
import qs.modules.common
import qs.modules.common.widgets

import Quickshell
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    property int overOpenCount: 0
    property bool hovered: hoverArea.containsMouse || refreshBtn.hovered || overOpenCount > 0

    onActiveChanged: {
        if (!active) overOpenCount = 0;
    }

    onHoveredChanged: {
        if (!hovered && hoverTarget && hoverTarget.closeArmed) {
            hoverTarget.popupOpen = false;
            hoverTarget.closeArmed = false;
        }
    }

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
                id: sensorRow
                Layout.alignment: Qt.AlignHCenter
                spacing: 10

            Repeater {
                model: ScriptModel { values: HomeAssistant.sensorsForModel }
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.preferredWidth: 180
                    Layout.alignment: Qt.AlignTop

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        Layout.minimumHeight: 40
                        Layout.maximumHeight: 40
                        Layout.alignment: Qt.AlignTop
                        spacing: 6

                        MaterialSymbol {
                            fill: 0
                            font.weight: Font.Medium
                            Layout.alignment: Qt.AlignVCenter
                            text: { var s = modelData ?? {}; return Icons.getHomeAssistantIcon(s.attributes?.icon, s.attributes?.device_class); }
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnSurfaceVariant
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            text: { var s = modelData ?? {}; return s.displayName?.trim() ? s.displayName : ((s.entityId ?? "") === "" ? Translation.tr("Not configured") : (s.attributes?.friendly_name ?? s.entityId)); }
                            font {
                                weight: Font.Medium
                                pixelSize: Appearance.font.pixelSize.normal
                            }
                            color: Appearance.colors.colOnSurfaceVariant
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignCenter
                            verticalAlignment: Text.AlignVCenter
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colSurfaceContainerHigh
                        implicitHeight: inner.implicitHeight + 14 * 2

                        ColumnLayout {
                            id: inner
                            anchors.centerIn: parent
                            width: parent.width - 12
                            spacing: 4

                            StyledText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignCenter
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                                text: {
                                    var s = modelData ?? {};
                                    if ((s.entityId ?? "") === "") return Translation.tr("Not configured");
                                    if (s.status === "unauthorized") return Translation.tr("Token rejected — check Settings");
                                    if (s.status === "offline") return Translation.tr("Offline");
                                    if (s.state === "unavailable" || s.state === "unknown") return s.state;
                                    var unit = s.attributes?.unit_of_measurement ?? "";
                                    return unit ? (s.state + unit) : s.state;
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignCenter
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurfaceVariant
                                text: {
                                    var s = modelData ?? {};
                                    var d = new Date(s.lastUpdated);
                                    if (isNaN(d)) return "";
                                    var hh = String(d.getHours()).padStart(2, "0");
                                    var mm = String(d.getMinutes()).padStart(2, "0");
                                    var ss = String(d.getSeconds()).padStart(2, "0");
                                    return Translation.tr("Last updated: %1:%2:%3").arg(hh).arg(mm).arg(ss);
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: (modelData?.entityId ?? "") !== ""
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 8

                        RippleButton {
                            id: openBtn
                            buttonText: Translation.tr("Open in HA")
                            colBackground: Appearance.colors.colSurfaceContainerHigh
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            colRipple: Appearance.colors.colSecondaryContainerActive
                            onHoveredChanged: {
                                root.overOpenCount += hovered ? 1 : -1;
                                if (root.overOpenCount < 0) root.overOpenCount = 0;
                            }
                            onClicked: {
                                var s = modelData;
                                var baseUrl = Config.options.homeAssistant.baseUrl.replace(/\/$/, "");
                                Quickshell.execDetached(["xdg-open", baseUrl + "/history?entity_id=" + encodeURIComponent(s.entityId)]);
                                if (hoverTarget) {
                                    hoverTarget.popupOpen = false;
                                    hoverTarget.closeArmed = false;
                                }
                            }
                        }
                    }
                }
            }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                RippleButton {
                    id: refreshBtn
                    buttonText: Translation.tr("Refresh")
                    colBackground: Appearance.colors.colSurfaceContainerHigh
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    colRipple: Appearance.colors.colSecondaryContainerActive
                    onClicked: HomeAssistant.fetchAll()
                }
            }
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            z: -1
        }
    }
}
