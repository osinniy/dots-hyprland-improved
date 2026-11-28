# Design: Home Assistant Sensor Widget (Quickshell bar)

Date: 2026-11-28
Approach: A — HA service singleton + bar widget, mirroring `Weather`/`Booru` patterns. Polling REST, read-only v1, designed to support multi-sensor grouping and sidebar control later.

## Goal

Display a single numeric Home Assistant sensor in the top bar as icon + value + unit, refreshed by polling every 10 seconds by default. Read-only in v1. Architecture must allow (a) multiple sensors later, including grouped display like system stats, and (b) control actions from the right sidebar later, without reworking the transport.

## Non-goals (v1)

- WebSocket / real-time push updates.
- Multiple entities in the bar.
- Sidebar quick toggles or service calls.
- History graphs, camera/logbook entities, TLS custom-CA handling.
- Any widget placement other than top bar + popup.

## Files to create / modify

Create:
- `dots/.config/quickshell/ii/services/HomeAssistant.qml` — singleton service.
- `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml` — bar widget.
- `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml` — click popup.

Modify:
- `dots/.config/quickshell/ii/modules/common/Config.qml` — add `homeAssistant` JsonObject.
- `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml` — insert bar widget behind enable loader.
- `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml` — add Home Assistant section (enable, baseUrl, entityId, fetchInterval, token via KeyringStorage).

No new shell scripts, no Python helpers. All data via `XMLHttpRequest` in QML (same as `services/Booru.qml`).

## Config shape

```qml
// Config.qml (non-secret, persisted to ~/.config/illogical-impulse/config.json)
property JsonObject homeAssistant: JsonObject {
    property bool enable: false
    property string baseUrl: "http://192.168.1.50:8123"
    property string entityId: "sensor.example"
    property int fetchInterval: 10  // seconds, range 5–60
    property string icon: "thermostat"
}
```

Secret (never in config.json):
- Long-lived access token stored at `KeyringStorage.keyringData.homeAssistant.token` (GNOME Keyring via `secret-tool`), following `Ai.qml` API-key precedent.

## Service: `services/HomeAssistant.qml`

Exposed bindable properties:
- `state: string` — raw HA `state` field from `/api/states/<entity_id>`.
- `attributes: var` — full HA `attributes` object (contains `unit_of_measurement`, `friendly_name`).
- `lastUpdated: string` — HA `last_updated`.
- `entityId: string` — mirrors `Config.options.homeAssistant.entityId`.
- `status: string` — enum: `"ok"`, `"unauthorized"`, `"offline"`.

Behavior:
- `Timer` with `interval = Config.options.homeAssistant.fetchInterval * 1000`, `repeat: true`, `running: enable`. On trigger, if `enable` is false or `baseUrl`/`entityId` empty, skip fetch.
- Fetch: `XMLHttpRequest`, `open("GET", baseUrl + "/api/states/" + entityId)`, headers `Authorization: Bearer <token>` and `Content-Type: application/json`. Abort any pending request before starting a new one (no `XMLHttpRequest.timeout` — it is not implemented in QML/QuickJS).
- On `DONE` + 200: `JSON.parse(responseText)`, set `state`, `attributes`, `lastUpdated`, `status = "ok"`.
- On 401: set `status = "unauthorized"`, keep last value, do not retry until next timer tick.
- On network error/other HTTP: set `status = "offline"`, keep last value.
- On JSON parse error: log to stderr, ignore tick, keep old value.
- Internally keep `entities` as a `list<string>` initialized from single `entityId` so later multi-entity work reuses the same fetch path. v1 fetches only `entities[0]`.

Future hook (implemented but unused by v1 UI):
- `callService(domain, service, entityId, data)` method that POSTs to `{baseUrl}/api/services/{domain}/{service}` with `{"entity_id": entityId, ...data}`. Sidebar toggles can bind to it later without transport changes.

## UI: bar widget + popup

`HomeAssistantBar.qml` (modeled on `weather/WeatherBar.qml`):
- Hidden when `Config.options.homeAssistant.enable == false` (via `Loader { active: ... }` in `BarContent.qml`).
- Layout: `Row` of `MaterialSymbol` (icon from `Config.options.homeAssistant.icon`) + `StyledText`.
- Text: `{state} {unit}` where `unit = attributes.unit_of_measurement ?? ""`. If no value yet, show `"--"`.
- State handling:
  - Numeric value: show as-is (HA already formats; no rounding in v1).
  - Binary (`"on"`/`"off"`): show the string; icon+text use theme accent vs dim.
  - Entity `state == "unavailable"` or `"unknown"`: gray, icon `cloud_off`.
  - Service `status == "unauthorized"`: icon `warning`, text `"--"`, click popup explains token rejected.
  - Service `status == "offline"`: keep last value dimmed and swap icon to `cloud_off`.
- Click (`MouseArea`): opens `HomeAssistantPopup.qml` anchored below bar.

`HomeAssistantPopup.qml` (modeled on `WeatherPopup.qml`):
- Shows `friendly_name` (fallback to `entityId`), value + unit, `last_updated`, and status if not `ok`.
- Buttons: "Refresh now" (calls service fetch immediately), "Open in HA" (`xdg-open {baseUrl}/`).

## Settings UI

New section in `modules/settings/` (same pattern as Weather in `ServicesConfig.qml`):
- Enable switch → `Config.options.homeAssistant.enable`.
- Base URL text field → `baseUrl`.
- Entity ID text field → `entityId`.
- Interval spinbox (5–60) → `fetchInterval`.
- Token password field → writes only to `KeyringStorage.setNestedField(["homeAssistant","token"], value)`; never persisted to config.json.

## Error handling summary

| Condition | `status` | Bar shows | Retry |
|---|---|---|---|
| 200 OK | `ok` | value + unit | next tick |
| 401 | `unauthorized` | warning icon, `--` | next tick (no tight loop) |
| network error/other HTTP | `offline` | last value dimmed + `cloud_off` | next tick |
| entity `unavailable`/`unknown` | `ok` (transport fine) | gray `cloud_off`, `--` | next tick |

Failures must be visible in the bar (icon/color), not silent.

## Testing / verification

No automated test suite exists in this repo. Manual verification:
1. Valid token + running HA → value displays in bar within one interval.
2. Wrong/absent token → `unauthorized` state visible.
3. HA stopped (local net) → `offline` state, last value dimmed.
4. `enable = false` → widget disappears without restarting shell (config reload).
5. No new QML warnings in `qs -c ii` logs; `./diagnose` clean.
6. Timer respected: no more than one request per `fetchInterval` (verify via HA logs).

## v2 hooks (documented, not built)

- Multi-sensor: service already list-shaped; bar can later render `entities` as a cluster like `Resources.qml` (CPU+RAM).
- Sidebar control: `quickToggles/` toggles later bind to `callService()` and to the same `status`/`state` properties.
