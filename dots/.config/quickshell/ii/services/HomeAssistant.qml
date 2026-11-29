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

    function triggerListChange() {
        sensors = sensors.slice(0);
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
            } else {
                sensor.status = "offline";
            }
            mirrorFirstSensor();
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
