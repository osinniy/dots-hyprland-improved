# Home Assistant Sensor Widget Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Display a single Home Assistant numeric sensor in the Quickshell top bar as icon + value + unit, polled over REST every 10s, read-only in v1.

**Architecture:** New singleton `services/HomeAssistant.qml` polls `GET /api/states/<entity_id>` via `XMLHttpRequest` on a `Timer`, exposing bindable `state`/`attributes`/`status`; config (non-secret) lives in `Config.qml` (`config.json`), token lives in `KeyringStorage` (keyring). Bar widget + popup bind directly to the service; Settings UI edits config + token.

**Tech Stack:** Quickshell QML (`QtQuick`, `Quickshell`, `Quickshell.Io`), `XMLHttpRequest`, GNOME Keyring via `secret-tool`, no new scripts or dependencies.

---

## File structure

| File | Responsibility |
|---|---|
| `dots/.config/quickshell/ii/modules/common/Config.qml` (modify) | Add `homeAssistant` JsonObject (enable, baseUrl, entityId, fetchInterval, icon) |
| `dots/.config/quickshell/ii/services/HomeAssistant.qml` (create) | Singleton: polling, state parsing, `fetchState()`, `callService()` (unused in v1 UI), status handling |
| `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml` (create) | Bar widget: icon + value+unit, click popup, error-state rendering |
| `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml` (create) | Popup: friendly name, value, last_updated, Refresh / Open in HA buttons |
| `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml` (modify) | Insert HomeAssistant bar widget behind enable loader (after Weather) |
| `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml` (modify) | Settings section: enable/url/entity/interval + token field writing to KeyringStorage |

Dev loop for every task: edit `dots/` → run `./setup install-files` → restart shell (`pkill quickshell`, Hyprland `execs.lua` restarts it) → verify in bar/logs. No tests exist in this repo; verification is manual + log inspection.

