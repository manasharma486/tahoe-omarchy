pragma Singleton
pragma ComponentBehavior: Bound

// Derived from lickintosh src/services/WeatherState.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// tahoe-shell: location is opt-in, see reload().
import QtQuick
import Quickshell

Singleton {
    id: root

    reloadableId: "weatherState"

    property bool available: false
    property string city: ""
    property string loc: ""

    property real tempC: 0
    property real feelsLikeC: 0
    property string description: ""
    property int weatherCode: 0
    property int humidity: 0
    property real windSpeed: 0
    property string sunrise: ""
    property string sunset: ""

    property bool isDay: true
    property var forecast: []
    property var hourly: []

    readonly property string iconFile: root._iconFor(root.weatherCode)

    readonly property string kind: root._kindFor(root.weatherCode, root.isDay)

    function _kindFor(code, day) {
        if (code === 0 || code === 1) return day ? "sun" : "moon"
        if (code === 2) return day ? "partly" : "partlyNight"
        if (code === 45 || code === 48) return "fog"
        if (code >= 51 && code <= 67) return "rain"
        if (code >= 80 && code <= 82) return "rain"
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow"
        if (code === 95 || code === 96 || code === 99) return "storm"
        return "cloud"
    }

    function _iconFor(code) {
        if (code === 0 || code === 1) return "weather/sun.svg"
        if (code === 2) return "weather/cloud-sun.svg"
        if (code === 3 || code === 45 || code === 48) return "weather/clouds.svg"
        if (code === 51 || code === 53 || code === 55 || code === 56 || code === 57) return "notch/cloud-drizzle.svg"
        if (code >= 61 && code <= 67) return "weather/cloud-rain.svg"
        if (code === 80 || code === 81 || code === 82) return "weather/cloud-rain.svg"
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "weather/cloud-snow.svg"
        if (code === 95 || code === 96 || code === 99) return "notch/cloud-lightning.svg"
        return "weather/clouds.svg"
    }

    function openSettings() {
        if (NotifService.centerOpened)
            Quickshell.execDetached([SettingsLauncher.binDir + "/tahoe-shell", "ipc", "notifcenter", "close"])
        SettingsLauncher.open("WeatherPage")
    }

    function coordinates(input) {
        const parts = String(input).split(",")
        if (parts.length !== 2) return ""
        const result = []
        for (let i = 0; i < 2; ++i) {
            const n = parts[i].trim()
            if (!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/.test(n) || Math.abs(Number(n)) > (i ? 180 : 90)) return ""
            result.push(String(Number(Number(n).toFixed(6))))
        }
        return result.join(",")
    }
    function searchUrl(query) {
        return "https://geocoding-api.open-meteo.com/v1/search?count=10&format=json&name=" + encodeURIComponent(query)
    }

    // Timing, in milliseconds. Ages are wall-clock differences checked from a
    // tick, because a Timer does not advance while the machine is suspended.
    property int refreshMs: 3600000       // normal refresh interval
    property int refreshMarginMs: 300000  // how long past refreshMs the data still counts as current
    property int staleMs: 21600000        // older data is dropped instead of shown
    property int retryMinMs: 15000        // first retry after a transient failure
    property int retryMaxMs: 300000       // cap of the doubling retry delay
    property int tickMs: 30000            // how often the ages are checked

    // Date.now() of the last successful forecast, 0 when there is none.
    property real updatedAt: 0
    // True while the first hourly entry can be called "now".
    readonly property bool current: available && error === "" && Math.abs(_now - updatedAt) <= refreshMs + refreshMarginMs

    readonly property string _cfgLoc: ShellConfig.options.widgets.weatherLocation.trim()
    readonly property string _cfgCity: ShellConfig.options.widgets.weatherCity.trim()
    readonly property bool _cfgIp: ShellConfig.options.widgets.weatherIpLocation
    readonly property bool needsLocation: ShellConfig.ready && !_cfgLoc && !_cfgCity && !_cfgIp
    readonly property string _cfgKey: JSON.stringify([_cfgLoc, _cfgCity, _cfgIp, ShellConfig.ready])
    property string error: ""
    // "" without an error, "location" when the saved location must be edited
    // (never retried automatically), "network" for a transient failure.
    property string errorKind: ""
    readonly property bool loading: lookup.busy || forecastRequest.busy

    property real _now: 0        // wall clock at the last tick or update
    property int _retryDelay: 0  // current backoff delay, 0 when not backing off
    // The location being fetched. It becomes loc/city only with its forecast.
    property string _pendingLoc: ""
    property string _pendingCity: ""

    on_CfgKeyChanged: {
        // cancel() detaches the request, so a reply for the old location is dropped.
        lookup.cancel()
        forecastRequest.cancel()
        _resetBackoff()
        _setError("", "")
        _pendingLoc = ""
        _pendingCity = ""
        loc = ""
        city = ""
        _clearWeather()
        Qt.callLater(root.reload)
    }

    function _setError(kind, message) {
        error = message
        errorKind = message ? kind : ""
    }
    function _resetBackoff() {
        retryTimer.stop()
        _retryDelay = 0
    }
    function _fail(kind, message) {
        _pendingLoc = ""
        _pendingCity = ""
        _setError(kind, message)
        if (kind !== "network") { _resetBackoff(); return }
        _retryDelay = _retryDelay > 0 ? Math.min(_retryDelay * 2, retryMaxMs) : retryMinMs
        retryTimer.restart()
    }
    function _clearWeather() {
        available = false
        updatedAt = 0
        tempC = 0
        feelsLikeC = 0
        description = ""
        weatherCode = 0
        humidity = 0
        windSpeed = 0
        sunrise = ""
        sunset = ""
        isDay = true
        forecast = []
        hourly = []
    }

    // Automatic refresh. Nothing is requested before the config is read, without
    // a saved location, or after an error that only a new location can fix.
    // A previous error stays visible until the new attempt succeeds.
    function reload() {
        if (!ShellConfig.ready || needsLocation || loading || errorKind === "location") return
        retryTimer.stop()
        _pendingLoc = ""
        _pendingCity = ""
        if (_cfgLoc) {
            const fixed = coordinates(_cfgLoc)
            if (!fixed) { _fail("location", "Invalid coordinates. Edit the saved location."); return }
            // Both values come from the config, so they can be shown at once.
            loc = fixed
            city = _cfgCity || fixed
            _pendingLoc = loc
            _pendingCity = city
            _fetchWeather()
        } else if (_cfgCity) {
            if (loc) {
                _pendingLoc = loc
                _pendingCity = city
                _fetchWeather()
            } else lookup.get(searchUrl(_cfgCity))
        } else if (_cfgIp) {
            lookup.get("https://ipwho.is/")
        }
    }

    // Explicit retry by the user: also after an error that is not retried automatically.
    function retry() {
        if (!ShellConfig.ready || needsLocation || loading) return
        _resetBackoff()
        _setError("", "")
        reload()
    }

    function _tick() {
        _now = Date.now()
        if (updatedAt > 0 && Math.abs(_now - updatedAt) >= staleMs) {
            _clearWeather()
            // A looked-up place is as old as its forecast.
            if (!_cfgLoc) { loc = ""; city = "" }
        }
        // A pending backoff retry replaces the refresh.
        if (loading || errorKind === "location" || retryTimer.running) return
        if (updatedAt === 0 || Math.abs(_now - updatedAt) >= refreshMs) reload()
    }

    WeatherRequest {
        id: lookup
        onFailed: reason => root._fail("network", reason)
        onResult: data => {
            if (root._cfgCity) {
                // Legacy city-only entries require confirmation if ambiguous.
                if (!data.results || !data.results.length) { root._fail("location", "City not found. Choose another location."); return }
                if (data.results.length > 1) { root._fail("location", "Multiple cities match. Select the correct location."); return }
                data = data.results[0] || {}
            } else if (!root._cfgIp || data.success !== true) {
                // Depends on the network (rate limit, VPN switch), not on what
                // is saved, so it is retried like any other transient failure.
                root._fail("network", "Unable to locate this network. Try a city or coordinates.")
                return
            }
            const found = root.coordinates(data.latitude + "," + data.longitude)
            if (!found) { root._fail("location", "Location unavailable. Try another location."); return }
            root._pendingLoc = found
            root._pendingCity = String(data.city || data.name || found)
            root._fetchWeather()
        }
    }

    function _fetchWeather() {
        if (!root._pendingLoc) return
        var parts = root._pendingLoc.split(",")
        var lat = parts[0], lon = parts[1]
        var url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon
                 + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"
                 + "&hourly=temperature_2m,weather_code,is_day"
                 + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset"
                 + "&timezone=auto&forecast_days=7"

        forecastRequest.get(url)
    }

    // True if every key of o is an array as long as the first one.
    function _sameLength(o, keys) {
        if (!o || !Array.isArray(o[keys[0]])) return false
        for (let i = 1; i < keys.length; i++)
            if (!Array.isArray(o[keys[i]]) || o[keys[i]].length !== o[keys[0]].length) return false
        return true
    }
    function _clock(list) {
        return Array.isArray(list) && typeof list[0] === "string" ? (list[0].split("T")[1] || "") : ""
    }

    WeatherRequest {
        id: forecastRequest
        onFailed: reason => root._fail("network", reason)
        onResult: json => {
            // Everything is checked and built first; state changes only at the end.
            const cur = json.current, hr = json.hourly, dy = json.daily
            if (!root._pendingLoc || !cur || typeof cur.temperature_2m !== "number" ||
                    typeof cur.weather_code !== "number" || typeof cur.time !== "string" ||
                    !root._sameLength(hr, ["time", "temperature_2m", "weather_code", "is_day"]) ||
                    !root._sameLength(dy, ["time", "weather_code", "temperature_2m_max", "temperature_2m_min"])) {
                root._fail("network", "Incomplete weather data. Please retry.")
                return
            }

            // Hours from the current one on. ISO times sort as text.
            const hrs = []
            const now = cur.time.substring(0, 13)
            for (let j = 0; j < hr.time.length && hrs.length < 6; j++) {
                if (String(hr.time[j]).substring(0, 13) < now) continue
                if (typeof hr.temperature_2m[j] !== "number" || typeof hr.weather_code[j] !== "number") continue
                hrs.push({
                    time:  String(hr.time[j]),
                    temp:  Math.round(hr.temperature_2m[j]),
                    code:  hr.weather_code[j],
                    isDay: hr.is_day[j] !== 0
                })
            }
            const days = []
            for (let i = 0; i < dy.time.length; i++) {
                if (typeof dy.weather_code[i] !== "number" || typeof dy.temperature_2m_max[i] !== "number" ||
                        typeof dy.temperature_2m_min[i] !== "number") continue
                days.push({
                    date:     String(dy.time[i]),
                    code:     dy.weather_code[i],
                    tempMax:  Math.round(dy.temperature_2m_max[i]),
                    tempMin:  Math.round(dy.temperature_2m_min[i])
                })
            }

            root._resetBackoff()
            root._setError("", "")
            root.loc         = root._pendingLoc
            root.city        = root._pendingCity
            root.tempC       = cur.temperature_2m
            root.feelsLikeC  = typeof cur.apparent_temperature === "number" ? cur.apparent_temperature : cur.temperature_2m
            root.humidity    = typeof cur.relative_humidity_2m === "number" ? Math.round(cur.relative_humidity_2m) : 0
            root.windSpeed   = typeof cur.wind_speed_10m === "number" ? cur.wind_speed_10m : 0
            root.weatherCode = cur.weather_code
            root.description = root._conditionFor(cur.weather_code)
            root.isDay       = cur.is_day !== 0
            root.sunrise     = root._clock(dy.sunrise)
            root.sunset      = root._clock(dy.sunset)
            root.hourly      = hrs
            root.forecast    = days
            root.updatedAt   = Date.now()
            root._now        = root.updatedAt
            root.available   = true
        }
    }

    // The French text is the key of the translation tables (assets/i18n).
    function _conditionFor(code) {
        const conditions = {
            0: "Ciel dégagé", 1: "Ciel dégagé", 2: "Partiellement nuageux", 3: "Couvert",
            45: "Brouillard", 48: "Brouillard givrant",
            51: "Bruine légère", 53: "Bruine", 55: "Bruine forte",
            56: "Bruine verglaçante", 57: "Bruine verglaçante",
            61: "Pluie légère", 63: "Pluie", 65: "Pluie forte",
            66: "Pluie verglaçante", 67: "Pluie verglaçante forte",
            71: "Neige légère", 73: "Neige", 75: "Neige forte", 77: "Neige en grains",
            80: "Averses légères", 81: "Averses", 82: "Averses fortes",
            85: "Averses de neige légères", 86: "Averses de neige fortes",
            95: "Orage", 96: "Orage avec grêle", 99: "Orage avec grêle forte"
        }
        return conditions[code] || "Inconnu"
    }

    // Refresh when due and drop data that became too old.
    Timer {
        interval: root.tickMs
        running: ShellConfig.ready && !root.needsLocation
        repeat: true
        onTriggered: root._tick()
    }

    // Backoff after a transient failure, started by _fail().
    Timer {
        id: retryTimer
        interval: Math.max(1, root._retryDelay)
        onTriggered: root.reload()
    }
}
