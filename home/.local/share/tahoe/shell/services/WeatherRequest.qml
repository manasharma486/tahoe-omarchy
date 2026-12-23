// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell

// One request at a time per owner. Ignore replies for an older location.
Scope {
    id: root
    property var request: null
    readonly property bool busy: request !== null
    signal result(var data)
    signal failed(string reason)

    function cancel() {
        deadline.stop()
        const old = request
        request = null
        if (old) old.abort()
    }
    function get(url) {
        cancel()
        const xhr = new XMLHttpRequest()
        request = xhr
        xhr.onreadystatechange = function() {
            if (root.request !== xhr || xhr.readyState !== XMLHttpRequest.DONE) return
            deadline.stop()
            root.request = null
            if (xhr.status !== 200) {
                root.failed(xhr.status === 429 ? "Too many requests. Try again later."
                    : "Service unavailable. Check your connection and retry.")
                return
            }
            let data
            try { data = JSON.parse(xhr.responseText) }
            catch (e) { root.failed("Unexpected response. Try again later."); return }
            if (!data || data.error) root.failed("The service could not complete this request.")
            else root.result(data)
        }
        xhr.open("GET", url)
        deadline.start()
        xhr.send()
    }
    Timer {
        id: deadline
        interval: 10000
        onTriggered: {
            root.cancel()
            root.failed("Request timed out. Check your connection and retry.")
        }
    }
    Component.onDestruction: cancel()
}
