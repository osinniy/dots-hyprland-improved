# Design: Home Assistant Multi-Entity Support (Quickshell bar)

Date: 2026-11-29
Approach: A — Sensor objects + shared popup. Extends the v1 widget in `2026-11-28-home-assistant-widget.md`; does not change transport (polling REST per entity), shared auth, or existing value rules.

## Goal

Show N Home Assistant sensors at once: one pill per sensor in the bar, one shared aggregated popup, per-sensor `displayName` + bar `decimals` + popup `popupDecimals` (`-1` = raw), and a full Settings list editor. Migrates the single-entity widget without breaking existing `config.json`.

## Locked decisions

- Bar: one pill per sensor (`Repeater` in `BarContent` group), following the `SysTray` pill pattern.
- Popup: single shared aggregated popup (following `Resources.qml` → one `ResourcesPopup` for many pills), with **one** `Refresh` button calling `fetchAll()`, **one** `Last updated HH:MM:SS` line per sensor, **one** `Open in HA` button per sensor.
- Settings: full list editor (`entityId` / `displayName` / `decimals` rows + add/remove) in `ServicesConfig`.
- Preserved v1 rules: bar value uses `formatValue(state, sensor.decimals)` with `value+unit` (no space); popup value uses `popupDecimals` (`-1` = raw `state`) + `unit`; `ClippedFilledCircularProgress` dot hidden at 0% (`c60f934a`); error glyphs below.

## Non-goals

- WebSocket / real-time push; still polling per `fetchInterval`.
- Sidebar/service toggles (`callService()` remains unused by UI).
- History graphs, camera/logbook entities, TLS custom-CA.
- Placement other than top bar group + shared popup.
- A migration framework or versioned config; only a legacy-empty fallback (see Config).

## Files to create / modify

Create:
- `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantGroup.qml` — group `MouseArea` owning `popupOpen` / `closeArmed` / 2 s close-grace timer, `Repeater` of pills, and the single `HomeAssistantPopup` child (Resources pattern). Pill visual logic stays in `HomeAssistantBar.qml`.

Modify:
- `dots/.config/quickshell/ii/services/HomeAssistant.qml`
- `dots/.config/quickshell/ii/modules/common/Config.qml`
- `dots/.config/quickshell/ii/modules/ii/bar/BarContent.qml`
- `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantBar.qml`
- `dots/.config/quickshell/ii/modules/ii/bar/HomeAssistantPopup.qml`
- `dots/.config/quickshell/ii/modules/settings/ServicesConfig.qml`

## Config shape

Shared fields stay top-level (`enable`, `baseUrl`, `fetchInterval`). Per-sensor entries are objects, mirroring `ai.extraModels` (`list<var>` of objects):

```qml
property JsonObject homeAssistant: JsonObject {
    property bool enable: false
    property string baseUrl: "http://192.168.1.50:8123"
    // Legacy single-entity fallback (read-only; synthesized when sensors is empty):
    property string entityId: "sensor.example"
    property string displayName: ""
    property int decimals: 1
    property int fetchInterval: 10 // seconds, range 5–60
    property list<var> sensors: []
}
```

- Effective sensor list = `sensors` if non-empty, else one synthesized entry `{entityId, displayName, decimals}` from the legacy scalars. The service exposes `effectiveConfigSensors()` for this; `sensors` defaults to empty so old `config.json` keeps its legacy entity. Settings operates on the effective list: on first add/edit/remove it writes the edited copy back into `sensors` (materializing legacy users); legacy keys are never deleted (JsonAdapter ignores unknowns) and remain the upgrade path.
- `decimals` clamped 0–3 in the service (existing clamp moves into `formatValue(raw, decimals)`); `displayName` empty means `friendly_name`.

## Service: `services/HomeAssistant.qml`

Singleton keeps shared state only: `baseUrl`, `token` (KeyringStorage), `enabled`, `fetchInterval`, one `Timer`.

Per-entity runtime (Notifications `component Notif: QtObject` → `list<Notif>` pattern):

```qml
component Sensor: QtObject {
    property string entityId
    property string displayName
    property int decimals
    property string state: ""
    property var attributes: ({})
    property string lastUpdated: ""
    property string status: "offline" // ok | unauthorized | offline
    property var currentRequest: null
}
property list<Sensor> sensors
```

