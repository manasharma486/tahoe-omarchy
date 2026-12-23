// SPDX-License-Identifier: GPL-3.0-or-later
// Usage:  node modules/overview/tests/run.js
//
// Runs the pure-logic tests of the overview module under Node: each library
// (guard.js, model.js, filter.js, layout.js, one directory up) against its
// cases_<name>.js file here, with the harness in harness.js. Every failure is
// printed on a line starting with FAIL, then the totals; the exit status is 0
// when everything passed and 1 otherwise. The same suites run inside
// Quickshell's own JavaScript engine with:  qs -p modules/overview/tests
//
// A syntax error in a library comes without a line number, because
// `new Function` does not give one. To find it:
//   sed 's/^\.pragma library$//' modules/overview/layout.js | node --check -
"use strict";

const fs = require("fs");
const path = require("path");
const Harness = require("./harness.js");

const SUITES = ["guard", "model", "filter", "layout"];
const MODULE_DIR = path.join(__dirname, "..");

// `.pragma library` is a QML directive and a syntax error for Node. The line
// is blanked, not removed, so the lines below it keep their numbers.
const PRAGMA_LINE = /^[ \t]*\.pragma[ \t]+library[ \t]*$/m;

// `new Function` puts its body on line 3 of the function it compiles. Two
// leading lines that are blank or a // comment are dropped to make up for it:
// the line numbers V8 reports for library code (<anonymous>:LINE:COLUMN) are
// then those of the file.
const TWO_LEADING_LINES = /^(?:[ \t]*(?:\/\/[^\n]*)?\r?\n){2}/;

// Evaluates one library and returns what it exports.
function loadLibrary(file) {
    const text = fs.readFileSync(file, "utf8");
    const source = text.replace(PRAGMA_LINE, "").replace(TWO_LEADING_LINES, "");
    const sandbox = { exports: {} };
    const evaluate = new Function("module", "exports", source);
    evaluate(sandbox, sandbox.exports);
    const api = sandbox.exports;
    if (api === null || typeof api !== "object" || Object.keys(api).length === 0) {
        throw new Error("the library exported nothing");
    }
    return api;
}

// Why one file could not be loaded, on one line.
function reason(file, error) {
    const isError = error instanceof Error;
    const text = path.basename(file) + ": " + (isError ? error.message : String(error));
    const first = isError && typeof error.stack === "string" ? error.stack.split("\n")[0] : "";
    // Node starts the stack of a syntax error in a required file with "<path>:<line>".
    if (/:\d+$/.test(first)) {
        return text + " (" + first + ")";
    }
    if (error instanceof SyntaxError) {
        return text + " (line unknown, see the top of " + path.basename(__filename) + ")";
    }
    return text;
}

const tester = Harness.makeTester(function (line) {
    console.log(line);
});

for (const name of SUITES) {
    const libraryFile = path.join(MODULE_DIR, name + ".js");
    const casesFile = path.join(__dirname, "cases_" + name + ".js");
    let lib = null;
    let cases = null;
    try {
        lib = loadLibrary(libraryFile);
    } catch (error) {
        console.log("FAIL " + name + ": " + reason(libraryFile, error));
    }
    try {
        cases = require(casesFile);
    } catch (error) {
        console.log("FAIL " + name + ": " + reason(casesFile, error));
    }
    // What could not be loaded is still null here: runSuite() counts that as a failure.
    Harness.runSuite(name, lib, cases, tester);
}

console.log("tahoe-overview tests: " + SUITES.length + " suites (" + SUITES.join(", ") + "), Node " + process.version);
process.exitCode = tester.finish() ? 0 : 1;
