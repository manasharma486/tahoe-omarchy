// Derived from lickintosh src/ui/topbar/notch/NotchDashboard.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.modules.notch.dashboard

ColumnLayout {
    id: root
    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        NotchTabBar {
            id: tabBar
            Layout.fillWidth: true
        }

        AmbientBadges {
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        }
    }

    PageLoader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        index: tabBar.currentIndex
        pages: [dashboardComp, performanceComp]
    }

    Component { id: dashboardComp;   DashboardPage {} }
    Component { id: performanceComp; PerformancePage {} }
}