### Task 1: Add config schema for Home Assistant

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/common/Config.qml:579-588` (before `wallpaperSelector`)

- [ ] **Step 1: Add the `homeAssistant` JsonObject**

Insert after the `updates` block (lines 579-584) and before `property JsonObject wallpaperSelector:`:

```qml
            property JsonObject homeAssistant: JsonObject {
                property bool enable: false
                property string baseUrl: "http://192.168.1.50:8123"
                property string entityId: "sensor.example"
                property int fetchInterval: 10 // seconds, range 5-60
                property string icon: "thermostat"
            }
            property JsonObject wallpaperSelector: JsonObject {
```

The `wallpaperSelector` line and everything after it stays unchanged.

- [ ] **Step 2: Install files and verify config loads**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
pgrep -af quickshell
```
Expected: `install-files` exits 0; `pgrep` shows a `quickshell` process running again with no errors in shell logs (run `qs -c ii` logs or check bar still renders).

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/common/Config.qml
git commit -m "feat(shell): add homeAssistant config schema"
```

### Task 2: Create the HomeAssistant service singleton

**Files:**
- Create: `dots/.config/quickshell/ii/services/HomeAssistant.qml`

- [ ] **Step 1: Write the service**

```qml
pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import Quickshell
import QtQuick

Singleton {
    id: root

    property string state: ""
    property var attributes: ({})
    property string lastUpdated: ""
    property string status: "offline" // "ok" | "unauthorized" | "offline"

    readonly property string baseUrl: Config.options.homeAssistant.baseUrl
    readonly property string entityId: Config.options.homeAssistant.entityId
    readonly property bool enabled: Config.options.homeAssistant.enable

    // List-shaped for future multi-sensor work; v1 fetches only index 0.
    property list<string> entities: [Config.options.homeAssistant.entityId]

    onEntityIdChanged: {
        entities = [entityId];
    }

    readonly property string token: KeyringStorage.keyringData?.homeAssistant?.token ?? ""

    property var currentRequest: null

    function fetchState() {
        if (!root.enabled) return;
        if (!root.baseUrl || !root.entityId) return;

        if (root.currentRequest) {
            root.currentRequest.abort();
        }

        var xhr = new XMLHttpRequest();
        root.currentRequest = xhr;
        xhr.open("GET", root.baseUrl + "/api/states/" + root.entityId);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status === 200) {
                try {
                    var parsed = JSON.parse(xhr.responseText);
                    root.state = parsed.state ?? "";
                    root.attributes = parsed.attributes ?? {};
                    root.lastUpdated = parsed.last_updated ?? "";
                    root.status = "ok";
                } catch (e) {
                    console.error("[HomeAssistant] Failed to parse response: " + e);
                }
            } else if (xhr.status === 401) {
                root.status = "unauthorized";
            } else {
                root.status = "offline";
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

    // Implemented for future sidebar toggles; unused by v1 UI.
    function callService(domain, service, targetEntityId, data) {
        if (!root.enabled || !root.baseUrl) return;
        var body = { entity_id: targetEntityId };
        if (data) {
            for (var k in data) {
                body[k] = data[k];
            }
        }
        var xhr = new XMLHttpRequest();
        xhr.open("POST", root.baseUrl + "/api/services/" + domain + "/" + service);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status !== 200) {
                root.status = "offline";
            }
        };
        xhr.setRequestHeader("Authorization", "Bearer " + root.token);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(JSON.stringify(body));
    }

    Component.onCompleted: {
        KeyringStorage.fetchKeyringData();
        fetchState();
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            fetchState();
        }
        function onDataChanged() {
            fetchState();
        }
    }

    Timer {
        interval: Config.options.homeAssistant.fetchInterval * 1000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.fetchState()
    }
}
```

- [ ] **Step 2: Install and verify the service loads without errors**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
pgrep -af quickshell
```
Expected: quickshell restarts, no `HomeAssistant` errors in logs. With default config (`enable: false`, placeholder entity), no requests are sent.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/services/HomeAssistant.qml
git commit -m "feat(shell): add HomeAssistant polling service"
```

### Task 3: Create the bar widget

**Files:**
- Create: `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml`

- [ ] **Step 1: Write the bar widget**

```qml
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

    property string displayText: {
        if (HomeAssistant.status === "unauthorized") return "--";
        if (!HomeAssistant.state || HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown") return "--";
        var unit = HomeAssistant.attributes?.unit_of_measurement ?? "";
        return unit ? (HomeAssistant.state + " " + unit) : HomeAssistant.state;
    }

    property string displayIcon: {
        if (HomeAssistant.status === "unauthorized") return "warning";
        if (HomeAssistant.status === "offline") return "cloud_off";
        if (HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown") return "cloud_off";
        return Config.options.homeAssistant.icon;
    }

    property bool isError: HomeAssistant.status !== "ok" || HomeAssistant.state === "unavailable" || HomeAssistant.state === "unknown"

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent

        MaterialSymbol {
            fill: 0
            text: root.displayIcon
            iconSize: Appearance.font.pixelSize.large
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
    }
}
```

Notes: `hoverEnabled` mirrors `WeatherBar.qml` so `StyledPopup.hoverTarget` can track `containsMouse`; `HomeAssistant`/`Appearance`/`Config` resolve via `qs.services`/`qs.modules.common` imports, same as `WeatherBar.qml`.

- [ ] **Step 2: Install and verify no load errors (widget not yet wired in)**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
pgrep -af quickshell
```
Expected: quickshell restarts with no QML errors for `HomeAssistantBar.qml` (file is not instantiated yet, so no visual change).

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml
git commit -m "feat(shell): add HomeAssistant bar widget"
```

### Task 4: Create the popup

**Files:**
- Create: `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml`

- [ ] **Step 1: Write the popup**

```qml
import qs.services
import qs.modules.common
import qs.modules.common.widgets

import Quickshell
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 5

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 6

            MaterialSymbol {
                fill: 0
                font.weight: Font.Medium
                text: Config.options.homeAssistant.icon
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSurfaceVariant
            }

            StyledText {
                text: HomeAssistant.attributes?.friendly_name ?? Config.options.homeAssistant.entityId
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
                return unit ? (HomeAssistant.state + " " + unit) : HomeAssistant.state;
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            text: Translation.tr("Last updated: %1").arg(HomeAssistant.lastUpdated)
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
                onClicked: Quickshell.execDetached(["xdg-open", Config.options.homeAssistant.baseUrl + "/"])
            }
        }
    }
}
```

- [ ] **Step 2: Install and verify no load errors**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
pgrep -af quickshell
```
Expected: quickshell restarts, no QML errors.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml
git commit -m "feat(shell): add HomeAssistant popup"
```

### Task 5: Wire the widget into the bar

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml:332-341`

