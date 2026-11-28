pragma Singleton

// From https://github.com/caelestia-dots/shell (GPLv3)

import Quickshell
import qs.services

Singleton {
    id: root

    function getBatteryIcon(percentage: int): string {
        if (percentage >= 93) return "battery_android_full";
        if (percentage >= 78) return "battery_android_6";
        if (percentage >= 64) return "battery_android_5";
        if (percentage >= 50) return "battery_android_4";
        if (percentage >= 35) return "battery_android_3";
        if (percentage >= 21) return "battery_android_2";
        if (percentage >= 7) return "battery_android_1";
        return "battery_android_0";
    }

    function getBluetoothDeviceMaterialSymbol(systemIconName: string): string {
        if (systemIconName.includes("headset") || systemIconName.includes("headphones"))
            return "headphones";
        if (systemIconName.includes("audio"))
            return "speaker";
        if (systemIconName.includes("phone"))
            return "smartphone";
        if (systemIconName.includes("mouse"))
            return "mouse";
        if (systemIconName.includes("keyboard"))
            return "keyboard";
        return "bluetooth";
    }

    function getNetworkMaterialSymbol() {
        if (Network.ethernet) return "lan";
        if (Network.wifiEnabled && Network.wifiStatus === "connected") {
            const strength = Network.active?.strength ?? 0
            if (strength > 83) return "signal_wifi_4_bar";
            if (strength > 67) return "network_wifi";
            if (strength > 50) return "network_wifi_3_bar";
            if (strength > 33) return "network_wifi_2_bar";
            if (strength > 17) return "network_wifi_1_bar";
            return "signal_wifi_0_bar"
        } else {
            if (Network.wifiStatus === "connecting") return "signal_wifi_statusbar_not_connected";
            if (Network.wifiStatus === "disconnected") return "wifi_find";
            if (Network.wifiStatus === "disabled") return "signal_wifi_off";
            return "signal_wifi_bad";
        }
    }

    readonly property var weatherIconMap: ({
        "113": "clear_day",
        "116": "partly_cloudy_day",
        "119": "cloud",
        "122": "cloud",
        "143": "foggy",
        "176": "rainy",
        "179": "rainy",
        "182": "rainy",
        "185": "rainy",
        "200": "thunderstorm",
        "227": "cloudy_snowing",
        "230": "snowing_heavy",
        "248": "foggy",
        "260": "foggy",
        "263": "rainy",
        "266": "rainy",
        "281": "rainy",
        "284": "rainy",
        "293": "rainy",
        "296": "rainy",
        "299": "rainy",
        "302": "weather_hail",
        "305": "rainy",
        "308": "weather_hail",
        "311": "rainy",
        "314": "rainy",
        "317": "rainy",
        "320": "cloudy_snowing",
        "323": "cloudy_snowing",
        "326": "cloudy_snowing",
        "329": "snowing_heavy",
        "332": "snowing_heavy",
        "335": "snowing",
        "338": "snowing_heavy",
        "350": "rainy",
        "353": "rainy",
        "356": "rainy",
        "359": "weather_hail",
        "362": "rainy",
        "365": "rainy",
        "368": "cloudy_snowing",
        "371": "snowing",
        "374": "rainy",
        "377": "rainy",
        "386": "thunderstorm",
        "389": "thunderstorm",
        "392": "thunderstorm",
        "395": "snowing"
    })

    
    function getWeatherIcon(code) {
        const key = String(code)
        if (weatherIconMap.hasOwnProperty(key)) {
            return weatherIconMap[key]
        }
    }

    readonly property var mdiToMaterialMap: ({
        "thermometer": "thermostat",
        "thermometer-celsius": "thermostat",
        "thermometer-fahrenheit": "thermostat",
        "thermometer-water": "thermostat",
        "thermometer-line": "thermostat",
        "battery": "battery_android_full",
        "battery-full": "battery_android_full",
        "battery-100": "battery_android_full",
        "battery-90": "battery_android_6",
        "battery-80": "battery_android_6",
        "battery-70": "battery_android_5",
        "battery-60": "battery_android_5",
        "battery-50": "battery_android_4",
        "battery-medium": "battery_android_4",
        "battery-40": "battery_android_3",
        "battery-30": "battery_android_3",
        "battery-20": "battery_android_2",
        "battery-low": "battery_android_2",
        "battery-10": "battery_android_1",
        "battery-charging": "battery_charging_full",
        "battery-positive": "battery_android_0",
        "lightbulb": "lightbulb",
        "lightbulb-on": "lightbulb",
        "home": "home",
        "home-automation": "home",
        "water": "water_drop",
        "water-drop": "water_drop",
        "water-percent": "humidity",
        "humidity": "humidity",
        "power": "power",
        "power-plug": "power",
        "power-socket": "power",
        "fan": "mode_fan",
        "weather-sunny": "clear_day",
        "weather-night": "dark_mode",
        "weather-cloudy": "cloud",
        "weather-rainy": "rainy",
        "weather-snowy": "snowing",
        "weather-windy": "air",
        "car": "directions_car",
        "car-connected": "directions_car",
        "door-open": "door_open",
        "door-closed": "door_closed",
        "washing-machine": "local_laundry_service"
    })

    function getHomeAssistantIcon(mdiIcon: string, deviceClass: string, fallback: string): string {
        var raw = (mdiIcon ?? "").toString().trim();
        if (raw.startsWith("mdi:")) {
            raw = raw.slice(4);
        }
        if (raw && root.mdiToMaterialMap.hasOwnProperty(raw)) {
            return root.mdiToMaterialMap[raw];
        }
        if (raw.startsWith("battery-charging")) return "battery_charging_full";
        if (raw.startsWith("battery-")) {
            var num = parseInt(raw.replace("battery-", ""), 10);
            if (!isNaN(num)) {
                if (num >= 93) return "battery_android_full";
                if (num >= 78) return "battery_android_6";
                if (num >= 64) return "battery_android_5";
                if (num >= 50) return "battery_android_4";
                if (num >= 35) return "battery_android_3";
                if (num >= 21) return "battery_android_2";
                if (num >= 7) return "battery_android_1";
                return "battery_android_0";
            }
        }
        var dc = (deviceClass ?? "").toString().trim();
        if (dc === "battery") return "battery_android_full";
        if (dc === "temperature") return "thermostat";
        if (dc === "humidity") return "humidity";
        if (dc === "power" || dc === "energy") return "power";
        return fallback ?? "home";
    }
}
