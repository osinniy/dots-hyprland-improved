pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import Quickshell
import QtQuick

Singleton {
    id: root

    readonly property string baseUrl: Config.options.homeAssistant.baseUrl
    readonly property bool enabled: Config.options.homeAssistant.enable
    readonly property string token: KeyringStorage.keyringData?.homeAssistant?.token ?? ""

    component Sensor: QtObject {
        required property string entityId
        required property string displayName
        required property int decimals
        required property int popupDecimals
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

    // Serialized polling: one XMLHttpRequest in flight at a time.
    // Parallel requests to the same HA host race inside Qt's
    // XMLHttpRequest/QNetworkAccessManager and can leave some sensors
    // without a DONE callback, so they never update their status.
    property var fetchQueue: []
    property int fetchIndex: 0
    property bool fetching: false
    property bool fetchQueued: false
    property var activeSensor: null
    property var activeXhr: null

    function effectiveConfigSensors(): var {
        var list = Config.options.homeAssistant.sensors ?? [];
        if (list && list.length > 0) return list.slice(0);
        return [{
            "entityId": Config.options.homeAssistant.entityId,
            "displayName": Config.options.homeAssistant.displayName ?? "",
            "decimals": Config.options.homeAssistant.decimals ?? 1,
            "popupDecimals": -1
        }];
    }

    function formatValue(raw: string, decimals: var): string {
        var d = (decimals === undefined || decimals === null) ? 1 : decimals;
        if (isNaN(d)) d = 1;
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

    function syncSensors() {
        var wanted = effectiveConfigSensors();
        var keep = [];
        var seen = [];
        for (var i = 0; i < wanted.length; i++) {
            var w = wanted[i];
            var eidRaw = (w && w.entityId !== undefined && w.entityId !== null) ? String(w.entityId).trim() : "";
            var eid = (eidRaw === "" || eidRaw === "sensor.example") ? "" : eidRaw;
            if (seen.indexOf(eid) !== -1) continue;
            seen.push(eid);
            var existing = null;
            for (var j = 0; j < sensors.length; j++) if (sensors[j].entityId === eid) { existing = sensors[j]; break; }
            if (existing) {
                existing.displayName = w.displayName ?? "";
                existing.decimals = w.decimals ?? 1;
                existing.popupDecimals = w.popupDecimals ?? -1;
                if (eid === "") existing.status = "unconfigured";
                keep.push(existing);
            } else {
                var created = sensorComponent.createObject(root, {
                    "entityId": eid,
                    "displayName": w.displayName ?? "",
                    "decimals": w.decimals ?? 1,
                    "popupDecimals": w.popupDecimals ?? -1,
                    "status": eid === "" ? "unconfigured" : "offline"
                });
                keep.push(created);
            }
        }
        for (var k = 0; k < sensors.length; k++) {
            var old = sensors[k];
            if (keep.indexOf(old) === -1) {
                if (old === activeSensor) {
                    fetchWatchdog.stop();
                    activeSensor = null;
                    activeXhr = null;
                }
                if (old.currentRequest && old.currentRequest.readyState !== XMLHttpRequest.DONE) old.currentRequest.abort();
                old.destroy();
            }
        }
        sensors = keep;
        fetchAll();
    }

    function isLiveSensor(sensor): bool {
        for (var i = 0; i < sensors.length; i++) if (sensors[i] === sensor) return true;
        return false;
    }

    function fetchSensor(sensor) {
        if (!isLiveSensor(sensor)) { fetchNext(); return; }
        if (!sensor.entityId) { sensor.status = "unconfigured"; fetchNext(); return; }
        if (!root.enabled || !KeyringStorage.loaded || !root.token || !root.baseUrl) { fetchNext(); return; }

        if (sensor.currentRequest && sensor.currentRequest.readyState !== XMLHttpRequest.DONE) {
            var previous = sensor.currentRequest;
            // Clear first so the aborted request's callback sees a stale ref.
            sensor.currentRequest = null;
            previous.abort();
        }
        var base = root.baseUrl.replace(/\/$/, "");
        var xhr = new XMLHttpRequest();
        var myXhr = xhr;
        sensor.currentRequest = xhr;
        activeSensor = sensor;
        activeXhr = xhr;
        fetchWatchdog.restart();
        xhr.open("GET", base + "/api/states/" + encodeURIComponent(sensor.entityId));
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (sensor.currentRequest !== myXhr) return; // stale/aborted
            sensor.currentRequest = null;
            activeSensor = null;
            activeXhr = null;
            fetchWatchdog.stop();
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
            } else if (xhr.status === 0) {
                // DONE with status 0 is a network failure (connection
                // refused/unreachable), not an abort: abort() reports UNSENT.
                console.warn("[HomeAssistant] Network error fetching " + sensor.entityId);
                sensor.status = "offline";
            } else {
                console.warn("[HomeAssistant] HTTP " + xhr.status + " fetching " + sensor.entityId);
                sensor.status = "offline";
            }
            fetchNext();
        };
        try {
            xhr.setRequestHeader("Authorization", "Bearer " + root.token);
            xhr.setRequestHeader("Content-Type", "application/json");
        } catch (e) {
            console.error("[HomeAssistant] Failed to set headers: " + e);
            sensor.currentRequest = null;
            activeSensor = null;
            activeXhr = null;
            fetchWatchdog.stop();
            fetchNext();
            return;
        }
        xhr.send();
    }

    function fetchNext() {
        while (fetchIndex < fetchQueue.length) {
            var sensor = fetchQueue[fetchIndex];
            fetchIndex += 1;
            if (isLiveSensor(sensor)) {
                fetchSensor(sensor);
                return;
            }
        }
        fetchQueue = [];
        fetching = false;
        if (fetchQueued) {
            fetchQueued = false;
            fetchAll();
        }
    }

    function fetchAll() {
        if (fetching) {
            fetchQueued = true;
            return;
        }
        fetchQueue = sensors.slice(0);
        fetchIndex = 0;
        fetching = true;
        fetchNext();
    }

    function onFetchWatchdog() {
        var sensor = activeSensor;
        var xhr = activeXhr;
        activeSensor = null;
        activeXhr = null;
        if (!sensor) return;
        sensor.currentRequest = null;
        if (xhr) xhr.abort();
        console.warn("[HomeAssistant] Request timed out, marking offline: " + sensor.entityId);
        sensor.status = "offline";
        fetchNext();
    }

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
            if (xhr.status === 401) {
                for (var i = 0; i < sensors.length; i++) {
                    if (sensors[i].entityId === targetEntityId) { sensors[i].status = "unauthorized"; break; }
                }
            } else if (xhr.status === 0 || (xhr.status >= 500 && xhr.status < 600)) {
                for (var i = 0; i < sensors.length; i++) {
                    if (sensors[i].entityId === targetEntityId) { sensors[i].status = "offline"; break; }
                }
            }
            // 4xx client errors (validation etc.) leave sensor state alone;
            // marking "offline" would misdirect debugging.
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

    // Qt's XMLHttpRequest has no timeout; without a watchdog a hung
    // request (host unreachable) would stall the serialized queue forever.
    Timer {
        id: fetchWatchdog
        interval: 10000
        repeat: false
        onTriggered: onFetchWatchdog()
    }

    Timer {
        interval: Config.options.homeAssistant.fetchInterval * 1000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: fetchAll()
    }
}
