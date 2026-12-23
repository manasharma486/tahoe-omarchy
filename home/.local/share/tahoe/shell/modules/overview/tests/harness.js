// SPDX-License-Identifier: GPL-3.0-or-later
// A tiny test harness for the pure-JavaScript libraries of the overview module
// (guard.js, model.js, filter.js, layout.js). It has no dependencies and is
// plain ES5 made of function declarations only, because the same file is
// loaded by Node (run.js: require) and by Quickshell's QML engine (shell.qml:
// import "harness.js" as Harness). Keep it free of `.pragma` and of imports.

// Where two values first differ, or null when they are equal in the sense of
// deepEqual(). A difference is [path, a, b]: the place ("" for the two values
// themselves, "[2].name" for a place inside them) and what is there on each
// side. depth is 0 for the two values handed in and one more for every level
// of nesting.
function firstDifference(a, b, depth) {
    var kind;
    var keys;
    var found;
    var i;
    if (depth > 32) {
        return [" (nested deeper than 32 levels)", a, b];
    }
    if (a === b) {
        return null;
    }
    // NaN is the only value that differs from itself.
    if (a !== a && b !== b) {
        return null;
    }
    if (a === null || b === null || typeof a !== "object" || typeof b !== "object") {
        return ["", a, b];
    }
    kind = Object.prototype.toString.call(a);
    if (kind !== Object.prototype.toString.call(b)) {
        return ["", a, b];
    }
    if (kind === "[object Array]") {
        if (a.length !== b.length) {
            return [".length", a.length, b.length];
        }
        for (i = 0; i < a.length; i += 1) {
            found = firstDifference(a[i], b[i], depth + 1);
            if (found !== null) {
                found[0] = "[" + i + "]" + found[0];
                return found;
            }
        }
        return null;
    }
    if (kind === "[object Date]") {
        return firstDifference(a.getTime(), b.getTime(), depth);
    }
    if (kind !== "[object Object]") {
        return ["", a, b];
    }
    keys = Object.keys(a);
    for (i = 0; i < keys.length; i += 1) {
        if (!Object.prototype.propertyIsEnumerable.call(b, keys[i])) {
            return ["." + keys[i] + " (only in actual)", a[keys[i]], undefined];
        }
        found = firstDifference(a[keys[i]], b[keys[i]], depth + 1);
        if (found !== null) {
            found[0] = "." + keys[i] + found[0];
            return found;
        }
    }
    keys = Object.keys(b);
    for (i = 0; i < keys.length; i += 1) {
        if (!Object.prototype.propertyIsEnumerable.call(a, keys[i])) {
            return ["." + keys[i] + " (only in expected)", undefined, b[keys[i]]];
        }
    }
    return null;
}

// Structural equality. Primitives compare with === (and NaN equals NaN),
// arrays by length and order, plain objects by their own enumerable keys in
// any order, dates by their time. An array never equals a non-array, null
// only equals null, and any other kind of object (a RegExp, an Error, a
// function) only equals itself. Below 32 levels of nesting the comparison
// gives up and answers false, so it also ends on values that contain
// themselves.
function deepEqual(a, b) {
    return firstDifference(a, b, 0) === null;
}

// A short printable form of a value for failure messages, at most 300
// characters long.
function show(value) {
    var text;
    if (value === undefined) {
        return "undefined";
    }
    if (typeof value === "number") {
        // JSON would print NaN and the infinities as null.
        return String(value);
    }
    try {
        // JSON drops undefined and functions and turns NaN into null. Inside
        // arrays and objects they are shown as "<undefined>", "<NaN>", ...
        text = JSON.stringify(value, function (key, item) {
            if (item === undefined) {
                return "<undefined>";
            }
            if (typeof item === "number" && !isFinite(item)) {
                return "<" + String(item) + ">";
            }
            if (typeof item === "function") {
                return "<function>";
            }
            return item;
        });
    } catch (error) {
        text = undefined;
    }
    if (typeof text !== "string") {
        try {
            text = String(value);
        } catch (error2) {
            text = "<unprintable>";
        }
    }
    if (text.length > 300) {
        text = text.substring(0, 297) + "...";
    }
    return text;
}

// An exception on one line: "TypeError: ..." for an error object, show() of
// anything else that was thrown.
function errorText(error) {
    var text = "";
    try {
        if (error !== null && typeof error === "object" && typeof error.message === "string") {
            text = error.message;
            if (typeof error.name === "string" && error.name !== "") {
                text = error.name + ": " + text;
            }
        }
    } catch (ignored) {
        text = "";
    }
    return text === "" ? show(error) : text;
}

