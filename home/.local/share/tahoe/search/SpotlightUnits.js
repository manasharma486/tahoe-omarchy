// SPDX-License-Identifier: GPL-3.0-or-later
// From lickintosh (src/ui/topbar/statusarea/spotlight/SpotlightUnits.js),
// licensed GPL-3.0-or-later; the licence text is in
// ../licenses/lickintosh-GPL-3.0-LICENSE.
// Modified 2026-12-23 for the Tahoe Spotlight (Search.qml): this header added;
// the conversion code is unchanged.
.pragma library

var UNITS = {
    length: { base: "m", units: {
        mm: 0.001, millimetre: 0.001, millimetres: 0.001, millimeter: 0.001, millimeters: 0.001, "millimètre": 0.001, "millimètres": 0.001,
        cm: 0.01, centimetre: 0.01, centimetres: 0.01, centimeter: 0.01, centimeters: 0.01, "centimètre": 0.01, "centimètres": 0.01,
        m: 1, metre: 1, metres: 1, meter: 1, meters: 1, "mètre": 1, "mètres": 1,
        km: 1000, kilometre: 1000, kilometres: 1000, kilometer: 1000, kilometers: 1000, "kilomètre": 1000, "kilomètres": 1000,
        "in": 0.0254, inch: 0.0254, inches: 0.0254, pouce: 0.0254, pouces: 0.0254,
        ft: 0.3048, foot: 0.3048, feet: 0.3048, pied: 0.3048, pieds: 0.3048,
        yd: 0.9144, yard: 0.9144, yards: 0.9144,
        mi: 1609.344, mile: 1609.344, miles: 1609.344 } },
    mass: { base: "kg", units: {
        mg: 0.000001, g: 0.001, gramme: 0.001, grammes: 0.001, gram: 0.001, grams: 0.001,
        kg: 1, kilo: 1, kilos: 1, kilogramme: 1, kilogrammes: 1, kilogram: 1, kilograms: 1,
        t: 1000, tonne: 1000, tonnes: 1000,
        oz: 0.028349523125, ounce: 0.028349523125, ounces: 0.028349523125, once: 0.028349523125, onces: 0.028349523125,
        lb: 0.45359237, lbs: 0.45359237, pound: 0.45359237, pounds: 0.45359237, livre: 0.45359237, livres: 0.45359237 } },
    volume: { base: "L", units: {
        ml: 0.001, millilitre: 0.001, millilitres: 0.001, cl: 0.01, dl: 0.1,
        l: 1, litre: 1, litres: 1, liter: 1, liters: 1,
        m3: 1000, gal: 3.785411784, gallon: 3.785411784, gallons: 3.785411784,
        qt: 0.946352946, quart: 0.946352946, quarts: 0.946352946,
        pt: 0.473176473, pint: 0.473176473, pints: 0.473176473,
        cup: 0.2365882365, cups: 0.2365882365, tasse: 0.2365882365, tasses: 0.2365882365,
        tbsp: 0.01478676478, tsp: 0.00492892159,
        floz: 0.0295735295625, "fl oz": 0.0295735295625 } },
    speed: { base: "m/s", units: {
        "m/s": 1, "km/h": 1 / 3.6, kmh: 1 / 3.6, kph: 1 / 3.6, "kmph": 1 / 3.6,
        mph: 0.44704, kn: 0.514444444, knot: 0.514444444, knots: 0.514444444, "nœud": 0.514444444, "nœuds": 0.514444444,
        "ft/s": 0.3048 } },
    area: { base: "m2", units: {
        mm2: 0.000001, cm2: 0.0001, m2: 1, km2: 1000000, ha: 10000, hectare: 10000, hectares: 10000,
        acre: 4046.8564224, acres: 4046.8564224, ft2: 0.09290304, sqft: 0.09290304, in2: 0.00064516, mi2: 2589988.110336 } },
    data: { base: "B", units: {
        bit: 0.125, bits: 0.125, b: 1, o: 1, octet: 1, octets: 1, byte: 1, bytes: 1,
        kb: 1000, ko: 1000, mb: 1000000, mo: 1000000, gb: 1e9, go: 1e9, tb: 1e12, to: 1e12, pb: 1e15,
        kib: 1024, kio: 1024, mib: 1048576, mio: 1048576, gib: 1073741824, gio: 1073741824, tib: 1099511627776, tio: 1099511627776 } },
    time: { base: "s", units: {
        ms: 0.001, s: 1, sec: 1, seconde: 1, secondes: 1, second: 1, seconds: 1,
        min: 60, minute: 60, minutes: 60,
        h: 3600, hr: 3600, heure: 3600, heures: 3600, hour: 3600, hours: 3600,
        d: 86400, jour: 86400, jours: 86400, day: 86400, days: 86400,
        week: 604800, weeks: 604800, semaine: 604800, semaines: 604800,
        year: 31557600, years: 31557600, an: 31557600, ans: 31557600 } },
    pressure: { base: "Pa", units: {
        pa: 1, kpa: 1000, hpa: 100, mbar: 100, bar: 100000, psi: 6894.757293168, atm: 101325, mmhg: 133.322387415 } }
}

