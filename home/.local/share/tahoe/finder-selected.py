#!/usr/bin/python3 -I
"""Read one selected file in the active local PCManFM-Qt folder via AT-SPI.

Do not activate controls or synthesize key presses. Missing accessibility
support, ambiguous windows or selections, and virtual folders yield no path.
"""
from pathlib import Path
import sys

try:
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, GLib
except (ImportError, ValueError):
    sys.exit()


def children(parent):
    for index in range(min(parent.get_child_count(), 128)):
        child = parent.get_child_at_index(index)
        if child:
            yield child


def showing(node):
    return node.get_state_set().contains(Atspi.StateType.SHOWING)


def file_views(node, in_tab=False, depth=0):
    role = node.get_role()
    if depth > 14 or role in (Atspi.Role.TOOL_BAR, Atspi.Role.MENU_BAR, Atspi.Role.COMBO_BOX):
        return
    if role in (Atspi.Role.LIST, Atspi.Role.TREE, Atspi.Role.TREE_TABLE, Atspi.Role.TABLE):
        if in_tab and showing(node):
            yield node
        return
    for child in children(node):
        yield from file_views(child, in_tab or role == Atspi.Role.LAYERED_PANE, depth + 1)


def local_name(name):
    return bool(name and name not in (".", "..") and "/" not in name and "\n" not in name and "\r" not in name)


def breadcrumb(node, depth=0):
    if depth > 8:
        return
    for child in children(node):
        if child.get_role() == Atspi.Role.CHECK_BOX:
            yield child.get_name()
        elif child.get_role() in (Atspi.Role.FILLER, Atspi.Role.PANEL):
            yield from breadcrumb(child, depth + 1)


def selected(pid):
    if pid <= 0 or Path(f"/proc/{pid}/exe").resolve() != Path("/usr/bin/pcmanfm-qt").resolve():
        return
    Atspi.init()
    Atspi.set_timeout(160, 300)
    app = next((a for a in children(Atspi.get_desktop(0))
                if a.get_name() == "pcmanfm-qt" and a.get_process_id() == pid), None)
    if not app:
        return
    frames = [f for f in children(app) if f.get_role() == Atspi.Role.FRAME and showing(f)]
    if len(frames) != 1:
        frames = [f for f in frames if f.get_state_set().contains(Atspi.StateType.ACTIVE)]
    if len(frames) != 1:
        return
    frame = frames[0]
    views = list(file_views(frame))
    if len(views) != 1:
        return
    view = views[0]
    count = view.get_n_selected_children()
    if view.get_role() == Atspi.Role.LIST:
        if count != 1:
            return
    elif not count or count != view.get_n_columns():
        return
    item = view.get_selected_child(0)
    if not item or not item.get_state_set().contains(Atspi.StateType.SELECTED):
        return
    filename = item.get_name()
    if not local_name(filename):
        return
    # The path bar exports its child buttons from the current folder to /.
    for toolbar in children(frame):
        if toolbar.get_role() != Atspi.Role.TOOL_BAR or not showing(toolbar):
            continue
        for section in children(toolbar):
            if section.get_role() != Atspi.Role.FILLER:
                continue
            parts = list(breadcrumb(section))
            if not parts or parts[-1] != "/" or not all(map(local_name, parts[:-1])):
                continue
            location = Path("/", *reversed(parts[:-1]), filename)
            if location.is_file() or location.is_dir():
                print(location)
                return


if __name__ == "__main__":
    try:
        selected(int(sys.argv[1]))
    except (IndexError, ValueError, GLib.Error, OSError, AttributeError, TypeError):
        pass