- `syncSensors()`: diff `Config` effective list against `sensors` — create `Sensor` via `Component.createObject` for new `entityId`s, remove missing ones (reassignment rebinds `Repeater` via `sensorsForModel`). Called on `Component.onCompleted` and when the config list changes.
- `fetchAll()` / `fetchSensor(sensor)`: serialized queue (one `XMLHttpRequest` in flight at a time, 10 s watchdog, `fetchQueued` coalescing) so parallel Qt XHR races cannot leave sensors stuck. `fetchSensor` keeps the v1 guards (`enabled`, keyring loaded, token, `baseUrl`/`entityId`), aborts only that sensor's `currentRequest`, then `GET {baseUrl}/api/states/{entityId}` with bearer headers. On `200`: `state`/`attributes`/`lastUpdated`/`status="ok"` on that sensor. On `401`: `status="unauthorized"` on that sensor (shared token → effectively all sensors; each sensor records it independently). On network failure (`status 0`) or other HTTP: that sensor `status="offline"`, last value kept.
- `Timer` (`fetchInterval*1000`, `running: enabled`, `triggeredOnStart`) calls `fetchAll()`; Keyring `onLoadedChanged`/`onDataChanged` also call `fetchAll()`. At most one in-flight request per sensor.
- `formatValue(raw: string, decimals: int)`: `parseFloat` → `toFixed(clamp(decimals,0,3))`, passthrough on `NaN`, `NaN` decimals fall back to 1. Bar passes `sensor.decimals`; popup passes `sensor.popupDecimals` (`-1` = raw `state`).
- `callService(domain, service, targetEntityId, data)`: unused by UI; on `401` marks that sensor `unauthorized`, on network failure/`5xx` marks `offline`; `4xx` client errors leave sensor state unchanged.

## UI: bar pills + shared popup

### `BarContent.qml`

Replace the single `Loader { HomeAssistantBar {} }` with `Loader { active: enable; BarGroup { HomeAssistantGroup {} } }`. Width derives from the group's `Repeater` content, inside the middle `Row` (`BarContent.qml:102`).

### `HomeAssistantGroup.qml` (new)

`MouseArea { hoverEnabled: !Config.options.bar.tooltips.clickToShow }` owning `popupOpen`, `closeArmed`, and the 2 s `closeTimer` close-grace (moved from `HomeAssistantBar.qml`). Leaving the bar while hover-open restarts the grace timer so the cursor can cross the bar→popup gap; entering the popup calls `holdPopup()` (stops timer, sets `closeArmed`). Contains a `RowLayout`/`Row` with:

```qml
Repeater {
    model: ScriptModel { values: HomeAssistant.sensorsForModel }
    delegate: HomeAssistantBar {
        required property var modelData
        sensor: modelData
    }
}
```

plus one `HomeAssistantPopup { hoverTarget: root; active: (hoverTarget && hoverTarget.containsMouse) || (hoverTarget && hoverTarget.popupOpen) || (hoverTarget && hoverTarget.closeArmed) || (hoverTarget && hoverTarget.hoverGrace) }` where `hoverGrace` is `closeTimer.running`. Click toggles `popupOpen` (pin) for the whole group. One popup open at a time is intrinsic (single child).

### `HomeAssistantBar.qml` (pill)

Root changes `MouseArea` → `Item` (group `MouseArea` handles hover/click). Declares `required property var sensor`. All bindings are per-sensor:

- `displayText`: `unauthorized`/empty/`unavailable`/`unknown` → `"--"`; else `formatValue(sensor.state, sensor.decimals) + unit` (no space).
- `displayIcon`/`isError`/`progressValue`: same expressions as v1 but reading `sensor.status/state/attributes`; `progressValue` 0% hides the arc (shared-widget fix), non-percent → `1`, percent (`%`/battery) → `raw/100` clamped 0–1.
- Visual stack unchanged: `ClippedFilledCircularProgress` (size 20, `lineWidth: unsharpen`) with centered `MaterialSymbol`, followed by `StyledText`.

### `HomeAssistantPopup.qml` (aggregated)

