pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property var sensor

    implicitWidth: rowLayout.implicitWidth + 10 * 2
    implicitHeight: Appearance.sizes.barHeight

    property string displayText: {
        if ((sensor?.entityId ?? "") === "") return Translation.tr("Not configured");
        if (sensor?.status === "unauthorized") return "--";
        if (!sensor?.state || sensor?.state === "unavailable" || sensor?.state === "unknown") return "--";
        var unit = sensor.attributes?.unit_of_measurement ?? "";
        var value = HomeAssistant.formatValue(sensor.state, sensor.decimals);
        return unit ? (value + unit) : value;
    }

    property string displayIcon: {
        if ((sensor?.entityId ?? "") === "") return "cloud_off";
        if (sensor?.status === "unauthorized") return "warning";
        if ((sensor?.status ?? "offline") === "offline") return "cloud_off";
        if (sensor?.state === "unavailable" || sensor?.state === "unknown") return "cloud_off";
        return Icons.getHomeAssistantIcon(sensor.attributes?.icon, sensor.attributes?.device_class);
    }

    property bool isError: (sensor?.status ?? "offline") !== "ok" || sensor?.state === "unavailable" || sensor?.state === "unknown"

    property real progressValue: {
        var raw = parseFloat(sensor?.state ?? "");
        if ((sensor?.status ?? "offline") !== "ok" || isNaN(raw)) return 0;
        var unit = sensor.attributes?.unit_of_measurement ?? "";
        var isPercentSensor = unit === "%" || sensor.attributes?.device_class === "battery";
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
}