// errorText(), followed on lines of their own by the stack frames above
// runSuite() when the engine gives a stack: they say which line of the case
// file and of the library was running.
function describeError(error) {
    var text = errorText(error);
    var frames = [];
    var lines;
    var line;
    var i;
    try {
        if (error !== null && typeof error === "object" && typeof error.stack === "string") {
            lines = error.stack.split("\n");
            for (i = 0; i < lines.length && frames.length < 6; i += 1) {
                line = lines[i].trim();
                if (line.indexOf("runSuite") !== -1) {
                    break;
                }
                // A frame ends with ":<line>" or ":<line>:<column>)".
                if (/:\d+\)?$/.test(line)) {
                    frames.push(line);
                }
            }
        }
    } catch (ignored) {
        frames = [];
    }
    if (frames.length > 0) {
        text += "\n    " + frames.join("\n    ");
    }
    return text;
}

// Makes a tester. `print` is a function taking one string, used for output.
//   t.group(name)                              names the checks that follow (the
//                                              prefix of their failure lines)
//   t.eq(actual, expected, label)              passes when deepEqual(actual, expected)
//   t.ok(value, label)                         passes only when value === true
//   t.near(actual, expected, tolerance, label) passes when both are finite numbers
//                                              no further apart than tolerance
//   t.fail(label, message)                     counts one failure
//   t.passed, t.failed                         counters, readable at any time
//   t.finish()                                 prints the totals, true when nothing failed
// A check that passes prints nothing and returns true. One that fails returns
// false and prints one line at once:
//   FAIL <group> / <label>: got <actual>, expected <expected>
// For arrays and objects, eq() adds where the two first differ:
//   ...; first difference at $[2].name: got "a", expected "b"
function makeTester(print) {
    var tester = { passed: 0, failed: 0 };
    var groupName = "";

    // Counts one failure and prints its line.
    function report(label, message) {
        var title = label === undefined || label === null ? "(no label)" : String(label);
        if (groupName !== "") {
            title = groupName + " / " + title;
        }
        tester.failed += 1;
        print("FAIL " + title + ": " + message);
    }

    // Counts one check.
    function record(good, label, actual, expected, note) {
        if (good === true) {
            tester.passed += 1;
            return true;
        }
        report(label, "got " + show(actual) + ", expected " + show(expected) + note);
        return false;
    }

    if (typeof print !== "function") {
        throw new TypeError("makeTester(print): print must be a function taking one string");
    }

    tester.group = function (name) {
        groupName = name === undefined || name === null ? "" : String(name);
    };

    tester.eq = function (actual, expected, label) {
        var found;
        var note = "";
        try {
            found = firstDifference(actual, expected, 0);
        } catch (error) {
            // A value that cannot even be read, such as a getter that throws.
            report(label, "the values could not be compared: " + errorText(error));
            return false;
        }
        if (found !== null && found[0] !== "") {
            note = "; first difference at $" + found[0] + ": got " + show(found[1])
                + ", expected " + show(found[2]);
        }
        return record(found === null, label, actual, expected, note);
    };

    tester.ok = function (value, label) {
        return record(value === true, label, value, true, "");
    };

    tester.near = function (actual, expected, tolerance, label) {
        var good = typeof actual === "number" && typeof expected === "number"
            && isFinite(actual) && isFinite(expected)
            && Math.abs(actual - expected) <= tolerance;
        return record(good, label, actual, expected, " (tolerance " + show(tolerance) + ")");
    };

    tester.fail = function (label, message) {
        report(label, String(message));
        return false;
    };

    tester.finish = function () {
        print("tahoe-overview tests: " + tester.passed + " passed, " + tester.failed + " failed");
        return tester.failed === 0;
    };

    return tester;
}

// Runs one suite, cases.run(lib, tester), under the group `name`. While the
// cases run, their own t.group("part") names a part of the suite, so that a
// failure line reads "FAIL <name> / part / <label>: ...". A library that did
// not load, a case file without run(), an exception and cases that check
// nothing each count as ONE failure labelled "suite did not run", so a crash
// never looks like success. Returns true when the cases ran to their end and
// checked something.
function runSuite(name, lib, cases, tester) {
    var suite = String(name);
    var setGroup = tester.group;
    var before = tester.passed + tester.failed;
    var reason = "";
    var ran = false;
    tester.group(suite);
    if (lib === null || lib === undefined) {
        reason = "the library could not be loaded";
    } else if (cases === null || cases === undefined || typeof cases.run !== "function") {
        reason = "the case file could not be loaded or defines no run(L, t)";
    } else {
        tester.group = function (part) {
            var text = part === undefined || part === null ? "" : String(part);
            setGroup.call(tester, text === "" || text === suite ? suite : suite + " / " + text);
        };
        try {
            cases.run(lib, tester);
            ran = tester.passed + tester.failed > before;
            reason = "the cases made no checks";
        } catch (error) {
            reason = describeError(error);
        }
        // Back to the plain group(), and to the suite's own name.
        tester.group = setGroup;
        tester.group(suite);
    }
    if (!ran) {
        tester.fail("suite did not run", reason);
    }
    return ran;
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { deepEqual: deepEqual, show: show, makeTester: makeTester, runSuite: runSuite };
}
