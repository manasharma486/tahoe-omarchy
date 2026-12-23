// SPDX-License-Identifier: GPL-3.0-or-later
// Runs the pure-logic tests of the overview module inside Quickshell's own
// JavaScript engine:   qs -p <shell dir>/modules/overview/tests
// It opens no window, prints the result to the log and exits (status 1 on failure).
import QtQuick
import Quickshell
import Quickshell.Io
import "harness.js" as Harness
import "cases_guard.js" as GuardCases
import "cases_model.js" as ModelCases
import "cases_filter.js" as FilterCases
import "cases_layout.js" as LayoutCases

ShellRoot {
    id: root

    // The libraries live one directory up, outside this test shell, so they
    // are read as text and evaluated the way the Node runner does it.
    readonly property string moduleDir: Quickshell.shellDir + "/.."

    FileView { id: guardFile;  path: root.moduleDir + "/guard.js";  blockLoading: true; printErrors: false }
    FileView { id: modelFile;  path: root.moduleDir + "/model.js";  blockLoading: true; printErrors: false }
    FileView { id: filterFile; path: root.moduleDir + "/filter.js"; blockLoading: true; printErrors: false }
    FileView { id: layoutFile; path: root.moduleDir + "/layout.js"; blockLoading: true; printErrors: false }

    // Returns what one library exports, or null after logging why not.
    function load(view, name) {
        var source = ""
        try {
            source = view.text()
        } catch (e) {
            source = ""
        }
        if (typeof source !== "string" || source === "") {
            console.warn("tahoe-overview tests: cannot read " + root.moduleDir + "/" + name)
            return null
        }
        try {
            // `.pragma library` is a QML directive, not JavaScript: the line is blanked.
            source = source.replace(/^[ \t]*\.pragma[ \t]+library[ \t]*$/m, "")
            // The engine puts the body on line 2 of the function it compiles, so one
            // leading comment line is dropped and errors keep the file's line numbers.
            source = source.replace(/^[ \t]*(?:\/\/[^\n]*)?\r?\n/, "")
            var module = { exports: {} }
            var fn = new Function("module", "exports", source)
            fn(module, module.exports)
            if (Object.keys(module.exports).length === 0)
                throw new Error("the library exported nothing")
            return module.exports
        } catch (e) {
            console.warn("tahoe-overview tests: cannot load " + name + ": " + e)
            return null
        }
    }

    function runAll() {
        var ok = false
        try {
            var tester = Harness.makeTester(function(line) { console.log(line) })
            Harness.runSuite("guard", root.load(guardFile, "guard.js"), GuardCases, tester)
            Harness.runSuite("model", root.load(modelFile, "model.js"), ModelCases, tester)
            Harness.runSuite("filter", root.load(filterFile, "filter.js"), FilterCases, tester)
            Harness.runSuite("layout", root.load(layoutFile, "layout.js"), LayoutCases, tester)
            ok = tester.finish()
        } catch (e) {
            console.warn("tahoe-overview tests: the runner itself failed: " + e)
        }
        // Always exit, also when the runner itself failed, so that nothing is left running.
        Qt.exit(ok === true ? 0 : 1)
    }

    Timer {
        interval: 50
        running: true
        onTriggered: root.runAll()
    }
}
