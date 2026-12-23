import QtQuick
import Quickshell
import Quickshell.Io

// One feature module, loaded in isolation: modules/<name>/<file>.qml.
// A file that is missing, or that fails to compile or to instantiate, is
// logged once and the slot stays empty. Nothing it does reaches the others.
Scope {
    id: slot

    required property string name
    required property string file
    property bool wanted: false

    readonly property string path: Quickshell.shellDir + "/modules/" + slot.name + "/" + slot.file + ".qml"
    // loaded | off | failed | missing | loading
    property string state: "off"
    property bool exists: false
    property bool probed: false
    readonly property alias item: loader.item

    function reload() {
        loader.active = false
        slot.probed = false
        slot.state = slot.wanted ? "loading" : "off"
        if (slot.wanted) probe.reload()
    }

    onWantedChanged: {
        if (!slot.wanted) { loader.active = false; slot.state = "off" }
        else if (slot.probed) slot._start()
        else slot.state = "loading"
    }

    function _start() {
        if (!slot.wanted) return
        if (!slot.exists) {
            slot.state = "missing"
            console.warn("tahoe-shell: module '" + slot.name + "' skipped, no file " + slot.path)
            return
        }
        slot.state = "loading"
        loader.active = true
    }

    // Looked at before loading, so a missing module is one clear line in the
    // log rather than a QML error.
    FileView {
        id: probe
        path: slot.path
        printErrors: false
        preload: true
        onLoaded: { slot.exists = true; slot.probed = true; slot._start() }
        onLoadFailed: { slot.exists = false; slot.probed = true; slot._start() }
    }

    Loader {
        id: loader
        active: false
        asynchronous: false
        // Resolved inside Quickshell's own module tree (qs:@/qs/...), not as a
        // file:// URL: only there do the module's `import qs.services`,
        // `import qs.components` and its own sub-directories resolve.
        source: active ? Qt.resolvedUrl("../modules/" + slot.name + "/" + slot.file + ".qml") : ""
        onStatusChanged: {
            if (status === Loader.Ready) {
                slot.state = "loaded"
                console.info("tahoe-shell: module '" + slot.name + "' loaded")
            } else if (status === Loader.Error) {
                slot.state = "failed"
                console.warn("tahoe-shell: module '" + slot.name + "' failed to load and was skipped (errors above); the other modules are not affected")
            }
        }
    }
}
