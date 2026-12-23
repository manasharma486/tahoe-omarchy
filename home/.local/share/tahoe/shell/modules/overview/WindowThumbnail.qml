// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the preview of ONE window.
//
// This is the only place the overview captures anything, and it captures
// exactly one isolated window through the compositor's own per-window export:
// a ScreencopyView whose captureSource is that window's Wayland toplevel
// (HyprlandToplevel.wayland). Never a ShellScreen, never a monitor or an
// output. Nothing is written anywhere and nothing is kept once this item is
// gone. No capture object exists at all unless
//   - previews are enabled (controller.thumbnails);
//   - the owner (a card, a pile) says this thumbnail is on screen and within
//     the budget (`capture`), and it is visible and has a size;
//   - the compositor has shown that it exports windows (controller.captureState
//     is "ok"), or this is one of the few thumbnails allowed to find out (`probe`);
//   - the window has a Wayland toplevel, and its stream was not ended.
//
// Under the preview there is always a finished icon card: the app icon on a
// soft gradient. It is what shows while a frame is on its way, when previews
// are off or unsupported, and after the compositor ended a window's stream.
//
// No pointer or keyboard handling, no outline, no shadow: the owner draws those.
import QtQuick
import QtQuick.Effects
import Quickshell.Wayland

Item {
    id: thumb

    required property var controller
    // A window record (model.js). Read here: record.toplevel (the
    // HyprlandToplevel; it may be missing, or destroyed by now), record.icon,
    // record.minimized and record.address.
    property var record: null
    // The owner allows a preview now: the card is on screen and within the budget.
    property bool capture: false
    // May try while it is not known yet whether the compositor exports windows.
    property bool probe: false
    // Keep the preview updating (the selected or the hovered card).
    property bool live: false
    property real radius: 12
    // Size of the fallback icon. 0: chosen from the size of the box.
    property real iconSize: 0

    // A frame of the window is showing.
    readonly property bool hasPreview: loader.item !== null && loader.item.hasFrame === true

    // ---- Internals ---------------------------------------------------------
    // The compositor ended this window's stream: the icon card shows, and
    // nothing is tried again until the owner takes `capture` away and gives it
    // back (or hands this thumbnail another window).
    property bool failed: false
    onCaptureChanged: if (!thumb.capture) thumb.failed = false
    onWindowAddressChanged: thumb.failed = false

    readonly property var look: thumb.controller ? thumb.controller.look : null
    readonly property int fadeTime: thumb.look ? thumb.look.swift : 0
    readonly property bool minimized: !!thumb.record && thumb.record.minimized === true
    readonly property string windowAddress: thumb.record && typeof thumb.record.address === "string" ? thumb.record.address : ""
    readonly property string iconSource: thumb.record && typeof thumb.record.icon === "string" ? thumb.record.icon : ""

    // About 36% of the smaller side, between 28 and 112 px, and never larger
    // than the box it sits in (the front sheet of a pile can be small).
    readonly property real iconSide: {
        var box = Math.min(thumb.width, thumb.height)
        if (!(box > 0)) return 0
        var side = thumb.iconSize > 0 ? thumb.iconSize : Math.max(28, Math.min(112, box * 0.36))
        return Math.round(Math.min(side, box * 0.8))
    }

    // The window's Wayland toplevel: the one thing a view here may capture.
    // Null while Hyprland has not matched one to the window, and when the
    // window is gone (a destroyed object must not be read: hence the try).
    // Reading `wayland` here makes this follow the handle as it comes and goes.
    readonly property var windowHandle: {
        try {
            var r = thumb.record
            var t = r ? r.toplevel : null
            var handle = t ? t.wayland : null
            // A window's handle and nothing else: a screen, the other thing a
            // ScreencopyView can show, has no app id.
            if (!handle || typeof handle.appId !== "string") return null
            return handle
        } catch (e) {
            return null
        }
    }

    // The capture source: that toplevel when every condition holds, else null.
    // The view exists only while this is not null.
    readonly property var captureTarget: {
        var c = thumb.controller
        if (!c || c.thumbnails !== true || !thumb.capture || thumb.failed) return null
        var support = c.captureState
        if (support !== "ok" && !(support === "unknown" && thumb.probe)) return null
        return thumb.windowHandle
    }

    // ---- What is drawn -----------------------------------------------------
    // Gradient, icon and preview share one rounded mask (the pattern of
    // components/PlayerArt.qml). A minimized window is greyed and faded.
    Item {
        id: content

        anchors.fill: parent
        opacity: thumb.minimized ? 0.6 : 1
        layer.enabled: thumb.visible
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: cornerMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
            saturation: thumb.minimized ? -0.7 : 0
        }

        Behavior on opacity { NumberAnimation { duration: thumb.fadeTime; easing.type: Easing.OutCubic } }

        // The icon card. It stays behind a preview as its letterbox when the
        // window's shape differs from the box.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: thumb.look ? thumb.look.cardTop : "transparent" }
                GradientStop { position: 1.0; color: thumb.look ? thumb.look.cardBottom : "transparent" }
            }
        }

        Image {
            id: appIcon

            anchors.centerIn: parent
            width: thumb.iconSide
            height: thumb.iconSide
            source: thumb.iconSource
            visible: thumb.iconSource !== "" && appIcon.opacity > 0.01
            asynchronous: true
            sourceSize.width: 256
            sourceSize.height: 256
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            opacity: thumb.hasPreview ? 0 : 1

            Behavior on opacity { NumberAnimation { duration: thumb.fadeTime; easing.type: Easing.OutCubic } }
        }

        // The preview. Loaded only while there is something this thumbnail may
        // capture and it is really on screen; unloading it ends the capture
        // and frees its buffers.
        Loader {
            id: loader

            anchors.fill: parent
            active: thumb.captureTarget !== null && thumb.visible && thumb.width > 0 && thumb.height > 0

            sourceComponent: Item {
                id: holder

                // What the thumbnail reads from outside this component.
                readonly property bool hasFrame: view.hasContent === true
                // The first frame arrived: the wait for it is over.
                property bool hadFrame: false
                // What the controller was told, and which controller it was,
                // so that its counts cannot drift whatever happens in between.
                property var reportedTo: null
                property bool liveReported: false

                function reportLive() {
                    var c = holder.reportedTo
                    if (!c) return
                    var now = view.live === true
                    if (now === holder.liveReported) return
                    holder.liveReported = now
                    c.adjustLiveCaptures(now ? 1 : -1)
                }

                Component.onCompleted: {
                    var c = thumb.controller
                    if (!c) return
                    holder.reportedTo = c
                    c.captureStarted()
                    holder.reportLive()
                }

                Component.onDestruction: {
                    var c = holder.reportedTo
                    if (!c) return
                    if (holder.liveReported) c.adjustLiveCaptures(-1)
                    c.captureStopped()
                }

                // One window, nothing else. Its source is the same handle the
                // capture source above is made of, and it is never cleared
                // from here: when the preview is no longer wanted this whole
                // component goes, and the view with it.
                ScreencopyView {
                    id: view

                    anchors.centerIn: parent
                    // The view asks for the largest size at the window's own
                    // aspect ratio that fits the box. Within two pixels of the
                    // box it takes the box, so that rounding never leaves a
                    // hairline of the card along an edge.
                    width: Math.abs(view.implicitWidth - holder.width) <= 2 ? holder.width : view.implicitWidth
                    height: Math.abs(view.implicitHeight - holder.height) <= 2 ? holder.height : view.implicitHeight
                    captureSource: thumb.windowHandle
                    // One still frame, unless this is the selected or the
                    // hovered card; and no new frames while the overview leaves.
                    live: {
                        var c = thumb.controller
                        return thumb.live && !!c && c.liveThumbnails === true && c.opened !== false
                    }
                    paintCursor: false
                    constraintSize: Qt.size(holder.width, holder.height)
                    opacity: view.hasContent ? 1 : 0

                    Behavior on opacity { NumberAnimation { duration: thumb.fadeTime; easing.type: Easing.OutCubic } }

                    onLiveChanged: holder.reportLive()

                    onHasContentChanged: {
                        if (!view.hasContent) return
                        holder.hadFrame = true
                        var c = thumb.controller
                        if (c) c.captureGotFrame()
                    }

                    // The compositor ended the stream (not its doing when the
                    // window's handle just went away).
                    onStopped: {
                        if (thumb.windowHandle === null) return
                        // Refused before a first frame: this window cannot be
                        // exported, which says nothing about the others.
                        var c = thumb.controller
                        if (!holder.hadFrame && c) c.captureRefused()
                        // Unloads this component: nothing may follow.
                        thumb.failed = true
                    }
                }

                // Windows moved: a still preview is worth taking again.
                Connections {
                    target: thumb.controller
                    ignoreUnknownSignals: true

                    function onCaptureEpochChanged() {
                        if (view.live !== true) view.captureFrame()
                    }
                }

                // One fixed wait for a first frame (single shot, not an
                // animation). It bounds how long "does the compositor export
                // windows?" can stay open.
                Timer {
                    interval: 1500
                    repeat: false
                    running: !holder.hadFrame
                    onTriggered: {
                        var c = thumb.controller
                        // May unload this component: nothing may follow.
                        if (c) c.captureTimedOut()
                    }
                }
            }
        }
    }

    Rectangle {
        id: cornerMask

        anchors.fill: parent
        radius: thumb.radius
        visible: false
        layer.enabled: true
    }
}
