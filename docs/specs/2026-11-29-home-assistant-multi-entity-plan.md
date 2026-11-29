# Home Assistant Multi-Entity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show N Home Assistant sensors (one pill each in bar, one shared aggregated popup, full Settings list editor) without breaking single-entity `config.json`.

**Architecture:** Singleton service keeps shared auth/polling and holds a `list<Sensor>` of per-entity `QtObject`s synced from a new `Config.options.homeAssistant.sensors: list<var>` (legacy scalars as fallback). A new `HomeAssistantGroup.qml` MouseArea owns `popupOpen`/`closeArmed`/timer, `Repeater`s `HomeAssistantBar` pills (`required property var sensor`), and hosts one aggregated `HomeAssistantPopup` with one Refresh + per-sensor Open.

**Tech Stack:** Quickshell QML (`QtQuick`, `QtQuick.Layouts`, `QtQuick.Shapes`), `XMLHttpRequest` polling, `Config.qml` JsonAdapter, `KeyringStorage` token.

---

## File Structure

| File | Responsibility | Task |
|---|---|---|
| `dots/.config/quickshell/ii/modules/common/Config.qml:586-593` | Add `sensors: list<var>`; keep legacy scalars | 1 |
| `dots/.config/quickshell/ii/services/HomeAssistant.qml` | `component Sensor`, `list<Sensor> sensors`, `effectiveConfigSensors()`, `syncSensors()`, `fetchSensor`/`fetchAll()`, `formatValue(raw,decimals)` | 2, 5 |
| `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml` | Pill `Item` with `required property var sensor`; per-sensor text/icon/error/progress | 3 |
| `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantGroup.qml` (create) | Group `MouseArea`: popup state, timer, Repeater, shared popup child | 3 |
| `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml:112-119` | Swap single Loader for `BarGroup { HomeAssistantGroup {} }` | 3 |
| `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml` | Aggregated popup: Repeater cards, per-sensor Open, one Refresh | 4 |
| `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml:283-364` | List editor over `effectiveConfigSensors()` with materializing writes | 6 |

Shared constants that MUST stay identical everywhere: `fetchInterval` seconds (5–60), `decimals` clamp 0–3, popup `active: (hoverTarget && hoverTarget.containsMouse) || popupOpen`, closeTimer 3000 ms, `value+unit` (no space), bar uses decimals, popup uses raw `state`.

---

### Task 1: Config schema

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/common/Config.qml:586-593`
- Test: `./setup install-files -f` + `qs -c ii` log shows `Configuration Loaded`, no `Cannot assign`

- [ ] **Step 1: Add `sensors` list, keep legacy**

Replace (`dots/.config/quickshell/ii/modules/common/Config.qml:586-593`):

```qml
            property JsonObject homeAssistant: JsonObject {
                property bool enable: false
                property string baseUrl: "http://192.168.1.50:8123"
                property string entityId: "sensor.example"
                property string displayName: "" // empty = use HA friendly_name
                property int fetchInterval: 10 // seconds, range 5-60
                property int decimals: 1 // decimal places for numeric values, range 0-3
                property list<var> sensors: []
            }
```

Old value of that `homeAssistant` block is identical except the last line, which does not exist.

- [ ] **Step 2: Install + restart, verify EXACT log lines**

Run (one shell, from repo root):

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
```

Expected output contains:

```
  INFO: Configuration Loaded
```

and no line matching `ERROR` (unrelated pre-existing `WARN` lines for `QuickSliders`/`NotificationPopup` are expected).

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/common/Config.qml
git commit -m "feat(shell): add sensors list to HomeAssistant config"
```

---

### Task 2: Service per-sensor model (with first-sensor shim)

**Files:**
- Modify: `dots/.config/quickshell/ii/services/HomeAssistant.qml:1-139` (full rewrite below)
- Test: install + restart, log shows `[HA] fetch…` per entity and `Configuration Loaded`; existing single pill still shows (shim)

- [ ] **Step 1: Replace service with Sensor model + shim**

Overwrite `dots/.config/quickshell/ii/services/HomeAssistant.qml` with:

```qml
pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import Quickshell
import QtQuick

