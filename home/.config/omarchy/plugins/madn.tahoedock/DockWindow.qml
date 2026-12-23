import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// One screen's dock. Mapped only while this screen is on a workspace that has
// one, so a session with the tiled dock turned off holds no live layer surface
// and dmabuf swapchain on its tiled workspaces. Under a fullscreen window it
// stays mapped and as it was, since the compositor keeps it out of sight:
// mapping it again would bring the dock in several frames late on the way
// back to a workspace that shows it.
PanelWindow {
  id: window
  visible: window.present
  // Right-to-left languages read this window mirrored.
  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }


  property var dock: null

  readonly property string position: dock ? dock.position : "bottom"
  readonly property bool vertical: dock ? dock.vertical : false
  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1
  // The most fullscreen window on the workspace, as Hyprland counts it: 1 is
  // maximized, and 2 or 3 fullscreen.
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }

  // Whether a fullscreen window is over the dock, worked out afresh: asked in
  // the middle of a switch of workspace, the properties above may not have
  // caught up with it yet.
  function covered() {
    return currentFullscreenMode() >= 2
  }
  readonly property bool floating: !!dock && dock.isFloating(workspaceId)
  // Whether the workspace has a window on it. One minimized to the dock waits
  // on a workspace of its own, so it does not count.
  readonly property bool occupied: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  // An auto dock is glassy once its workspace has a window, and clear on
  // the wallpaper of an empty one.
  readonly property bool glassy: !!dock && (dock.background === "glassy" || (dock.background === "auto" && occupied))
  readonly property bool present: !!dock && dock.visibility !== "off" && (floating || !!workspace)
  readonly property bool shown: present && fullscreenMode < 2
  // Maximizing (Hyprland mode 1) respects the space reserved by an
  // always-visible dock. Only true fullscreen covers that space.
  readonly property bool autohide: !!dock && DockModel.autoHide(dock.visibility, occupied)
  property bool revealed: false
  readonly property bool menuOpen: menuItem !== null || settingsMenu || tailMenu !== ""
  readonly property bool tucked: autohide && !(revealed || menuOpen || dragging || movingDock || holdOpen || insertIndex >= 0)
  readonly property bool contentShown: shown && !tucked

  readonly property int gap: Style.spacing.xs
  // The bar's thickness on this screen, where the bar says.
  readonly property int barThickness: {
    var bar = dock && dock.shell ? dock.shell.bar : null
    if (!bar || !screen || typeof bar.barSizeFor !== "function") return 0
    return Math.max(0, Math.round(Number(bar.barSizeFor(screen.name)) || 0))
  }

  // How much of a screen's length a bar takes from a dock: its thickness
  // where it lies across the dock's ends, and nothing where it runs alongside
  // the dock or is hidden.
  function barTake(barEdge, barSize, upright) {
    if (!barEdge) return 0
    var barUpright = barEdge === "left" || barEdge === "right"
    return barUpright === upright ? 0 : Math.max(0, Math.round(Number(barSize) || 0))
  }

  // The dock's length along its edge at a slot size: the apps button, the
  // apps, Downloads and the Trash, and the divider.
  function stripLength(slot, appCount, divider) {
    return slot * (Math.max(0, appCount) + 3) + divider
  }

  // The length this screen has for a dock along a side or along the top or
  // bottom, and the slot that fits it.
  function lengthAlong(upright) {
    if (!screen) return 1024
    return Math.max(1, (upright ? screen.height : screen.width) - barTake(barEdge, barThickness, upright))
  }

  function slotAlong(upright) {
    return DockModel.fittedSlot(lengthAlong(upright), appRepeater.count, dividerSize, nominalSlot, upright)
  }

  readonly property int availableLength: lengthAlong(vertical)
  readonly property int nominalSlot: Math.round(49 * Style.fontScale) + 2 * Style.spacing.md
  readonly property int fitted: slotAlong(vertical)
  // The icon at its largest, before a crowded dock shrinks it. Icons are
  // loaded for this size whatever the dock's edge, so a move between a side
  // and the top or bottom scales them rather than loading each again, blank
  // meanwhile.
  readonly property int fullIconSize: nominalSlot - 2 * Math.min(Style.spacing.md, Math.floor(nominalSlot * 0.115))
  readonly property int iconSize: fitted - 2 * iconInset
  // Each slot includes the gap at the screen edge. These offsets keep the
  // icons and shelf inset when the extra space comes before them.
  readonly property int iconInset: Math.min(Style.spacing.md, Math.floor(fitted * 0.115))
  readonly property int slotSize: iconSize + iconInset * 2
  readonly property int leftInset: position === "left" ? gap : 0
  readonly property int topInset: position === "top" ? gap : 0
  // An app that is starting pulses down to this.
  readonly property real pulseOpacity: 0.7
  // Room inward of the dock for its menus: the tallest, the apps button's,
  // has five rows.
  readonly property int popupRoom: Style.spacing.popupRowHeight * 5 + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap * 2
  // A submenu opens beside the menu, which a vertical dock needs the width for.
  // It is as wide as the widest choice any of the submenus holds, so none is
  // clipped by the window, and the window does not resize as one opens.
  readonly property int submenuRoom: Math.max(Style.space(140), Math.ceil(submenu.widestOf(false))) + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap
  // Along the bottom or top, icons swell toward the pointer as the macOS
  // Dock's do: the one under it most, its neighbours less, and none past the
  // reach. Each icon is sized by how far its slot is from the pointer, and
  // pushed along by the growth of everything between the pointer and it, so
  // they spread apart instead of overlapping. Both are closed-form in that
  // distance, so every slot is a plain binding on the pointer and nothing
  // walks the slots. The slots themselves stay put, and the pointer with
  // them: the icon under the pointer is always the one whose slot it is in.
  readonly property bool reduced: Style.reduceMotion || !!(dock && dock.tahoeReduced)
  readonly property real magnifyPeak: 0.43
  readonly property real magnifyReach: slotSize * 2.45
  readonly property bool magnifies: !vertical && !reduced
  readonly property bool magnifyActive: magnifies && contentShown && (bodyHover.hovered || menuOpen) && !dragging && !movingDock && insertIndex < 0
  // Eases in as the pointer arrives and out as it leaves.
  property real magnify: magnifyActive ? 1 : 0
  Behavior on magnify { NumberAnimation { duration: window.reduced ? 0 : Style.duration(window.magnifyActive ? 150 : 120); easing.type: Easing.OutCubic } }
  readonly property real magnifyGain: magnifies ? magnifyPeak * magnify : 0
  // Where the pointer is along the dock, kept after it leaves so the icons
  // settle from where they were.
  property real pointerAlong: 0

  // The scale of an icon whose slot is centered this far from the pointer.
  function magnifyAt(distance) {
    if (magnifyGain <= 0 || Math.abs(distance) >= magnifyReach) return 1
    var c = Math.cos(Math.PI * distance / (2 * magnifyReach))
    return 1 + magnifyGain * c * c
  }

  // How far a point this far from the pointer is pushed along: the growth of
  // all that lies between, which is the integral of the scale above.
  function spreadAt(distance) {
    if (magnifyGain <= 0) return 0
    var d = Math.max(-magnifyReach, Math.min(magnifyReach, distance))
    return magnifyGain * (d / 2 + magnifyReach / (2 * Math.PI) * Math.sin(Math.PI * d / magnifyReach))
  }

  // Room inward of the dock for the swollen icons and the label over them.
  readonly property int labelGap: Style.space(8)
  readonly property int magnifyRoom: Math.ceil(iconSize * magnifyPeak) + labelGap * 2 + Style.space(26)
  // The slot under the pointer, whose name shows over it.
  property Item hoverSlot: null
  // The dot under a running app, and the room the shelf keeps for it.
  readonly property int dotSize: Style.space(3)
  readonly property int dotRoom: vertical ? 0 : Style.spacing.xxs
  // What comes after the apps: a divider, the Downloads folder and the Trash.
  readonly property int tailCount: 3
  readonly property int dividerSize: Style.spacing.lg + 1
  // Which of the two has its menu open, and whether that menu is asking
  // before it empties the Trash.
  property string tailMenu: ""
  property bool trashConfirm: false

  // Icons pop away from the screen edge.
  readonly property int popOrigin: position === "top" ? Item.Top
    : position === "left" ? Item.Left
    : position === "right" ? Item.Right
    : Item.Bottom

  // The app being dragged along the dock, how far the pointer has taken it,
  // and the slot it would land in.
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0
  // Off while a drop resets the slots: they snap to where the reorder puts
  // them rather than sliding back from where they stepped aside. Set before
  // the drag state changes, so the slots never see the reset animated.
  property bool animateShifts: true
  // After a drop the slots have moved under a pointer that has not, so what
  // they think is hovered is stale until it moves again.
  property bool hoverStale: false
  property point dropPoint
  // Where an app dragged in from the app grid would land, or -1.
  property int insertIndex: -1
  // The apps button dragged toward another screen edge moves the dock there,
  // to any edge but the bar's.
  property bool movingDock: false
  // A dock that has just moved stays out a moment, auto-hide or not, so it is
  // seen to have arrived rather than vanishing as it lands.
  property bool holdOpen: false

  function holdOpenBriefly() {
    window.holdOpen = true
    holdTimer.restart()
  }

  // A move asked for here: by the drag or the Position menu. The saved
  // position lands a moment later, so the dock is held open from the request
  // and again from its arrival. A position that arrives unasked, as the saved
  // one does at startup, holds nothing open.
  property bool moveRequested: false

  function moveTo(edge) {
    window.moveRequested = true
    window.holdOpenBriefly()
    Util.execDetached("omarchy-dock position " + edge)
  }

  onPositionChanged: {
    if (!window.moveRequested) return
    window.moveRequested = false
    window.holdOpenBriefly()
  }

  Timer {
    id: holdTimer
    interval: 1000
    onTriggered: {
      window.holdOpen = false
      if (window.autohide) hideTimer.restart()
    }
  }

  // The edge the pointer is nearest while the dock is dragged, shown by the
  // outline that previews the move.
  function trackMove(point) {
    if (!window.dock) return
    var edge = DockModel.nearestEdge(point.x, point.y, window.screen.width, window.screen.height, window.barEdge)
    // Turned onto the other pair of edges, the dock is refitted to that
    // length of the screen, and the outline is of the dock as it would land.
    var upright = DockModel.isVertical(edge)
    var slot = upright === window.vertical ? window.slotSize : window.slotAlong(upright)
    window.dock.moveScreen = window.screen
    window.dock.moveLength = window.stripLength(slot, appRepeater.count, window.dividerSize)
    window.dock.moveThickness = slot
    window.dock.moveEdge = edge
  }

  function endMove() {
    window.movingDock = false
    if (!window.dock) return
    window.dock.moveEdge = ""
    window.dock.moveScreen = null
  }
  // The bar's edge, which the dock keeps off. A hidden bar holds none.
  readonly property string barEdge: dock && dock.shell && dock.shell.bar && !dock.shell.bar.barHidden ? String(dock.shell.bar.position || "top") : ""

  // Where this window sits on its screen, which a point from the app grid's
  // fullscreen surface is given in: against its edge, clear of the space
  // other surfaces such as the bar reserve. Hyprland lists that space as
  // left, top, right, bottom.
  function origin() {
    var reserved = monitor && monitor.lastIpcObject && monitor.lastIpcObject.reserved ? monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    var left = reserved[0] || 0, top = reserved[1] || 0, right = reserved[2] || 0, bottom = reserved[3] || 0
    var x = window.position === "right" ? screen.width - right - window.width : left
    var y = window.position === "bottom" ? screen.height - bottom - window.height : top
    return Qt.point(x, y)
  }

  // An app from the app grid lands where the pointer is, once it is over the
  // dock or close to it on the inward side.
  function moveExternalDrag(screenX, screenY) {
    var at = window.origin()
    var point = Qt.point(screenX - at.x - body.x, screenY - at.y - body.y)
    var reach = window.slotSize
    var along = window.vertical ? point.y : point.x
    var across = window.vertical ? point.x : point.y
    var length = window.vertical ? body.height : body.width
    var depth = window.vertical ? body.width : body.height
    var near = along >= -window.slotSize && along <= length + window.slotSize && across >= -reach && across <= depth + reach
    if (window.shown && window.autohide && near) window.revealed = true
    window.insertIndex = window.shown && near ? window.slotIndexAt(point) : -1
  }

  function dropExternalDrag(screenX, screenY, key) {
    window.moveExternalDrag(screenX, screenY)
    window.settleShifts()
    if (window.insertIndex >= 0 && key && window.dock) window.dock.pinAt(key, window.insertIndex)
    window.endExternalDrag()
  }

  function endExternalDrag() {
    window.insertIndex = -1
    if (window.autohide) hideTimer.restart()
  }

  // The slot a point along the dock falls before, counting from the first app,
  // which comes after the apps button.
  function slotIndexAt(point) {
    var along = window.vertical ? point.y : point.x
    var first = window.slotSize
    var count = window.dock ? window.dock.itemModel.count : 0
    return Math.max(0, Math.min(count, Math.round((along - first) / window.slotSize)))
  }
  property var menuItem: null
  property Item menuSlot: null
  // The apps button's menu: where the dock sits, the layout, and when the dock
  // is out. Each opens its choices in a submenu beside it, on hover as a menu
  // bar's do, or on a click.
  property bool settingsMenu: false
  property string openSubmenu: ""
  // Whether the submenu opens on the near side of the menu, for the rows'
  // marks to point that way.
  readonly property bool submenuBefore: submenu.x < menu.x

  onWorkspaceIdChanged: if (dock) dock.readMode(workspaceId)
  onShownChanged: {
    if (shown) return
    closeMenu()
    endMove()
    window.revealed = false
  }
  Component.onCompleted: if (dock) dock.readMode(workspaceId)

  function openMenu(item, slot) {
    window.settingsMenu = false
    window.tailMenu = ""
    window.trashConfirm = false
    window.menuItem = item
    window.menuSlot = slot
  }

  function openTailMenu(kind, slot) {
    window.menuItem = null
    window.settingsMenu = false
    window.openSubmenu = ""
    window.trashConfirm = false
    window.tailMenu = kind
    window.menuSlot = slot
  }

  function openSettingsMenu(slot) {
    window.menuItem = null
    window.tailMenu = ""
    window.trashConfirm = false
    window.openSubmenu = ""
    window.settingsMenu = true
    window.menuSlot = slot
  }

  // The layout picked here goes to the workspace the dock is on and becomes
  // the default every workspace uses, as under Appearance > Workspace Layout.
  // Other workspaces with windows on them keep the layout they have. The
  // layout commands act on the focused workspace, so a choice on another
  // screen's dock focuses that screen first. The default is saved only when
  // it changes, as saving it reloads Hyprland, and not at all for a workspace
  // that cannot take a layout, such as a named one.
  function setLayout(mode) {
    var command = "omarchy-hyprland-workspace-layout-toggle " + mode
      + " && if [[ $(omarchy-hyprland-workspace-layout-default) != \"" + mode + "\" ]]; then omarchy-hyprland-workspace-layout-default " + mode + "; fi"
    if (window.monitor && !window.monitor.focused)
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + window.monitor.name + "\" })") + " >/dev/null && { " + command + "; }"
    Util.execDetached(command)
  }

  function settleShifts() {
    window.animateShifts = false
    Qt.callLater(function() { window.animateShifts = true })
  }

  function endDrag() {
    window.settleShifts()
    window.hoverStale = true
    window.dragIndex = -1
    window.dropIndex = -1
    window.dragOffset = 0
  }

  function closeMenu() {
    window.menuItem = null
    window.settingsMenu = false
    window.tailMenu = ""
    window.trashConfirm = false
    window.openSubmenu = ""
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  // Places the menu inward of the dock, centered on a slot.
  function popupX(slot, popup) {
    if (!slot) return 0
    // Over the icon where it is drawn, which its neighbours may have pushed
    // a little off its slot.
    var center = slot.mapToItem(window.contentItem, slot.width / 2, 0).x + (slot.spread || 0)
    if (window.position === "left") return body.x + body.width + window.gap
    if (window.position === "right") return body.x - window.gap - popup.width
    return Math.max(window.gap, Math.min(window.width - popup.width - window.gap, center - popup.width / 2))
  }

  // A submenu sits beside the menu, away from the dock, with its first row
  // level with the row that opened it, as far as the room inward of the dock
  // allows. It overlaps the menu by a border, as macOS's do, so the two share
  // one edge rather than standing a sliver apart.
  function submenuX(popup) {
    var after = menu.x + menu.width - Style.normalBorderWidth
    var before = menu.x - popup.width + Style.normalBorderWidth
    if (window.position === "left") return after
    if (window.position === "right") return before
    if (Commons.I18n.rightToLeft) return before >= window.gap ? before : after
    return after + popup.width <= window.width - window.gap ? after : before
  }

  function submenuY(row, popup) {
    if (!row) return 0
    var top = menu.y + menuColumn.y + row.y - popup.contentTopInset
    var low = window.position === "top" ? body.y + body.height + window.gap : window.gap
    var high = window.position === "bottom" ? body.y - window.gap - popup.height : window.height - popup.height - window.gap
    return Math.max(low, Math.min(high, top))
  }

  function popupY(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, 0, slot.height / 2).y
    if (window.position === "top") return body.y + body.height + window.gap
    if (window.position === "bottom") return body.y - window.gap - popup.height
    return Math.max(window.gap, Math.min(window.height - popup.height - window.gap, center - popup.height / 2))
  }

  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // Reserve the dock's edge for maximized windows in Always mode.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: window.dock && window.dock.visibility === "always" ? window.slotSize + window.gap : 0

  anchors {
    top: window.position !== "bottom"
    bottom: window.position !== "top"
    left: window.position !== "right"
    right: window.position !== "left"
  }

  implicitWidth: window.vertical ? window.gap + window.slotSize + window.popupRoom + window.submenuRoom : 0
  // The room is the surface's alone: the edge the dock reserves is set above.
  implicitHeight: window.vertical ? 0 : window.gap + window.slotSize + Math.max(window.popupRoom, window.magnifyRoom)

  mask: Region {
    item: window.contentShown ? body : null

    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
    Region { item: submenu.visible ? submenu : null }
  }

  onAutohideChanged: window.revealed = false

  Timer {
    id: hideTimer
    // Long enough to cross a gap between the edge and the icons, no longer.
    interval: 150
    onTriggered: {
      if (!bodyHover.hovered && !edgeHover.hovered && !window.menuOpen && !window.dragging && !window.movingDock && !window.holdOpen) window.revealed = false
    }
  }

  // The zone that brings an auto-hidden dock back and keeps it out. Tucked, it
  // is a strip along the screen edge, running past both ends of the dock so a
  // pointer aimed at the last icon still lands in it. Out, it reaches around
  // the dock by half its depth, so a pointer straying just off the icons does
  // not send the dock away.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.slotSize + window.gap) / 2)
    readonly property int depth: window.tucked ? (window.gap + Style.spacing.xxs) * 2 : window.gap + window.slotSize + margin
    readonly property int length: (window.vertical ? body.height : body.width) + margin * 2

    x: window.position === "left" ? 0 : window.position === "right" ? window.width - depth : body.x - margin
    y: window.position === "top" ? 0 : window.position === "bottom" ? window.height - depth : body.y - margin
    width: window.vertical ? depth : length
    height: window.vertical ? length : depth

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  // A glassy dock stands its icons on a see-through shelf of the theme's
  // background, which Hyprland blurs behind (the dock-glassy toggle, as for a
  // glassy bar); a clear one leaves them bare on whatever is under them. An
  // auto dock goes by its workspace having a window and not by what the
  // dock is over: any choice made by that was wrong on some window.
  //
  // The shelf belongs to the dock, and slides and dims with it. It wraps the
  // icons and not the slots the icons sit in, so it is slim and stands clear
  // of the screen edge, with more room past the ends than across: equal
  // room looks tighter at the ends, where the icons' own shapes fall away.
  // Along a side it is as wide as the slots: icons are as wide as they get
  // more often than as tall, and a slim shelf pinches them.
  Rectangle {
    readonly property int inset: window.iconInset - Style.spacing.sm
    readonly property int past: Style.spacing.xxs

    id: shelf

    // The window that makes an auto dock glassy can also send the dock
    // off, and the shelf would flash onto it as it left. A dock on its way out
    // stays as it was, and has the shelf the next time it comes. Asked once
    // everything the window changes has settled, in whichever order the
    // bindings update.
    property bool on: false
    readonly property bool leaving: window.tucked && body.tuck < body.tuckTarget

    function place() {
      if (!(window.glassy && leaving)) on = window.glassy
    }

    onLeavingChanged: place()
    Component.onCompleted: place()

    Connections {
      target: window
      function onGlassyChanged() { Qt.callLater(shelf.place) }
    }

    visible: on && window.present && body.tuck < window.slotSize + window.gap
    opacity: body.opacity
    color: "#60465269"
    border.color: "#60ffffff"
    border.width: 1
    radius: Math.round(window.slotSize * 0.33)
    // Its ends go out with the icons at the ends, so it stays one pill
    // around them however they swell.
    readonly property real startSpread: window.spreadAt(-window.pointerAlong)
    readonly property real endSpread: window.spreadAt(body.width - window.pointerAlong)

    x: window.vertical ? body.x + window.leftInset : Math.round(body.x - past + startSpread)
    y: window.vertical ? body.y - past : body.y + window.topInset + inset
    width: window.vertical ? window.slotSize : Math.round(body.width + past * 2 + endSpread - startSpread)
    height: window.vertical ? body.height + past * 2 : window.slotSize - inset * 2 + window.dotRoom
  }

  Item {
    id: body

    // Dimmed while the dock is being dragged to another edge.
    opacity: window.movingDock ? 0.45 : 1
    Behavior on opacity { NumberAnimation { duration: window.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }

    // The strip keeps its order in every language, like the bar: drags and
    // drops reckon slots along x from the first app. Only the menu mirrors.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    width: slots.implicitWidth
    height: slots.implicitHeight
    // How far the dock is tucked past its edge. Auto-hide slides it, but only
    // on the workspace it was already out on: a dock that was not shown, or
    // one arriving with a switch of workspace, is where it belongs at once.
    // Switching happens all day, and a dock sliding off as the windows come
    // in says nothing about where either went.
    readonly property real tuckTarget: window.tucked ? window.slotSize + window.gap : 0
    property real tuck: 0
    // The workspace the dock has been placed on. It follows a switch only
    // once everything the switch changes has settled, so whatever comes of
    // the switch finds the two apart, in whichever order the bindings update.
    property int tuckWorkspace: -1

    // Under a fullscreen window the dock is out of sight and stays where it
    // was on the workspace before. The compositor brings a layer it hid back
    // as last drawn, some frames before the shell can draw it again, and the
    // workspace gone back to is most often the one just left: tucked here, the
    // wallpaper would stand without its dock for those frames.
    function placeTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      if (window.present && tuckWorkspace === window.workspaceId) {
        tuckMotion.to = tuckTarget
        tuckMotion.start()
      } else {
        tuck = tuckTarget
      }
    }

    function catchUpTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      tuck = tuckTarget
    }

    function settleWorkspace() {
      tuckWorkspace = window.workspaceId
    }

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: {
      settleWorkspace()
      tuck = tuckTarget
    }

    Connections {
      target: window
      function onWorkspaceIdChanged() { Qt.callLater(body.settleWorkspace) }
      function onShownChanged() { body.catchUpTuck() }
    }

    // Tucking away is quicker than coming back, though not so quick that the
    // dock seems to vanish rather than slide off. A gentler curve than
    // Style.easeOut, which crosses the short slide in a frame or two.
    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: window.reduced ? 0 : Style.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    x: window.position === "left" ? -tuck
      : window.position === "right" ? window.width - width + tuck
      : Math.round((window.width - width) / 2)
    y: window.position === "top" ? -tuck
      : window.position === "bottom" ? window.height - height + tuck
      : Math.round((window.height - height) / 2)

    HoverHandler {
      id: bodyHover
      onHoveredChanged: if (!hovered && window.autohide) hideTimer.restart()
      // Only a real move clears it: the release itself reports the pointer too.
      onPointChanged: {
        var at = point.position
        // A menu holds the icons as they were when it opened.
        if (hovered && !window.menuOpen) window.pointerAlong = window.vertical ? at.y : at.x
        if (!window.hoverStale || window.dragging) return
        if (Math.hypot(at.x - window.dropPoint.x, at.y - window.dropPoint.y) > Style.space(4)) window.hoverStale = false
      }
    }

    Grid {
      id: slots
      anchors.centerIn: parent
      columns: window.vertical ? 1 : appRepeater.count + 1 + window.tailCount

      AppsSlot {}

      Repeater {
        id: appRepeater
        model: window.dock ? window.dock.itemModel : null

        delegate: AppSlot {}
      }

      Divider {}
      TailSlot { id: downloadsSlot; kind: "downloads" }
      TailSlot { id: trashSlot; kind: "trash" }
    }
  }

  // The name of what the pointer is over, above its icon.
  Rectangle {
    id: nameLabel

    readonly property Item slot: window.hoverSlot
    readonly property real lift: window.iconSize * (window.reduced ? 0 : window.magnifies ? window.magnifyGain : 0.18)
    readonly property real center: slot ? (window.vertical ? body.y : body.x) + slot.center + slot.spread : 0
    // Along a side the name stands inward of its icon, in the room the
    // window keeps there for the menus.
    readonly property real room: window.vertical
      ? Math.max(0, window.width - window.slotSize - lift - window.labelGap - 2 * window.gap)
      : window.width - 2 * window.gap

    visible: !!slot && slot.label !== "" && window.contentShown && !window.menuOpen && !window.dragging && !window.movingDock
    width: Math.min(room, Style.space(310), Math.ceil(nameText.implicitWidth) + Style.space(11) * 2)
    height: Math.ceil(nameText.implicitHeight) + Style.space(5) * 2
    radius: Style.space(7)
    color: "#e61c1c1e"
    border.color: "#30ffffff"
    border.width: 1
    x: Math.round(window.position === "left" ? body.x + window.leftInset + window.iconInset + window.iconSize + lift + window.labelGap
      : window.position === "right" ? body.x + window.iconInset - lift - window.labelGap - width
      : Math.max(window.gap, Math.min(window.width - width - window.gap, center - width / 2)))
    y: Math.round(window.vertical ? Math.max(window.gap, Math.min(window.height - height - window.gap, center - height / 2))
      : window.position === "top" ? body.y + window.topInset + window.iconInset + window.iconSize + lift + window.labelGap
      : body.y + window.iconInset - lift - window.labelGap - height)

    Text {
      id: nameText
      width: Math.max(0, parent.width - Style.space(11) * 2)
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: nameLabel.slot ? nameLabel.slot.label : ""
      color: "#ffffff"
      font.family: window.labelFamily
      font.pixelSize: Style.space(13)
      font.weight: Font.Medium
    }
  }

  // A proportional face for the label, as macOS sets it.
  readonly property string labelFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "Adwaita Sans"

  component Slot: Item {
    id: slot

    // Only the dragged icon is lifted while a drag is on; none of the others
    // pop as it passes over them.
    property bool hovered: mouse.containsMouse && !window.hoverStale && !window.dragging
    property bool pressed: mouse.pressed
    property alias mouse: mouse
    // The name shown over the icon while the pointer is on it.
    property string label: ""
    // The slot's middle along the dock, how large the pointer's nearness
    // makes its icon, and how far the icons between push it along.
    readonly property real center: window.vertical ? y + height / 2 : x + width / 2
    readonly property real mag: window.magnifyAt(center - window.pointerAlong)
    readonly property real spread: window.spreadAt(center - window.pointerAlong)

    onHoveredChanged: {
      if (hovered) window.hoverSlot = slot
      else if (window.hoverSlot === slot) window.hoverSlot = null
    }
    Component.onDestruction: if (window.hoverSlot === slot) window.hoverSlot = null

    width: window.slotSize + (window.vertical ? window.gap : 0)
    height: window.slotSize + (window.vertical ? 0 : window.gap)

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }
  }

  component AppsSlot: Slot {
    id: appsSlot

    property real displayedShift: window.insertIndex >= 0 ? -window.slotSize / 2 : 0
    property point pressPoint
    property bool dragged: false

    label: window.dock ? window.dock.t("apps") : ""

    mouse.cursorShape: window.movingDock ? Qt.ClosedHandCursor : Qt.PointingHandCursor

    // Where the pointer is on the screen, which the dock's edge is chosen by.
    function screenPoint(event) {
      var at = window.origin()
      var point = appsSlot.mapToItem(window.contentItem, event.x, event.y)
      return Qt.point(at.x + point.x, at.y + point.y)
    }

    // Only the left button drags; another pressed meanwhile is no part of it.
    // A drag dropped away from the button is followed by no click to clear
    // its mark, so any press outside a drag starts clean.
    mouse.onPressed: function(event) {
      if (!window.movingDock) appsSlot.dragged = false
      if (event.button === Qt.LeftButton) appsSlot.pressPoint = Qt.point(event.x, event.y)
    }

    // Past a short way from where it was pressed, the press is a move of the
    // whole dock rather than a click. From then on the dock dims and an
    // outline shows the edge it would land on.
    mouse.onPositionChanged: function(event) {
      if (!(appsSlot.mouse.pressedButtons & Qt.LeftButton)) return
      if (!window.movingDock) {
        if (Math.hypot(event.x - appsSlot.pressPoint.x, event.y - appsSlot.pressPoint.y) < Style.space(6)) return
        window.closeMenu()
        appsSlot.dragged = true
        window.movingDock = true
        // The outline keeps clear of the space the bar reserves, which
        // Hyprland's last answer has wrong once the bar has moved.
        Hyprland.refreshMonitors()
      }
      window.trackMove(appsSlot.screenPoint(event))
    }

    mouse.onReleased: function(event) {
      if (!window.movingDock || event.button !== Qt.LeftButton) return
      window.trackMove(appsSlot.screenPoint(event))
      var edge = window.dock ? window.dock.moveEdge : ""
      window.endMove()
      if (edge && edge !== window.position) window.moveTo(edge)
      else if (window.autohide) hideTimer.restart()
    }

    mouse.onCanceled: {
      window.endMove()
      if (window.autohide) hideTimer.restart()
    }

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: window.reduced ? 0 : Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    mouse.onClicked: function(event) {
      // A drag ends in a release over the button, which is not a click on it.
      if (appsSlot.dragged) {
        appsSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openSettingsMenu(appsSlot)
        return
      }
      window.closeMenu()
      if (window.dock) window.dock.openApps()
    }

    // A grid of app squares reads as "all apps" in any icon theme. Drawn
    // rather than taken from a font, so its edges stay crisp on the
    // transparent dock and it fills its slot like the app icons beside it.
    Item {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      scale: window.magnifies ? appsSlot.mag : appsSlot.hovered && !window.reduced ? 1.18 : 1
      transformOrigin: window.popOrigin
      // The slot keeps its place under the pointer; only the icon moves.
      transform: Translate {
        x: window.vertical ? 0 : appsSlot.displayedShift + appsSlot.spread
        y: window.vertical ? appsSlot.displayedShift : 0
      }

      // A swelling icon follows the pointer itself, with nothing to ease.
      Behavior on scale {
        enabled: !window.magnifies
        NumberAnimation { duration: window.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic }
      }

      Grid {
        // Snapped to device pixels, so a scaled display can use its half steps.
        readonly property real square: Math.round(window.iconSize * 0.185 * Screen.devicePixelRatio) / Screen.devicePixelRatio
        // A theme change fades it with the bar's palette.
        property color tint: Commons.Color.bar.text

        Behavior on tint { ColorAnimation { duration: window.reduced ? 0 : Style.duration(250); easing.type: Easing.OutCubic } }

        anchors.centerIn: parent
        columns: 3
        spacing: Math.round(window.iconSize * 0.09)

        Repeater {
          model: 9

          delegate: Rectangle {
            width: parent.square
            height: parent.square
            radius: Math.max(1, Math.round(parent.square * 0.2))
            color: parent.tint
          }
        }
      }
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    property real pulse: 1
    // A dragged icon is held up, as is a hovered one where icons do not swell.
    property real lift: window.reduced ? 0 : lifted ? 0.24 : (!window.magnifies && hovered) ? 0.18 : 0

    Behavior on lift { NumberAnimation { duration: window.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }

    label: window.dock && modelData ? window.dock.labelFor(modelData) : ""

    // Slots between where the dragged app was and where it would land step
    // aside to make room; the dragged one follows the pointer.
    readonly property real shift: window.insertIndex >= 0 ? (index >= window.insertIndex ? 1 : -1) * window.slotSize / 2
      : !window.dragging ? 0
      : lifted ? window.dragOffset
      : (window.dragIndex < index && index <= window.dropIndex) ? -window.slotSize
      : (window.dropIndex <= index && index < window.dragIndex) ? window.slotSize
      : 0
    property real displayedShift: shift

    // Only while dragging: once the drop reorders the slots, they are already
    // where they were shown.
    Behavior on displayedShift {
      enabled: window.animateShifts && ((window.dragging && !appSlot.lifted) || window.insertIndex >= 0)
      NumberAnimation { duration: window.reduced ? 0 : Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    z: lifted ? 1 : 0

    // The slot, and the pointer handling in it, stays where it is; only the
    // icon moves. Reading the pointer through a slot that moves with it would
    // feed each move back into the next.
    function bodyPoint(event) {
      return appSlot.mapToItem(body, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var delta = window.vertical ? point.y - appSlot.pressPoint.y : point.x - appSlot.pressPoint.x
      // A press that wanders is a drag in the making, not a click.
      if (Math.hypot(point.x - appSlot.pressPoint.x, point.y - appSlot.pressPoint.y) > Style.space(4)) appSlot.dragged = true
      if (!window.dragging) {
        if (Math.abs(delta) < Style.space(6)) return
        window.closeMenu()
        // The landing slot first: with the dragged slot set and no landing
        // slot yet, every slot before it would count as in between and step
        // aside for a moment.
        window.dropIndex = appSlot.index
        window.dragIndex = appSlot.index
      }
      if (!appSlot.lifted) return
      window.dragOffset = delta
      window.dropIndex = DockModel.dropIndex(appSlot.index, delta, window.slotSize, appRepeater.count)
    }

    mouse.onReleased: function(event) {
      if (!appSlot.lifted) return
      window.dropPoint = appSlot.mapToItem(body, event.x, event.y)
      window.pointerAlong = window.vertical ? window.dropPoint.y : window.dropPoint.x
      var from = window.dragIndex
      var to = window.dropIndex
      appSlot.dragged = true
      window.endDrag()
      window.dock.moveItem(from, to)
    }

    mouse.onCanceled: if (appSlot.lifted) window.endDrag()

    mouse.onClicked: function(event) {
      // A drag ends in a release over the app, which is not a click on it.
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    // Apps are drawn in full, running or not, and one that is starting pulses.
    AppIcon {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      source: window.dock && appSlot.modelData ? window.dock.iconFor(appSlot.modelData) : ""
      opacity: appSlot.launching ? appSlot.pulse : 1
      transform: Translate {
        x: window.vertical ? 0 : appSlot.displayedShift + appSlot.spread
        y: window.vertical ? appSlot.displayedShift : 0
      }
      scale: Math.max(appSlot.mag, 1 + appSlot.lift)
      transformOrigin: window.popOrigin
    }

    // A dot under an app that has a window open, as in the macOS Dock. Along
    // a side it is beside the icon, toward the screen edge.
    Rectangle {
      visible: !!appSlot.modelData && !!appSlot.modelData.windows && appSlot.modelData.windows.length > 0
      width: window.dotSize
      height: window.dotSize
      radius: width / 2
      color: "#e6ffffff"
      x: window.position === "left" ? window.leftInset + (window.iconInset + 2 - width) / 2
        : window.position === "right" ? window.iconInset + window.iconSize + (window.iconInset - 2 - width) / 2
        : window.leftInset + (window.slotSize - width) / 2 + appSlot.displayedShift + appSlot.spread
      // Between the icon and the shelf's rim, clear of the rim by more than
      // its own line.
      y: window.vertical ? (window.slotSize - height) / 2 + appSlot.displayedShift
        : window.topInset + window.iconInset + window.iconSize + (Style.spacing.sm + window.dotRoom - 2 - height) / 2
    }

    // With animations off it holds still rather than spinning through
    // zero-length steps.
    SequentialAnimation {
      running: appSlot.launching && !window.reduced
      loops: Animation.Infinite
      onRunningChanged: if (!running) appSlot.pulse = 1

      NumberAnimation { target: appSlot; property: "pulse"; from: 1; to: window.pulseOpacity; duration: window.reduced ? 0 : Style.duration(500); easing.type: Easing.InOutSine }
      NumberAnimation { target: appSlot; property: "pulse"; to: 1; duration: window.reduced ? 0 : Style.duration(500); easing.type: Easing.InOutSine }
    }
  }

  // The line between the apps and what follows them. It moves with the
  // icons either side of it.
  component Divider: Item {
    id: divider

    readonly property real center: window.vertical ? y + height / 2 : x + width / 2
    readonly property real shift: (window.insertIndex >= 0 ? window.slotSize / 2 : 0) + window.spreadAt(center - window.pointerAlong)

    width: window.vertical ? window.slotSize + window.gap : window.dividerSize
    height: window.vertical ? window.dividerSize : window.slotSize + window.gap

    Rectangle {
      readonly property int inset: Math.round(window.iconSize * 0.06)

      color: "#55ffffff"
      x: window.vertical ? window.leftInset + window.iconInset + inset : Math.round((divider.width - width) / 2)
      y: window.vertical ? Math.round((divider.height - height) / 2) : window.topInset + window.iconInset + inset
      width: window.vertical ? window.iconSize - inset * 2 : 1
      height: window.vertical ? 1 : window.iconSize - inset * 2
      transform: Translate {
        x: window.vertical ? 0 : divider.shift
        y: window.vertical ? divider.shift : 0
      }
    }
  }

  // The Downloads folder and the Trash: a click opens either in the file
  // manager, and a right click its menu.
  component TailSlot: Slot {
    id: tailSlot

    property string kind: ""
    // Steps aside with the apps for one dragged in from the app grid.
    property real displayedShift: window.insertIndex >= 0 ? window.slotSize / 2 : 0

    label: window.dock ? window.dock.tailLabel(kind) : ""
    // An icon the theme lacks comes back as a name for the icon provider,
    // which paints its magenta placeholder. Asked again to check, Quickshell
    // answers with nothing, and the slot draws its own mark instead.
    readonly property string iconSource: window.dock ? String(window.dock.tailIcon(kind)) : ""
    readonly property bool themed: iconSource.indexOf("image://icon/") !== 0
      || Quickshell.iconPath(iconSource.slice("image://icon/".length), true) !== ""

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: window.reduced ? 0 : Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    mouse.onClicked: function(event) {
      if (event.button === Qt.RightButton) {
        window.openTailMenu(tailSlot.kind, tailSlot)
        return
      }
      window.closeMenu()
      if (window.dock) window.dock.openTail(tailSlot.kind)
    }

    AppIcon {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      source: tailSlot.themed ? tailSlot.iconSource : ""
      transform: Translate {
        x: window.vertical ? 0 : tailSlot.displayedShift + tailSlot.spread
        y: window.vertical ? tailSlot.displayedShift : 0
      }
      scale: window.magnifies ? tailSlot.mag : tailSlot.hovered && !window.reduced ? 1.18 : 1
      transformOrigin: window.popOrigin

      Behavior on scale {
        enabled: !window.magnifies
        NumberAnimation { duration: window.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic }
      }

      // Drawn like the apps button, in the bar's ink, so it needs neither an
      // icon theme nor a font, and moves and swells with the icon it replaces.
      Item {
        id: tailMark
        // A theme change fades it with the bar's palette.
        property color tint: Commons.Color.bar.text
        readonly property real unit: window.iconSize
        readonly property real stroke: Math.max(1, Math.round(unit * 0.09))

        Behavior on tint { ColorAnimation { duration: window.reduced ? 0 : Style.duration(250); easing.type: Easing.OutCubic } }

        anchors.fill: parent
        visible: !tailSlot.themed

        // Downloads: an arrow down onto a tray.
        Item {
          id: arrow
          anchors.fill: parent
          visible: tailSlot.kind !== "trash"
          readonly property real arm: tailMark.unit * 0.28
          readonly property real reach: arm / 2 * Math.SQRT1_2
          readonly property real tip: tailMark.unit * 0.58

          Rectangle {
            x: (arrow.width - width) / 2
            y: tailMark.unit * 0.2
            width: tailMark.stroke
            height: arrow.tip - y
            radius: width / 2
            color: tailMark.tint
          }
          Repeater {
            model: [-1, 1]
            Rectangle {
              required property int modelData
              x: arrow.width / 2 + modelData * arrow.reach - width / 2
              y: arrow.tip - arrow.reach - height / 2
              width: arrow.arm
              height: tailMark.stroke
              radius: height / 2
              rotation: -45 * modelData
              color: tailMark.tint
            }
          }
          Rectangle {
            x: (arrow.width - width) / 2
            y: tailMark.unit * 0.72
            width: tailMark.unit * 0.56
            height: tailMark.stroke
            radius: height / 2
            color: tailMark.tint
          }
        }

        // The Trash: a bin under its lid, filled while it holds something.
        Item {
          anchors.fill: parent
          visible: tailSlot.kind === "trash"

          Rectangle {
            x: (parent.width - width) / 2
            y: tailMark.unit * 0.2
            width: tailMark.unit * 0.22
            height: tailMark.stroke
            radius: height / 2
            color: tailMark.tint
          }
          Rectangle {
            id: binLid
            x: (parent.width - width) / 2
            y: tailMark.unit * 0.2 + tailMark.stroke
            width: tailMark.unit * 0.62
            height: tailMark.stroke
            radius: height / 2
            color: tailMark.tint
          }
          Rectangle {
            x: (parent.width - width) / 2
            y: binLid.y + tailMark.stroke * 1.6
            width: tailMark.unit * 0.46
            height: tailMark.unit * 0.8 - y
            radius: tailMark.unit * 0.06
            color: window.dock && window.dock.trashFull ? Qt.alpha(tailMark.tint, 0.45) : "transparent"
            border.width: tailMark.stroke
            border.color: tailMark.tint
          }
        }
      }
    }
  }

  // A theme switch redraws Omarchy's app icons. The icon on screen stays until
  // its successor has loaded, rather than blanking while it loads, and the new
  // one fades in over it like the bar's palette.
  component AppIcon: Item {
    id: appIcon

    property url source

    function reveal() {
      if (current.status !== Image.Loading && previous.source.toString() !== "") fadeIn.restart()
    }

    onSourceChanged: {
      fadeIn.stop()
      // Set while the current image still holds it, so it comes from the
      // cache. One still loading leaves the icon on screen where it is.
      if (current.status === Image.Ready) previous.source = current.source
      current.opacity = previous.source.toString() !== "" ? 0 : 1
      current.source = appIcon.source
      appIcon.reveal()
    }
    Component.onCompleted: current.source = appIcon.source

    Image {
      id: previous
      anchors.fill: parent
      sourceSize: current.sourceSize
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
    }

    Image {
      id: current
      anchors.fill: parent
      sourceSize: Qt.size(window.fullIconSize * 2, window.fullIconSize * 2)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      onStatusChanged: appIcon.reveal()
    }

    NumberAnimation {
      id: fadeIn
      target: current
      property: "opacity"
      to: 1
      duration: window.reduced ? 0 : Style.duration(250)
      easing.type: Easing.OutCubic
      onFinished: previous.source = ""
    }
  }

  BorderSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0

    visible: window.contentShown && (!!item || window.settingsMenu || window.tailMenu !== "")
    width: Math.max(Style.space(140), menuColumn.implicitWidth) + padding * 2
    height: menuColumn.implicitHeight + padding * 2
    x: window.popupX(window.menuSlot, menu)
    y: window.popupY(window.menuSlot, menu)
    radius: Style.cornerRadius
    color: Commons.Color.popups.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    padding: Style.spacing.sm

    Column {
      id: menuColumn
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset

      PopupMenuRow {
        visible: window.tailMenu !== "" && !window.trashConfirm
        text: window.dock ? window.dock.t("open") : ""
        onTriggered: {
          var kind = window.tailMenu
          window.closeMenu()
          window.dock.openTail(kind)
        }
      }

      // Emptying asks first, in the menu itself. The answer that empties
      // takes the place of the rows above, and Cancel the place of the row
      // just clicked, so a second click by habit lands on Cancel.
      PopupMenuRow {
        id: emptyRow
        visible: window.tailMenu === "trash" && !window.trashConfirm
        enabled: !!window.dock && window.dock.trashFull
        opacity: enabled ? 1 : 0.4
        text: window.dock ? window.dock.t("emptyTrash") : ""
        onTriggered: window.trashConfirm = true
      }

      Column {
        visible: window.tailMenu === "trash" && window.trashConfirm
        width: Math.max(parent.width, implicitWidth)
        padding: Style.spacing.controlPaddingX
        topPadding: Style.spacing.sm
        bottomPadding: Style.spacing.md
        spacing: Style.spacing.xxs

        Text {
          textFormat: Text.PlainText
          text: window.dock ? window.dock.t("emptyTrash.confirm") : ""
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Text {
          textFormat: Text.PlainText
          text: window.dock ? window.dock.t("emptyTrash.detail") : ""
          color: Commons.Color.popups.text
          opacity: 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      PopupMenuRow {
        id: confirmRow
        visible: window.tailMenu === "trash" && window.trashConfirm
        text: window.dock ? window.dock.t("emptyTrash") : ""
        onTriggered: {
          window.closeMenu()
          window.dock.emptyTrash()
        }
      }

      PopupMenuRow {
        visible: window.tailMenu === "trash" && window.trashConfirm
        text: window.dock ? window.dock.t("cancel") : ""
        onTriggered: window.closeMenu()
      }

      PopupMenuRow {
        id: positionRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.position")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "position"
        onHoveredChanged: if (hovered) window.openSubmenu = "position"
        onTriggered: window.openSubmenu = "position"
      }

      PopupMenuRow {
        id: layoutRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.layout")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "layout"
        onHoveredChanged: if (hovered) window.openSubmenu = "layout"
        onTriggered: window.openSubmenu = "layout"
      }

      PopupMenuRow {
        id: visibilityRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.visibility")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "visibility"
        onHoveredChanged: if (hovered) window.openSubmenu = "visibility"
        onTriggered: window.openSubmenu = "visibility"
      }

      PopupMenuRow {
        id: backgroundRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.background")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "background"
        onHoveredChanged: if (hovered) window.openSubmenu = "background"
        onTriggered: window.openSubmenu = "background"
      }

      PopupMenuRow {
        visible: menu.hasEntry && menu.running
        text: Commons.I18n.t("dock.newWindow")
        onTriggered: {
          window.dock.launch(menu.item)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.hasEntry
        text: menu.item && menu.item.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
        onTriggered: {
          window.dock.setPinned(menu.item.key, !menu.item.pinned)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.running
        text: Commons.I18n.t("dock.quit")
        onTriggered: {
          window.dock.quit(menu.item)
          window.closeMenu()
        }
      }
    }
  }

  BorderSurface {
    id: submenu

    // Wide enough for its longest choice with its tick, which a translation
    // can make longer than any in English: of the choices showing, or of every
    // submenu's.
    function widestOf(showing) {
      var width = 0
      for (var i = 0; i < submenuColumn.children.length; i++) {
        var choice = submenuColumn.children[i]
        if ((choice.visible || !showing) && choice.contentWidth > width) width = choice.contentWidth
      }
      return width
    }
    readonly property Item row: window.openSubmenu === "position" ? positionRow
      : window.openSubmenu === "layout" ? layoutRow
      : window.openSubmenu === "visibility" ? visibilityRow
      : window.openSubmenu === "background" ? backgroundRow
      : null

    visible: menu.visible && window.settingsMenu && !!row
    width: Math.max(Style.space(140), Math.ceil(widestOf(true))) + padding * 2
    height: submenuColumn.implicitHeight + padding * 2
    x: window.submenuX(submenu)
    y: window.submenuY(row, submenu)
    radius: Style.cornerRadius
    color: Commons.Color.popups.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    padding: Style.spacing.sm

    Column {
      id: submenuColumn
      x: submenu.contentLeftInset
      y: submenu.contentTopInset
      width: submenu.width - submenu.contentLeftInset - submenu.contentRightInset

      Repeater {
        model: [["top", Commons.I18n.t("dock.positionTop")], ["bottom", Commons.I18n.t("dock.positionBottom")], ["left", Commons.I18n.t("dock.positionLeft")], ["right", Commons.I18n.t("dock.positionRight")]]

        // Each row acts, then closes the menu: the actions read its item.
        delegate: PopupMenuRow {
          required property var modelData

          // The bar's edge is no place for the dock, so it isn't offered.
          visible: window.openSubmenu === "position" && modelData[0] !== window.barEdge
          text: modelData[1]
          checked: window.position === modelData[0]
          onTriggered: {
            if (modelData[0] !== window.position) window.moveTo(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["dwindle", Commons.I18n.t("dock.layoutTiling")], ["floating", Commons.I18n.t("dock.layoutFloating")], ["scrolling", Commons.I18n.t("dock.layoutScrolling")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "layout"
          text: modelData[1]
          // The layout of the workspace being looked at, which picking one
          // switches along with the default.
          checked: !!window.dock && (window.dock.modes[window.workspaceId] || "dwindle") === modelData[0]
          onTriggered: {
            window.setLayout(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["always", Commons.I18n.t("dock.visibilityAlways")], ["first-app", Commons.I18n.t("dock.visibilityFirstApp")], ["hidden", Commons.I18n.t("dock.visibilityHidden")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "visibility"
          text: modelData[1]
          checked: !!window.dock && window.dock.visibility === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock visibility " + modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["auto", Commons.I18n.t("dock.backgroundAuto")], ["glassy", Commons.I18n.t("dock.backgroundGlassy")], ["none", Commons.I18n.t("dock.backgroundClear")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "background"
          text: modelData[1]
          checked: !!window.dock && window.dock.background === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock background " + modelData[0])
            window.closeMenu()
          }
        }
      }
    }
  }
}
