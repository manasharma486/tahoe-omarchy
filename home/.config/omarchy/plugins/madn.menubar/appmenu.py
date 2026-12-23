"""Optional local AppMenu bridge. Only follow a unique menu owned by the focused PID."""
import json
import sys

try:
    from gi.repository import Gio, GLib
except ImportError:
    print("null")
    sys.exit()


def call(destination, path, interface, method, signature="()", args=()):
    return bus.call_sync(destination, path, interface, method, GLib.Variant(signature, args),
                         None, Gio.DBusCallFlags.NO_AUTO_START, 350, None).unpack()


def rows(nodes, depth=0):
    result = []
    for ident, props, children in nodes[:100]:
        if not props.get("visible", True):
            continue
        if props.get("type") == "separator":
            result.append({"sep": True})
            continue
        title = str(props.get("label", "")).replace("__", "\0").replace("_", "").replace("\0", "_")[:96]
        if not title:
            continue
        row = {"label": title, "native": ident, "disabled": not props.get("enabled", True)}
        if children or props.get("children-display") == "submenu":
            row["children"] = rows(children, depth + 1) if depth < 5 else []
            row["disabled"] |= not row["children"]
            row["hint"] = "›"
        elif props.get("toggle-state") == 1:
            row["hint"] = "✓"
        result.append(row)
    return result


def main():
    dbus = ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus")
    registrar = "com.canonical.AppMenu.Registrar"
    if len(sys.argv) == 1:
        return call(*dbus, "NameHasOwner", "(s)", (registrar,))[0]
    pid = int(sys.argv[1])
    registrations, = call(registrar, "/com/canonical/AppMenu/Registrar", registrar, "GetMenus")
    matches = set()
    for _, service, path in registrations[:80]:
        if not service.startswith(":"):
            continue
        try:
            owner, = call(*dbus, "GetConnectionUnixProcessID", "(s)", (service,))
        except GLib.Error:
            continue
        if owner == pid:
            matches.add((service, path))
    if len(matches) != 1:
        return None
    service, path = matches.pop()
    target = (service, path, "com.canonical.dbusmenu")
    if len(sys.argv) == 5:
        if [service, path] != sys.argv[2:4]:
            return None
        call(*target, "Event", "(isvu)", (int(sys.argv[4]), "clicked", GLib.Variant("i", 0), 0))
        return True
    props = ["type", "label", "visible", "enabled", "children-display", "toggle-state"]
    _, (_, _, children) = call(*target, "GetLayout", "(iias)", (0, 6, props))
    menus = [{"title": row["label"], "items": row["children"]}
             for row in rows(children) if row.get("children") and not row["disabled"]]
    return {"service": service, "path": path, "menus": menus}


if __name__ == "__main__":
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        print(json.dumps(main()))
    except (GLib.Error, ValueError, TypeError, AttributeError, KeyError):
        print("null")