Single `StyledPopup`; `hovered` + `onHoveredChanged` close logic unchanged (now bound to the group's `closeArmed`). Per-open-button hover is tracked with `overOpenCount` (reset on `!active`). Content: `Flow` (wraps after 4 cards per line, 180 px cards) with a `Repeater` over `HomeAssistant.sensorsForModel`; each card row shows:

1. icon (`Icons.getHomeAssistantIcon(sensor.attributes…)`), name (`sensor.displayName.trim() ? … : sensor.attributes?.friendly_name ?? sensor.entityId`),
2. value card: `Not configured` for empty/`sensor.example` entityId (bar pill also reads `Not configured`, `Open in HA` hidden), else `popupDecimals` (`-1` = raw `state`) + `unit`, or per-sensor `Token rejected — check Settings` / `Offline` / raw `unavailable`/`unknown` with v1 precedence (`unauthorized` → `offline` → `unavailable`/`unknown`),
3. `Last updated HH:MM:SS` from `sensor.lastUpdated` (empty on `NaN`),
4. `Open in HA` button for that sensor (hidden when `baseUrl` is empty; otherwise `{baseUrl}/history?entity_id={sensor.entityId}`, then closes the group's popup).

Footer: **one** `Refresh` button → `HomeAssistant.fetchAll()`. Both buttons keep `colSurfaceContainerHigh` / hover / ripple, and their `hovered` flags continue to count toward popup `hovered`.

## Settings: `ServicesConfig.qml`

HA section keeps `enable` switch, `baseUrl`, `token` (committed on `editingFinished`, not per keystroke), `fetchInterval` as-is. The single `entityId`/`displayName`/`decimals` controls become a `Repeater` over the effective sensor list (`HomeAssistant.effectiveConfigSensors()`): one row per sensor with entity-id text field, display-name text field, bar `ConfigSpinBox` decimals (0–3), popup `ConfigSpinBox` decimals (`-1` = raw), and a delete button; plus an `Add sensor` button that appends `{entityId: "", displayName: "", decimals: Config…decimals, popupDecimals: -1}` (empty = "Not configured"). A hint notes the 3–4 sensor recommendation, that legacy `config.json` scalars are ignored once `sensors` is non-empty, and that empty rows collapse to one pill. Every add/edit/remove writes the whole edited copy back into `Config.options.homeAssistant.sensors` (push/filter idiom) so `Repeater` and `FileView` debounce persist them. No new widget file; the editor is inline in the section.

## Error handling

| Condition | Per-sensor `status` | Pill | Popup card |
|---|---|---|---|
| `200` + numeric state | `ok` | formatted value + icon | formatted (`popupDecimals`) or raw value + unit, time, Open button |
| `200` + `unavailable`/`unknown` | `ok` | `--`, `cloud_off`, muted, progress 0 | raw state string |
| empty / `sensor.example` entityId | `unconfigured` (no fetch) | `Not configured`, `cloud_off`, muted | `Not configured`, no Open button |
| `401` (bad token) | `unauthorized` | `warning`, `--` | `Token rejected — check Settings` |
| network/other HTTP | `offline` (that sensor; others unchanged) | last value dimmed + `cloud_off` (`--` if no value) | `Offline` |
| JSON parse error | unchanged | unchanged | unchanged (console error, next tick) |

Failures stay visible per pill/card; no global offline state.

## Migration / compatibility

Old `config.json` (legacy scalars only): `syncSensors` synthesizes one sensor; pill, popup, and polling behave exactly as v1. New installs write `sensors` on first Settings edit; legacy keys remain untouched. No `entityId: string` → list type-break on an existing key.

## Testing / verification

No automated suite (repo has none). Manual, after `install-files -f` + `qs -c ii` restart:

1. Single legacy entity → one pill, same value/format as v1 (bar decimals, popup raw by default, no space).
2. Two entities (e.g. `sensor.battery` + temperature) → two pills updating independently; shared popup shows both cards, one Refresh refreshes both, per-sensor Open buttons open distinct history URLs. Hover-open: cursor can cross from bar to popup (2 s grace) and hold the popup on its buttons; click pins it.
3. Per-sensor decimals/name: change one sensor's `decimals` → its bar pill only re-rounds; change `popupDecimals` → its popup card only re-rounds.
4. `unavailable`/`unknown` (mock or real) → pill `--`/`cloud_off`/0% head-dot gone; popup card raw text. Five+ sensors wrap to a second popup row instead of going off-screen.
5. `401` → all pills `warning`; network loss on one sensor (or HA down) → per-sensor `Offline` without clearing the others.
6. Settings: add/remove/rename rows persists after restart; `enable=false` hides the group without restart.
7. Logs: `Configuration Loaded`, no `Cannot assign`/`Type … unavailable` QML errors; no token-length or per-keystroke secret-tool spam in logs; `./diagnose` clean.
