pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Quickshell
import QtQuick
import QtQuick.Layouts

MouseArea {
    id: root

    visible: HomeAssistant.sensors.length > 0
    implicitWidth: rowLayout.implicitWidth
    implicitHeight: Appearance.sizes.barHeight

    acceptedButtons: Qt.LeftButton
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    property bool popupOpen: false
    property bool closeArmed: false
    // True while the close grace timer runs; keeps the popup alive across
    // the gap between bar pill and popup so hover users can reach buttons.
    readonly property bool hoverGrace: closeTimer.running

    onContainsMouseChanged: {
        if (!containsMouse && !popupOpen && !closeArmed) closeTimer.restart();
    }

    function holdPopup() {
        closeTimer.stop();
        root.closeArmed = true;
    }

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
        interval: 2000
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

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent
        spacing: 10

        Repeater {
            model: ScriptModel { values: HomeAssistant.sensorsForModel }
            delegate: HomeAssistantBar {
                required property var modelData
                Layout.alignment: Qt.AlignVCenter
                sensor: modelData
            }
        }
    }

    HomeAssistantPopup {
        id: popup
        hoverTarget: root
        active: (hoverTarget && hoverTarget.containsMouse) || (hoverTarget && hoverTarget.popupOpen) || (hoverTarget && hoverTarget.closeArmed) || (hoverTarget && hoverTarget.hoverGrace)
    }
}
