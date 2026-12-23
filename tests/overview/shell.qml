import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.overview

ShellRoot {
    Overview {}
    IpcHandler {
        target: "fixture"
        function populate(): void { MockHyprland.populated = true }
        function state(): string {
            let positions = {}
            for (let w of MockHyprland.toplevels.values) positions[w.address] = w.workspace.id
            return JSON.stringify({ positions: positions, dispatches: MockHyprland.dispatches })
        }
        // Measure the real delegate centers to avoid guessing positions by resolution.
        function targets(): string {
            let result = {}
            function visit(item) {
                if (!item || !item.visible || !item.enabled || item.opacity < 0.3) return
                let key = ""
                if ("workspace" in item && item.workspaceId === 2) key = "desktop"
                else if ("group" in item && item.group && item.selected) key = "pile"
                if (key) {
                    let pt = item.mapToItem(null, item.width / 2, item.height / 2)
                    result[key] = [Math.round(pt.x), Math.round(pt.y)]
                }
                for (let i = 0; i < item.children.length; i++) visit(item.children[i])
            }
            visit(MockHyprland.scene)
            return JSON.stringify(result)
        }
    }
}
