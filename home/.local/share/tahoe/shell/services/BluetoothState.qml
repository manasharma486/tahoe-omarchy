pragma Singleton

// Derived from lickintosh src/services/BluetoothState.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "bluetoothState"

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool enabled: adapter ? adapter.enabled : false
    readonly property bool discovering: adapter ? adapter.discovering : false

    // Omarchy persists radio power through rfkill. Writing the BlueZ adapter
    // property directly fails while the controller has a soft block.
    readonly property bool powerBusy: power.running || settle.running
    property bool requestedPower: false
    property string deviceError: ""
    property string powerError: ""

    function setPower(value) {
        if (powerBusy || value === enabled) return
        powerError = ""
        requestedPower = value
        power.running = true
    }

    Process {
        id: power
        command: ["timeout", "20", "omarchy-bluetooth", root.requestedPower ? "on" : "off"]
        stderr: StdioCollector { id: errors }
        onExited: function(code) {
            if (code === 0) settle.restart()
            else root.powerError = code === 124 ? "Bluetooth timed out. Check the adapter and try again."
                : errors.text.trim() || "Could not change Bluetooth power. Check the hardware switch and Bluetooth service."
        }
    }

    Timer {
        id: settle
        interval: 800
        onTriggered: {
            if (root.enabled !== root.requestedPower)
                root.powerError = "The Bluetooth adapter did not change state. Check the hardware switch or open the Bluetooth panel."
        }
    }

    onEnabledChanged: {
        if (enabled === requestedPower) powerError = ""
        if (!enabled) setDiscovering(false)
    }

    readonly property var devices: {
        if (!adapter || !enabled) return []
        return adapter.devices.values.filter(function(d) { return d.name !== "" })
    }

    readonly property var pairedDevices: devices.filter(function(d) { return d.paired })
    readonly property var otherDevices:  devices.filter(function(d) { return !d.paired })

    property bool _discoveringStarted: false
    property bool isScanning: false

    function setDiscovering(on) {
        if (on) {
            if (!root.adapter || !root.adapter.enabled) return
            root._discoveringStarted = true
            root._runScanCycle()
        } else {
            if (root._discoveringStarted && root.enabled) root.adapter.discovering = false
            root._discoveringStarted = false
            root.isScanning = false
            _scanTimer.stop()
        }
    }

    function rescan() {
        if (!root.adapter || !root.adapter.enabled) return
        _scanTimer.stop()
        root._discoveringStarted = true
        root._runScanCycle()
    }

    function _runScanCycle() {
        if (!root.adapter || !root.adapter.enabled || !root._discoveringStarted) return
        root.adapter.discovering = true
        root.isScanning = true
        _scanTimer.interval = 8000
        _scanTimer.restart()
    }

    Timer {
        id: _scanTimer
        repeat: false
        onTriggered: {
            if (!root._discoveringStarted) return
            if (root.enabled) root.adapter.discovering = false
            root._discoveringStarted = false
            root.isScanning = false
        }
    }

    function isConnecting(dev) {
        return dev ? dev.state === BluetoothDeviceState.Connecting : false
    }

    function isDisconnecting(dev) {
        return dev ? dev.state === BluetoothDeviceState.Disconnecting : false
    }

    function isBusy(dev) {
        return root.isConnecting(dev) || root.isDisconnecting(dev)
    }

    property var _pendingPair: ({})

    function connectDevice(dev) {
        if (!dev || root.isBusy(dev) || dev.pairing) return
        root.deviceError = ""
        if (dev.paired) {
            dev.connected = true
            return
        }
        var pending = {}
        for (var k in root._pendingPair) pending[k] = root._pendingPair[k]
        pending[dev.address] = Date.now()
        root._pendingPair = pending
        root._ensureAgent()
        dev.pair()
        _pairWatch.restart()
    }

    function _ensureAgent() {
        if (!_agentProc.running) _agentProc.running = true
    }

    Process {
        id: _agentProc
        command: ["sh", "-c", "command -v bluetoothctl >/dev/null 2>&1 || exit 0; sleep 120 | bluetoothctl --agent NoInputNoOutput >/dev/null 2>&1"]
    }

    Timer {
        id: _pairWatch
        interval: 500
        repeat: true
        onTriggered: {
            var pending = {}
            var left = 0
            var now = Date.now()
            var list = root.adapter ? root.adapter.devices.values : []
            for (var addr in root._pendingPair) {
                var started = root._pendingPair[addr]
                var dev = null
                for (var i = 0; i < list.length; i++) if (list[i].address === addr) { dev = list[i]; break }
                if (dev && dev.paired) {
                    dev.trusted = true
                    dev.connected = true
                } else if (dev && now - started < 45000) {
                    pending[addr] = started
                    left++
                } else {
                    root.deviceError = "Pairing did not finish. For a PIN or confirmation, use the Bluetooth panel."
                }
            }
            root._pendingPair = pending
            if (left === 0) _pairWatch.stop()
        }
    }

    function disconnectDevice(dev) {
        if (!dev) return
        dev.connected = false
    }

    function toggleConnection(dev) {
        if (!dev) return
        if (dev.connected) dev.connected = false
        else root.connectDevice(dev)
    }

    function forgetDevice(dev) {
        if (!dev) return
        dev.forget()
    }

    function isAirpods(dev) {
        if (!dev) return false
        var n  = (dev.name || "").toLowerCase()
        var ic = (dev.icon || "").toLowerCase()
        return n.indexOf("airpods") !== -1
               || ic.indexOf("airpods") !== -1
               || ic.indexOf("headset") !== -1
               || ic.indexOf("headphone") !== -1
               || ic.indexOf("audio") !== -1
    }

    function deviceIcon(dev) {
        if (!dev) return "bluetooth/bluetooth.svg"
        var ic = (dev.icon || "").toLowerCase()

        if (ic.indexOf("headset") !== -1
            || ic.indexOf("headphone") !== -1
            || ic.indexOf("audio") !== -1) return "devices/airpods-pro.svg"

        if (ic.indexOf("phone") !== -1)     return "devices/smartphone.svg"
        if (ic.indexOf("keyboard") !== -1)  return "devices/keyboard.svg"
        if (ic.indexOf("mouse") !== -1)     return "devices/mouse.svg"
        if (ic.indexOf("laptop") !== -1
            || ic.indexOf("notebook") !== -1) return "devices/laptop.svg"
        if (ic.indexOf("computer") !== -1
            || ic.indexOf("desktop") !== -1)  return "devices/computer.svg"
        if (ic.indexOf("watch") !== -1)      return "devices/smartphone.svg"

        return "bluetooth/bluetooth.svg"
    }

    function statusText(dev) {
        if (!dev) return ""
        if (root.isConnecting(dev))    return I18n.tr("Connexion…")
        if (root.isDisconnecting(dev)) return I18n.tr("Déconnexion…")
        if (dev.pairing)               return I18n.tr("Appairage…")
        return dev.connected ? I18n.tr("Connecté") : (dev.paired ? I18n.tr("Appairé") : I18n.tr("Non appairé"))
    }

    function batteryPercent(dev) {
        if (!dev || !dev.batteryAvailable) return -1
        return Math.round(dev.battery * 100)
    }

    function batteryText(dev) {
        var pct = root.batteryPercent(dev)
        return pct >= 0 ? (pct + "%") : ""
    }

    function batteryIcon(dev) {
        var pct = root.batteryPercent(dev)
        if (pct < 0) return "battery/battery-000.svg"
        var step = Math.round(pct / 10) * 10
        if (step > 100) step = 100
        if (step < 0) step = 0
        var padded = step < 100 ? ("0" + step).slice(-3) : "100"
        return "battery/battery-" + padded + ".svg"
    }
}
