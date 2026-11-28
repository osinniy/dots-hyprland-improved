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
    readonly property string displayName: Config.options.homeAssistant.displayName ?? ""
    readonly property bool enabled: Config.options.homeAssistant.enable

    // List-shaped for future multi-sensor work; v1 fetches only index 0.
    property list<string> entities: [Config.options.homeAssistant.entityId]

    onEntityIdChanged: {
        entities = [entityId];
    }

    readonly property string token: KeyringStorage.keyringData?.homeAssistant?.token ?? ""

    readonly property int decimals: Config.options.homeAssistant.decimals ?? 1

    function formatValue(raw: string): string {
        var decimals = root.decimals ?? 1;
        if (decimals < 0) decimals = 0;
        if (decimals > 3) decimals = 3;
        var n = parseFloat(raw);
        if (isNaN(n)) return raw;
        return n.toFixed(decimals);
    }

    property var currentRequest: null

    function fetchState() {
        if (!root.enabled) return;
        if (!KeyringStorage.loaded) return;
        if (!root.token) return;
        if (!root.baseUrl || !root.entityId) return;
        console.info("[HA] fetchState triggered status=" + root.status + " tokenLen=" + root.token.length);

        if (root.currentRequest && root.currentRequest.readyState !== XMLHttpRequest.DONE) {
            root.currentRequest.abort();
        }

        var targetEntity = (root.entities && root.entities.length > 0) ? root.entities[0] : root.entityId;
        if (!targetEntity) return;
        var base = root.baseUrl.replace(/\/$/, "");

        var xhr = new XMLHttpRequest();
        root.currentRequest = xhr;
        xhr.open("GET", base + "/api/states/" + encodeURIComponent(targetEntity));
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            root.currentRequest = null;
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
                console.info("[HA] fetchState 401 tokenLen=" + root.token.length);
                root.status = "unauthorized";
            } else {
                console.info("[HA] fetchState status=" + xhr.status + " tokenLen=" + root.token.length);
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
        var base = root.baseUrl.replace(/\/$/, "");
        var xhr = new XMLHttpRequest();
        xhr.open("POST", base + "/api/services/" + domain + "/" + service);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status !== 200) {
                root.status = "offline";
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

    Component.onCompleted: {
        KeyringStorage.fetchKeyringData();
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