var TEMPERATURE = { c: 1, "°c": 1, celsius: 1, f: 1, "°f": 1, fahrenheit: 1, k: 1, kelvin: 1 }

var SEPARATORS = "in|to|en|vers|dans|->|→|=|=>"

var DISPLAY = { "in": "in", "fl oz": "fl oz" }

function _find(unit) {
    var u = unit.trim().toLowerCase().replace(/\s+/g, " ")
    if (u.charAt(0) === "°") u = u
    for (var cat in UNITS) {
        if (UNITS[cat].units.hasOwnProperty(u)) return { cat: cat, factor: UNITS[cat].units[u], unit: u }
    }
    if (TEMPERATURE.hasOwnProperty(u)) {
        var t = u.replace("°", "").replace("celsius", "c").replace("fahrenheit", "f").replace("kelvin", "k")
        return { cat: "temperature", scale: t, unit: u }
    }
    return null
}

function _toKelvin(v, s) { return s === "c" ? v + 273.15 : (s === "f" ? (v - 32) * 5 / 9 + 273.15 : v) }
function _fromKelvin(k, s) { return s === "c" ? k - 273.15 : (s === "f" ? (k - 273.15) * 9 / 5 + 32 : k) }

function format(n, decimalComma) {
    var a = Math.abs(n)
    var s
    if (a === 0) s = "0"
    else if (a >= 1e12 || a < 1e-6) s = n.toExponential(4).replace(/\.?0+e/, "e")
    else {
        var digits = a >= 1000 ? 2 : (a >= 1 ? 5 : 6)
        s = n.toFixed(digits).replace(/\.?0+$/, "")
        if (s === "-0") s = "0"
    }
    return decimalComma ? s.replace(".", ",") : s
}

function convert(text, decimalComma) {
    var m = /^\s*(-?\d+(?:[.,]\d+)?)\s*([^\d\s.,][^\s]*(?: [^\s]+)?)\s+(?:in|to|en|vers|dans|->|→|=>|=)\s+([^\d\s.,][^\s]*(?: [^\s]+)?)\s*$/i.exec(text || "")
    if (!m) return { ok: false }
    var value = parseFloat(m[1].replace(",", "."))
    var from = _find(m[2]), to = _find(m[3])
    if (!from || !to || from.cat !== to.cat) return { ok: false }
    var result
    if (from.cat === "temperature") {
        result = _fromKelvin(_toKelvin(value, from.scale), to.scale)
    } else {
        result = value * from.factor / to.factor
    }
    var fromLabel = m[2].trim()
    var toLabel = m[3].trim()
    var shown = format(result, decimalComma)
    return {
        ok: true, value: shown, number: result,
        display: shown + " " + toLabel,
        detail: format(value, decimalComma) + " " + fromLabel + " = " + shown + " " + toLabel
    }
}