Singleton {
    id: root

    // Backward-compat shim: mirrors sensors[0] for old UI until Task 5.
    property string state: ""
    property var attributes: ({})
    property string lastUpdated: ""
    property string status: "offline" // "ok" | "unauthorized" | "offline"

    readonly property string baseUrl: Config.options.homeAssistant.baseUrl
    readonly property bool enabled: Config.options.homeAssistant.enable
    readonly property string token: KeyringStorage.keyringData?.homeAssistant?.token ?? ""

    component Sensor: QtObject {
        required property string entityId
        required property string displayName
        required property int decimals
        property string state: ""
        property var attributes: ({})
        property string lastUpdated: ""
        property string status: "offline"
        property var currentRequest: null
    }

    property list<Sensor> sensors: []
    // Bridge: ScriptModel cannot take list<Sensor> directly (Audio.qml:34);
    // Repeater binds to the var snapshot; object props still update live.
    readonly property var sensorsForModel: sensors.slice(0)

    function effectiveConfigSensors(): var {
        var list = Config.options.homeAssistant.sensors ?? [];
        if (list && list.length > 0) return list.slice(0);
        return [{
            "entityId": Config.options.homeAssistant.entityId,
            "displayName": Config.options.homeAssistant.displayName ?? "",
            "decimals": Config.options.homeAssistant.decimals ?? 1
        }];
    }

    function formatValue(raw: string, decimals: var): string {
        var d = (decimals === undefined || decimals === null) ? 1 : decimals;
        if (d < 0) d = 0;
        if (d > 3) d = 3;
        var n = parseFloat(raw);
        if (isNaN(n)) return raw;
        return n.toFixed(d);
    }

    Component {
        id: sensorComponent
        Sensor {}
    }

    function mirrorFirstSensor() {
        if (sensors.length === 0) {
            root.state = ""; root.attributes = ({}); root.lastUpdated = ""; root.status = "offline";
        } else {
            root.state = sensors[0].state; root.attributes = sensors[0].attributes;
            root.lastUpdated = sensors[0].lastUpdated; root.status = sensors[0].status;
        }
    }

    function syncSensors() {
        var wanted = effectiveConfigSensors();
        var keep = [];
        var seen = [];
        for (var i = 0; i < wanted.length; i++) {
            var w = wanted[i];
            var eid = (w && w.entityId) ? String(w.entityId) : "";
            if (!eid || seen.indexOf(eid) !== -1) continue;
            seen.push(eid);
            var existing = null;
            for (var j = 0; j < sensors.length; j++) if (sensors[j].entityId === eid) { existing = sensors[j]; break; }
            if (existing) {
                existing.displayName = w.displayName ?? "";
                existing.decimals = w.decimals ?? 1;
                keep.push(existing);
            } else {
                var created = sensorComponent.createObject(root, {
                    "entityId": eid,
                    "displayName": w.displayName ?? "",
                    "decimals": w.decimals ?? 1
                });
                keep.push(created);
            }
        }
        for (var k = 0; k < sensors.length; k++) {
            var old = sensors[k];
            if (keep.indexOf(old) === -1) {
                if (old.currentRequest && old.currentRequest.readyState !== XMLHttpRequest.DONE) old.currentRequest.abort();
                old.destroy();
            }
        }
        sensors = keep;
        mirrorFirstSensor();
        fetchAll();
    }

    function fetchSensor(sensor) {
        if (!root.enabled) return;
        if (!KeyringStorage.loaded) return;
        if (!root.token) return;
        if (!root.baseUrl || !sensor.entityId) return;
        console.info("[HA] fetchSensor entity=" + sensor.entityId + " tokenLen=" + root.token.length);

        if (sensor.currentRequest && sensor.currentRequest.readyState !== XMLHttpRequest.DONE) {
            sensor.currentRequest.abort();
        }
        var base = root.baseUrl.replace(/\/$/, "");
        var xhr = new XMLHttpRequest();
        var myXhr = xhr;
        sensor.currentRequest = xhr;
        xhr.open("GET", base + "/api/states/" + encodeURIComponent(sensor.entityId));
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (sensor.currentRequest !== myXhr) return; // stale/aborted
            if (xhr.status === 0) return; // aborted
            sensor.currentRequest = null;
            if (xhr.status === 200) {
                try {
                    var parsed = JSON.parse(xhr.responseText);
                    sensor.state = parsed.state ?? "";
                    sensor.attributes = parsed.attributes ?? {};
                    sensor.lastUpdated = parsed.last_updated ?? "";
                    sensor.status = "ok";
                } catch (e) {
                    console.error("[HomeAssistant] Failed to parse response: " + e);
                }
            } else if (xhr.status === 401) {
                sensor.status = "unauthorized";
                mirrorFirstSensor();
            } else {
                sensor.status = "offline";
                mirrorFirstSensor();
            }
        };
        try {
            xhr.setRequestHeader("Authorization", "Bearer " + root.token);
            xhr.setRequestHeader("Content-Type", "application/json");
        } catch (e) {
            console.error("[HomeAssistant] Failed to set headers: " + e);
        }
        xhr.send();
    }

    function fetchAll() {
        for (var i = 0; i < sensors.length; i++) fetchSensor(sensors[i]);
    }

    // Shim for old popup Refresh until Task 5.
    function fetchState() { fetchAll(); }

    function callService(domain, service, targetEntityId, data) {
        if (!root.enabled || !root.baseUrl) return;
        var body = { entity_id: targetEntityId };
        if (data) {
            for (var k in data) {
                body[k] = data[k];
            }
        }
        var base = root.baseUrl.replace(/\/$/, "");
        var xhr = new XMLHttpRequest();
        xhr.open("POST", base + "/api/services/" + domain + "/" + service);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status !== 200) {
                for (var i = 0; i < sensors.length; i++) {
                    if (sensors[i].entityId === targetEntityId) { sensors[i].status = "offline"; break; }
                }
                mirrorFirstSensor();
            }
        };
        try {
            xhr.setRequestHeader("Authorization", "Bearer " + root.token);
            xhr.setRequestHeader("Content-Type", "application/json");
        } catch (e) {
            console.error("[HomeAssistant] Failed to set headers: " + e);
        }
        xhr.send(JSON.stringify(body));
    }

    Connections {
        target: Config.options.homeAssistant
        function onSensorsChanged() { syncSensors(); }
        function onEntityIdChanged() { syncSensors(); }
        function onDisplayNameChanged() { syncSensors(); }
        function onDecimalsChanged() { syncSensors(); }
    }

    Component.onCompleted: {
        KeyringStorage.fetchKeyringData();
        syncSensors();
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() { fetchAll(); }
        function onDataChanged() { fetchAll(); }
    }

    Timer {
        interval: Config.options.homeAssistant.fetchInterval * 1000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: fetchAll()
    }
}
```

- [ ] **Step 2: Install + restart, verify**

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep "\[HA\]" /tmp/opencode/qs-restart.log
grep -E "ERROR" /tmp/opencode/qs-restart.log || echo "no ERROR"

```

