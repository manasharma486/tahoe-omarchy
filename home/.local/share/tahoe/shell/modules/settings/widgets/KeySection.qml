// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.settings.widgets

// Every scalar key of one ShellConfig section, in the order of `known` first
// and then whatever else the section has. A section or key that does not exist
// renders nothing, so this follows ShellConfig.qml as modules add options.
ContentSection {
    id: root

    property string sectionName: ""
    property var known: ({})        // key -> meta (see KeyControl)
    property var hidden: []
    property string footnote: ""

    readonly property var section: {
        var o = ShellConfig.options[root.sectionName]
        return o === undefined || o === null ? null : o
    }
    readonly property var keys: {
        if (!root.section) return []
        var out = [], seen = {}
        function usable(k) {
            if (seen[k] || k === "objectName" || root.hidden.indexOf(k) !== -1) return false
            var t = typeof root.section[k]
            return t === "boolean" || t === "number" || t === "string"
        }
        for (var k in root.known) if (usable(k)) { out.push(k); seen[k] = true }
        for (var j in root.section) if (usable(j)) { out.push(j); seen[j] = true }
        return out
    }

    visible: root.keys.length > 0

    Repeater {
        model: root.keys
        KeyControl {
            required property string modelData
            section: root.section
            key: modelData
            meta: root.known[modelData] || ({})
        }
    }
    Note { text: root.footnote; visible: text.length > 0 }
}
