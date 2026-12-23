// Never instantiated, and it must stay that way.
//
// Quickshell only knows the directories it reaches by following imports from
// shell.qml. shell.qml imports qs.core, so this file is read by the scanner,
// and these lines make it scan each module's directory and, through the
// module's own files, everything they import (qs.components, sub-directories).
// ModuleSlot can then load modules/<name>/<Name>.qml by URL.
//
// The imports are here rather than in shell.qml because an import of a
// directory that is missing or empty is fatal for the file that is compiled
// with it. This file is never compiled; for the scanner a missing directory
// is one warning.
import QtQuick
import qs.modules.notch
import qs.modules.desktop
import qs.modules.switcher
import qs.modules.notifcenter
import qs.modules.overview

QtObject {
}