Expected: `Configuration Loaded` present, at least one `[HA] fetchState triggered entity=…` line (single legacy entity), and `no ERROR`.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/services/HomeAssistant.qml
git commit -m "feat(shell): fetch HomeAssistant sensors per entity"
```

---

### Task 3: Bar pills + group container

**Files:**
- Create: `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantGroup.qml`
- Modify: `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml:1-119` (full rewrite below)
- Modify: `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml:112-119` (Loader swap below)
- Test: install + restart, one pill still shows for legacy config (popup still single-sensor shim)

- [ ] **Step 1: Create group container**

Create `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantGroup.qml` with exactly:

```qml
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

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent
        spacing: 8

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
        active: (hoverTarget && hoverTarget.containsMouse) || (hoverTarget && hoverTarget.popupOpen)
    }
}
```

- [ ] **Step 2: Parameterize the pill**

Overwrite `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml` with:

```qml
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
        if (sensor?.status === "unauthorized") return "--";
        if (!sensor?.state || sensor.state === "unavailable" || sensor.state === "unknown") return "--";
        var unit = sensor.attributes?.unit_of_measurement ?? "";
        var value = HomeAssistant.formatValue(sensor.state, sensor.decimals);
        return unit ? (value + unit) : value;
    }

    property string displayIcon: {
        if (sensor?.status === "unauthorized") return "warning";
        if (sensor?.status === "offline") return "cloud_off";
        if (sensor.state === "unavailable" || sensor.state === "unknown") return "cloud_off";
        return Icons.getHomeAssistantIcon(sensor.attributes?.icon, sensor.attributes?.device_class);
    }

    property bool isError: sensor.status !== "ok" || sensor.state === "unavailable" || sensor.state === "unknown"

    property real progressValue: {
        var raw = parseFloat(sensor.state);
        if (sensor.status !== "ok" || isNaN(raw)) return 0;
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
```

- [ ] **Step 3: Wire BarContent to the group**

In `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml:111-119`, replace the existing block:

```qml
        // Home Assistant (left of system stats)
        Loader {
            anchors.verticalCenter: parent.verticalCenter
            active: Config.options.homeAssistant.enable

            sourceComponent: BarGroup {
                HomeAssistantBar {}
            }
        }
```

with:

```qml
        // Home Assistant (left of system stats)
        Loader {
            anchors.verticalCenter: parent.verticalCenter
            active: Config.options.homeAssistant.enable

            sourceComponent: BarGroup {
                HomeAssistantGroup {}
            }
        }
```

- [ ] **Step 4: Install + restart, verify**

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep -E "ERROR" /tmp/opencode/qs-restart.log || echo "no ERROR"

```

Expected: `Configuration Loaded`, `no ERROR`, one pill visible in bar for the legacy config. If zero pills appear, `sensorsForModel` is not reaching the Repeater — fix the bridge before proceeding. Known: group width is the sum of pills; 3-4 sensors can push the centered `middleSection` toward the side sections (no cap in this refactor) and `implicitHeight: barHeight` may overflow a corner-style background by a few px, same as v1.

- [ ] **Step 5: Commit**

```bash
git add dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantGroup.qml dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml
git commit -m "feat(shell): render one HomeAssistant pill per sensor"
```

---

### Task 4: Aggregated popup

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml:1-135` (full rewrite below)
- Test: install + restart; hover group → popup lists every sensor with one Refresh and per-sensor Open

- [ ] **Step 1: Replace popup with aggregated version**

Overwrite `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml` with:

```qml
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
                    Layout.preferredWidth: 160
                    Layout.alignment: Qt.AlignTop

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 6

                        MaterialSymbol {
                            fill: 0
                            font.weight: Font.Medium
                            text: { var s = modelData; return Icons.getHomeAssistantIcon(s.attributes?.icon, s.attributes?.device_class); }
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnSurfaceVariant
                        }

                        StyledText {
                            text: { var s = modelData; return s.displayName?.trim() ? s.displayName : (s.attributes?.friendly_name ?? s.entityId); }
                            font {
                                weight: Font.Medium
                                pixelSize: Appearance.font.pixelSize.normal
                            }
                            color: Appearance.colors.colOnSurfaceVariant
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
                            spacing: 4

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                                text: {
                                    var s = modelData ?? {};
                                    if (s.status === "unauthorized") return Translation.tr("Token rejected — check Settings");
                                    if (s.status === "offline") return Translation.tr("Offline");
                                    if (s.state === "unavailable" || s.state === "unknown") return s.state;
                                    var unit = s.attributes?.unit_of_measurement ?? "";
                                    return unit ? (s.state + unit) : s.state;
                                }
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurfaceVariant
                                text: {
                                    var s = modelData;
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
```

- [ ] **Step 2: Install + restart, verify**

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep -E "ERROR" /tmp/opencode/qs-restart.log || echo "no ERROR"

```

Expected: `Configuration Loaded`, `no ERROR`. Manually hover the bar pill: popup shows one card for the legacy entity with `Refresh` at the bottom and `Open in HA` inside the card.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml
git commit -m "feat(shell): aggregate HomeAssistant sensors in popup"
```

---

### Task 5: Remove single-entity shims

**Files:**
- Modify: `dots/.config/quickshell/ii/services/HomeAssistant.qml` (delete shim block below)
- Test: install + restart; grep for stale symbols returns nothing; bar/popup still load

- [ ] **Step 1: Delete the shim**

Delete this block from `dots/.config/quickshell/ii/services/HomeAssistant.qml` (top of `Singleton`, before `readonly property string baseUrl`):

```qml
    // Backward-compat shim: mirrors sensors[0] for old UI until Task 5.
    property string state: ""
    property var attributes: ({})
    property string lastUpdated: ""
    property string status: "offline" // "ok" | "unauthorized" | "offline"
```

Delete `mirrorFirstSensor()` (the whole `function mirrorFirstSensor() { … }`) and every line calling `mirrorFirstSensor();` (3 call sites: end of `syncSensors()`, end of `fetchSensor` `onreadystatechange`, end of `callService` `onreadystatechange`). Replace the `callService` 401/offline body accordingly:

```qml
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status !== 200) {
                for (var i = 0; i < sensors.length; i++) sensors[i].status = "offline";
            }
        };
```

Delete the shim function:

```qml
    // Shim for old popup Refresh until Task 5.
    function fetchState() { fetchAll(); }
```

- [ ] **Step 2: Verify no stale callers remain**

Run:

```bash
grep -rn "HomeAssistant\." dots/.config/quickshell/ii/modules/ dots/.config/quickshell/ii/services/
grep -rn "Config.options.homeAssistant.entityId\|Config.options.homeAssistant.displayName\|Config.options.homeAssistant.decimals" dots/.config/quickshell/ii/modules/ii/bar/ || echo "bar clean: no legacy scalars"

```

Review every `HomeAssistant\.` hit: allowed names are `sensors`, `sensorsForModel`, `fetchAll`, `effectiveConfigSensors`, `formatValue(sensor`, `baseUrl`, `token`, `enabled`. The second grep must print `bar clean: no legacy scalars` (Settings/Service legacy fallback reads stay).

- [ ] **Step 3: Install + restart, verify**

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep -E "ERROR" /tmp/opencode/qs-restart.log || echo "no ERROR"

```

Expected: `Configuration Loaded`, `no ERROR`.

- [ ] **Step 4: Commit**

```bash
git add dots/.config/quickshell/ii/services/HomeAssistant.qml
git commit -m "refactor(shell): drop single-entity HomeAssistant shims"
```

---

### Task 6: Settings list editor

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml:283-364` (replace HA section, keep enable/baseUrl/token/interval, replace entity/name/decimals with Repeater + Add)
- Test: install + restart; open Settings, rows exist, add/remove persists

- [ ] **Step 1: Replace HA section**

In `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml`, first add `import Quickshell` to the import block (lines 1-5), then replace lines `283-364` (the whole `ContentSection { icon: "home" … }`) with:

```qml
    ContentSection {
        icon: "home"
        title: Translation.tr("Home Assistant")
        ConfigRow {
            ConfigSwitch {
                buttonIcon: "home"
                text: Translation.tr("Enable Home Assistant widget")
                checked: Config.options.homeAssistant.enable
                onCheckedChanged: {
                    Config.options.homeAssistant.enable = checked;
                }
            }
        }

        MaterialTextArea {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Base URL (e.g. http://192.168.1.50:8123)")
            text: Config.options.homeAssistant.baseUrl
            wrapMode: TextEdit.Wrap
            onTextChanged: {
                Config.options.homeAssistant.baseUrl = text;
            }
        }

        MaterialTextField {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Long-lived access token")
            echoMode: TextInput.Password
            text: KeyringStorage.keyringData?.homeAssistant?.token ?? ""
            onTextChanged: {
                var stored = KeyringStorage.keyringData?.homeAssistant?.token ?? "";
                var next = text.trim();
                if (next !== stored) {
                    KeyringStorage.setNestedField(["homeAssistant", "token"], next);
                }
            }
        }

        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Polling interval (s)")
            value: Config.options.homeAssistant.fetchInterval
            from: 5
            to: 60
            stepSize: 1
            onValueChanged: {
                Config.options.homeAssistant.fetchInterval = value;
            }
        }

        Repeater {
            model: ScriptModel { values: HomeAssistant.effectiveConfigSensors() }
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true

                MaterialTextArea {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Entity ID (e.g. sensor.living_room_temperature)")
                    text: modelData.entityId
                    wrapMode: TextEdit.Wrap
                    onEditingFinished: {
                        if (text !== modelData.entityId) {
                            var copy = HomeAssistant.effectiveConfigSensors().slice();
                            copy[index] = { "entityId": text, "displayName": copy[index].displayName ?? "", "decimals": copy[index].decimals ?? 1 };
                            Config.options.homeAssistant.sensors = copy;
                        }
                    }
                }

                MaterialTextArea {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Display name (empty = use HA name, e.g. Battery)")
                    text: modelData.displayName
                    wrapMode: TextEdit.Wrap
                    onEditingFinished: {
                        if (text !== modelData.displayName) {
                            var copy = HomeAssistant.effectiveConfigSensors().slice();
                            copy[index] = { "entityId": copy[index].entityId, "displayName": text, "decimals": copy[index].decimals ?? 1 };
                            Config.options.homeAssistant.sensors = copy;
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    ConfigSpinBox {
                        Layout.fillWidth: true
                        icon: "123"
                        text: Translation.tr("Value decimals")
                        value: modelData.decimals
                        from: 0
                        to: 3
                        stepSize: 1
                        onValueChanged: {
                            if (value !== modelData.decimals) {
                                var copy = HomeAssistant.effectiveConfigSensors().slice();
                                copy[index] = { "entityId": copy[index].entityId, "displayName": copy[index].displayName ?? "", "decimals": value };
                                Config.options.homeAssistant.sensors = copy;
                            }
                        }
                    }

                    RippleButton {
                        buttonText: Translation.tr("Remove")
                        enabled: HomeAssistant.effectiveConfigSensors().length > 1
                        onClicked: {
                            var copy = HomeAssistant.effectiveConfigSensors().slice().filter((_, i) => i !== index);
                            Config.options.homeAssistant.sensors = copy;
                        }
                    }
                }
            }
        }

        RippleButton {
            Layout.alignment: Qt.AlignLeft
            buttonText: Translation.tr("Add sensor")
            onClicked: {
                var copy = HomeAssistant.effectiveConfigSensors().slice();
                copy.push({ "entityId": "", "displayName": "", "decimals": Config.options.homeAssistant.decimals ?? 1 });
                Config.options.homeAssistant.sensors = copy;
            }
        }
    }
```

`ServicesConfig.qml` imports `qs.services`, `QtQuick`, `QtQuick.Layouts`, and `qs.modules.common.widgets` but **not** `Quickshell`. Task 6 Step 1 adds `import Quickshell` at the top (needed for `ScriptModel`). `Add sensor` always appends `""` (Not configured); duplicates/empties are deduped by `syncSensors()` to one `unconfigured` Sensor — fill in the entityId per row after adding.

- [ ] **Step 2: Install + restart, verify**

```bash
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep -E "ERROR" /tmp/opencode/qs-restart.log || echo "no ERROR"

```

Expected: `Configuration Loaded`, `no ERROR`. Open settings (`qs -p ~/.config/quickshell/ii/settings.qml` or the usual Settings launcher): HA section shows one row for the legacy entity plus `Add sensor`.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml
git commit -m "feat(shell): add HomeAssistant sensor list editor"
```

---

### Task 7: Full manual verification

**Files:** none (verification only)

- [ ] **Step 1: Fresh install + restart**

```bash
git status --short
./setup install-files -f
OLD=$(pgrep qs | head -1); kill $OLD; sleep 2
rm -f /tmp/opencode/qs-restart.log
setsid nohup env qsConfig=ii qs -c ii > /tmp/opencode/qs-restart.log 2>&1 < /dev/null & sleep 3
pgrep -a qs
grep -E "Configuration Loaded" /tmp/opencode/qs-restart.log
grep "\[HA\]" /tmp/opencode/qs-restart.log

```

Expected: `git status` clean, one `qs -c ii` PID, `Configuration Loaded`, at least one `[HA] fetchSensor entity=…` line.

- [ ] **Step 2: Exercise the spec checklist (visual, no code)**

In a running session:

1. Legacy single entity → one pill, same formatting as v1.
2. Add a second entity in Settings, restart bar (config reload), add a real second `entityId`, restart shell → two pills updating independently.
3. Hover the group → popup shows both cards, one `Refresh` refreshes both, per-card `Open in HA` opens distinct `history?entity_id=…` URLs.
4. Change one sensor's decimals → only that pill re-rounds; popup stays raw.
5. `unavailable`/`unknown` → pill `--` + `cloud_off` + no top dot; popup raw text.
6. Wrong token → all pills `warning`; network loss → per-sensor `Offline`.

All six must be visually confirmed; if any fails, do not commit further work — fix in the relevant task above and re-run this task.

- [ ] **Step 3: Confirm committed state**

```bash
git log --oneline -7
git status --short

```

Expected: 6 new commits on `feat/home-assistant-widget` (Tasks 1–6) and clean `git status`.

---

## Self-Review

**Spec coverage:** Config `sensors: []` + legacy fallback → Task 1; service model/sync/fetch/format → Task 2; shim removal → Task 5; Repeater pills + group + BarContent → Task 3; aggregated popup (one Refresh, per-sensor time + Open) → Task 4; full Settings editor → Task 6; error table, compatibility, and testing checklist → Task 7.

**Placeholders:** none — every code step above shows the complete file/block to write, with exact shell commands and expected outputs.

**Type consistency:** `Sensor{entityId: string, displayName: string, decimals: int, state/attributes/lastUpdated/status, currentRequest}` everywhere; `formatValue(raw: string, decimals: var)` in Task 2 used only as `formatValue(sensor.state, sensor.decimals)` in Task 3 (1-arg calls stay valid via the `var` default); `fetchAll()`/`fetchSensor()`/`effectiveConfigSensors()`/`syncSensors()`/`sensorsForModel` consistently named across Tasks 2/3/4/6. Repeater models read `HomeAssistant.sensorsForModel` (never raw `list<Sensor>`).
