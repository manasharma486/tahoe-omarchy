pragma Singleton
import QtQuick
import Quickshell

// A synthetic compositor. No Wayland toplevels, captures or real dispatches.
Singleton {
    id: mock
    property Item scene: null
    property bool populated: false
    property var placements: ({})
    property var dispatches: []
    readonly property var activeToplevel: toplevels.values[0] || null
    readonly property var focusedWorkspace: workspaces.values[0]
    readonly property var focusedMonitor: ({
        name: Quickshell.screens[0].name, id: 0, x: 0, y: 0, scale: 1,
        width: Quickshell.screens[0].width, height: Quickshell.screens[0].height,
        focused: true, activeWorkspace: { id: 1, name: "1" }, lastIpcObject: { transform: 0 }
    })
    property QtObject monitors: QtObject { property var values: [mock.focusedMonitor] }
    property QtObject workspaces: QtObject {
        property var values: [1, 2, 3].map(n => ({
            id: n, name: String(n), active: n === 1, focused: n === 1, monitor: mock.focusedMonitor
        }))
    }
    property QtObject toplevels: QtObject {
        property var values: {
            if (!mock.populated) return []
            // The selected app has a window each on desktops 1 and 3.
            return ["Atlas", "Notes", "Maps", "Photos"].map((title, i) => {
                let address = "0x" + (4096 + i).toString(16)
                let ws = mock.workspaces.values[(mock.placements[address] || (1 + i % 3)) - 1]
                let app = ["Browser", "Editor", "Browser", "Gallery"][i]
                let ipc = { address: address, class: app, title: title, mapped: true,
                            at: [80 + i * 100, 50], size: [520, 330], focusHistoryID: i }
                return { address: address, title: title, wayland: null, workspace: ws,
                         monitor: mock.focusedMonitor, lastIpcObject: ipc }
            })
        }
    }

    function refreshMonitors() {}
    function refreshWorkspaces() {}
    function refreshToplevels() {}
    function dispatch(action) {
        dispatches = dispatches.concat([action])
        if (!action.startsWith("hl.dsp.window.move")) return
        let dest = /workspace = "(\d+)"/.exec(action)
        let address = /address:(0x[0-9a-f]+)/.exec(action)
        if (!dest || !address) return
        let updated = Object.assign({}, placements)
        updated[address[1]] = Number(dest[1])
        placements = updated
    }
}