- [ ] **Step 1: Insert the HomeAssistant loader after Weather**

Replace the Weather loader block (lines 332-340) with:

```qml
            // Weather
            Loader {
                Layout.leftMargin: 4
                active: Config.options.bar.weather.enable

                sourceComponent: BarGroup {
                    WeatherBar {}
                }
            }

            // Home Assistant
            Loader {
                Layout.leftMargin: 4
                active: Config.options.homeAssistant.enable

                sourceComponent: BarGroup {
                    HomeAssistantBar {}
                }
            }
```

- [ ] **Step 2: Install and verify**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
pgrep -af quickshell
```
Expected: quickshell restarts, bar renders unchanged (widget hidden while `enable` is false).

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml
git commit -m "feat(shell): wire HomeAssistant widget into bar"
```

### Task 6: Add Settings UI

**Files:**
- Modify: `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml:232-278` (after Weather `ContentSection`)

- [ ] **Step 1: Add the Home Assistant settings section**

Append after the closing `}` of the Weather `ContentSection` (line 277) and before the final `}` of the file (line 278):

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

        MaterialTextArea {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Entity ID (e.g. sensor.living_room_temperature)")
            text: Config.options.homeAssistant.entityId
            wrapMode: TextEdit.Wrap
            onTextChanged: {
                Config.options.homeAssistant.entityId = text;
            }
        }

        MaterialTextArea {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Long-lived access token")
            echoMode: TextInput.Password
            text: KeyringStorage.keyringData?.homeAssistant?.token ?? ""
            wrapMode: TextEdit.Wrap
            onTextChanged: {
                if (text.length > 0) {
                    KeyringStorage.setNestedField(["homeAssistant", "token"], text);
                }
            }
        }

        MaterialTextArea {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Icon name (Material Symbol, e.g. thermostat)")
            text: Config.options.homeAssistant.icon
            wrapMode: TextEdit.Wrap
            onTextChanged: {
                Config.options.homeAssistant.icon = text;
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
    }
```

Note: token is only written to `KeyringStorage` (keyring); it never goes into `config.json`.

- [ ] **Step 2: Install and verify Settings loads**

Run:
```bash
./setup install-files
pkill quickshell
sleep 2
qs -p settings.qml &
sleep 2
pkill -f settings || true
```
Expected: Settings opens, Home Assistant section appears below Weather, no QML errors.

- [ ] **Step 3: Commit**

```bash
git add dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml
git commit -m "feat(shell): add Home Assistant settings section"
```

### Task 7: End-to-end verification

**Files:** none (verification only)

- [ ] **Step 1: Configure a real instance**

Set in Settings (`qs -p settings.qml`): enable on, `baseUrl` to your `http://192.168.x.x:8123`, `entityId` to a real sensor, paste a long-lived access token (HA profile → Security → Long-lived access tokens), interval 10s. Then:
```bash
./setup install-files
pkill quickshell
sleep 2
```
Expected: bar shows `thermostat` (or configured) icon + `{state} {unit}` within one interval.

- [ ] **Step 2: Run the verification matrix**

1. Valid token → value displays.
2. Wrong token → bar shows `warning` + `--`; popup shows "Token rejected".
3. HA stopped (local net) → bar shows last value dimmed + `cloud_off`.
4. Entity `unavailable` → bar shows `--` + `cloud_off`.
5. Set `enable: false` in Settings → widget disappears without shell restart.
6. HA logs show at most one request per 10s interval.

Each case: observe the bar/popup and HA logs; all must match the spec error table.

- [ ] **Step 3: Run diagnostics**

```bash
./diagnose
```
Expected: `./diagnose` completes; `diagnose.result` shows no new QML errors for HomeAssistant files. ( `./diagnose` is interactive for upload; skip upload, just confirm it completes.)

- [ ] **Step 4: Commit (only if a fix was needed)**

```bash
git add dots/
git commit -m "fix(shell): HomeAssistant widget verification fixes"
```
If no fix was needed, skip this step.
