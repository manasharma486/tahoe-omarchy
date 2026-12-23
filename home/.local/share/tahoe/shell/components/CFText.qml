// Derived from lickintosh src/components/CFText.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import Quickshell
import QtQuick
import qs.services

Text {
    id: uitext
    property bool gray: false
    renderType: Text.NativeRendering
    renderTypeQuality: Text.VeryHighRenderTypeQuality
    font.family: Theme.fontDisplay
    color: Theme.ink(uitext, gray)
    Behavior on color { ColorAnimation { duration: 300 } }
}
