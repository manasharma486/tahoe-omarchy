"""Offscreen integration check. Never reads a personal location or calls a weather API."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import itertools
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading
import time
import unittest


def place(state, lat, lon):
    return dict(name="Springfield", admin1=state, country="United States", latitude=lat, longitude=lon)


TWO = {"results": [place("Illinois", 39.8, -89.6), place("Missouri", 37.2, -93.3)]}
ONE = {"results": [place("Missouri", 37.2, -93.3)]}
WHERE = dict(success=True, latitude=37.2, longitude=-93.3, city="Springfield")
SPOT = "/v1/forecast?latitude=37.2&longitude=-93.3&"
FORECAST = {
    "current": dict(temperature_2m=22, relative_humidity_2m=42, apparent_temperature=23,
                    weather_code=1, wind_speed_10m=3, is_day=1, time="2020-10-01T12:00"),
    "daily": dict(time=["2020-10-01"], temperature_2m_max=[25],
                  temperature_2m_min=[15], weather_code=[1]),
    "hourly": dict(time=["2020-10-01T12:00"], temperature_2m=[22], is_day=[1], weather_code=[1]),
}


def routes(search=TWO, ip=None, forecast=lambda n: True):
    """Replies of the local service; None is a 503. forecast(n) decides the n-th forecast (from 1)."""
    count = [0]

    def route(path):
        if path.startswith("/v1/search?"):
            return search
        if path == "/":  # the IP lookup: only the path of its URL survives the rewrite
            return ip
        if path.startswith(SPOT):
            count[0] += 1
            return FORECAST if forecast(count[0]) else None
        return None
    return route


class LocalWeather(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        with self.server.lock:
            self.server.hits.append((time.time(), self.path))
            data = self.server.route(self.path)
        if data is None:
            self.send_error(503)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())


class Server(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        pass  # a client that quit while a reply was on its way


# Drive the real Weather page in a disposable copy. This avoids any test-only
# interfaces in the installed Settings app, and exercises the actual input fields.
DRIVER = """
    Timer {
        interval: 80
        repeat: true
        running: true
        property int step: 0
        onTriggered: {
            if (!ShellConfig.ready || search.busy || WeatherState.loading) return
            console.log("step", step, root.message, WeatherState.error, WeatherState.loc)
            if (step === 0) {
                if (root.saved) {
                    if (WeatherState.available && WeatherState.tempC === 22)
                        console.log("restored", WeatherState.loc)
                    root.mode = "manual"
                    position.text = "0, 0"
                    root.apply()
                    step = 4
                    return
                }
                query.text = "Springfield"
                root.findCity()
            } else if (step === 1) {
                console.log("matches", root.results.length, root.chosen === null)
                root.selection = 1
                root.apply()
            } else if (step === 2) {
                root.mode = "manual"
                position.text = "91,180"
                root.apply()
            } else if (step === 3) {
                console.log("selected", WeatherState.loc, WeatherState.tempC)
                Qt.quit()
            } else if (step === 4) {
                console.log("offline", !!WeatherState.error, WeatherState.available)
                root.clearLocation()
            } else {
                console.log("cleared", WeatherState.needsLocation)
                Qt.quit()
            }
            step++
        }
    }
"""

# Headless observer of the weather service. Every 20 ms it logs the state if it
# changed (a poll sees only settled states, never the middle of an update),
# saves the location the same way Settings does, then runs the scenario's steps.
PROBE = """
import Quickshell
import QtQuick
import qs.services
ShellRoot {
    id: probe
    property int step: 0
    property real since: 0
    property string last: ""
    // True once the calling condition has held for ms.
    function held(ms) {
        if (!since) since = Date.now()
        if (Date.now() - since < ms) return false
        since = 0
        return true
    }
    Timer {
        interval: 20
        repeat: true
        running: true
        onTriggered: {
            const w = WeatherState
            const now = JSON.stringify({ready: ShellConfig.ready, needs: w.needsLocation, available: w.available,
                current: w.current, kind: w.errorKind, error: w.error, loc: w.loc, city: w.city, temp: w.tempC,
                updated: w.updatedAt > 0, delay: w._retryDelay})
            if (now !== probe.last) { probe.last = now; console.log("SNAP", Date.now(), now) }
            if (!ShellConfig.ready) return
            if (probe.step === 0) { console.log("SEED", @SEED@); probe.step = 1; return }
            @STEPS@
        }
    }
}
"""

# The literal defaults of WeatherState.qml, replaced in the copy by short ones.
TIMING = dict(refreshMs=3600000, refreshMarginMs=300000, staleMs=21600000,
              retryMinMs=15000, retryMaxMs=300000, tickMs=30000)


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class Weather(unittest.TestCase):
    def setUp(self):
        root = Path(__file__).resolve().parents[1]
        source = root / "home/.local/share/tahoe/shell"
        if not source.exists():
            source = root / "shell"
        source = Path(os.environ.get("TAHOE_SHELL_DIR", source))
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = base = Path(temp.name)
        self.server = Server(("127.0.0.1", 0), LocalWeather)
        self.addCleanup(self.server.server_close)
        self.server.lock = threading.Lock()
        self.server.hits = []
        self.server.route = routes()
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.shutdown)
        self.shell = base / "shell"
        shutil.copytree(source, self.shell)
        # Intercept every request at the transport boundary, including an
        # accidental IP lookup. An unmatched route simulates service failure.
        origin = f"http://127.0.0.1:{self.server.server_port}"
        self.patch("services/WeatherRequest.qml", 'xhr.open("GET", url)',
                   'xhr.open("GET", "' + origin + '" + url.slice(url.indexOf("/", 8)))')
        # Nothing of the session (display, bus, runtime directory, proxies)
        # reaches the shell under test.
        run = base / "run"
        run.mkdir(mode=0o700)
        run.chmod(0o700)
        self.env = {k: v for k, v in os.environ.items() if k in ("PATH", "LANG") or k.startswith("LC_")}
        self.env.setdefault("PATH", os.defpath)
        self.env.setdefault("LANG", "C.UTF-8")
        self.env.update(
            HOME=str(base), QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", QS_NO_RELOAD_POPUP="1",
            TAHOE_SETTINGS_PAGE="Weather", TAHOE_CONFIG_DIR=str(base / "config"),
            XDG_RUNTIME_DIR=str(run), XDG_STATE_HOME=str(base / "state"), XDG_CONFIG_HOME=str(base / ".config"),
            XDG_CACHE_HOME=str(base / "cache"), XDG_DATA_HOME=str(base / "data"),
            DBUS_SESSION_BUS_ADDRESS=f"unix:path={run}/bus",  # absent on purpose
            NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")

    def patch(self, name, old, new):
        path = self.shell / name
        code = path.read_text(encoding="utf-8")
        self.assertEqual(code.count(old), 1, f"{name}: patch target {old!r}")
        path.write_text(code.replace(old, new), encoding="utf-8")

    def start(self, path):
        return subprocess.Popen(["qs", "-n", "-p", str(path)], env=self.env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, encoding="utf-8", errors="replace")

    def qs(self, path, timeout=20):
        with self.start(path) as process:
            try:
                log, _ = process.communicate(timeout=timeout)
            except subprocess.TimeoutExpired:
                process.kill()
                self.fail("qs did not finish:\n" + process.communicate()[0])
            finally:
                stop(process)
        self.assertEqual(process.returncode, 0, log)
        return log

    def paths(self):
        return [p.partition("?")[0] for _, p in self.server.hits]

    def probe(self, seed, steps, **timing):
        """Run PROBE; seed is (city, coordinates, useIp) or None. Returns the log and [(ms, state)]."""
        for name, value in timing.items():
            self.patch("services/WeatherState.qml", f"property int {name}: {TIMING[name]}",
                       f"property int {name}: {value}")
        save = "ShellConfig.saveLocation(%s, %s, %s)" % tuple(map(json.dumps, seed)) if seed else '"none"'
        path = self.shell / "probe.qml"
        path.write_text(PROBE.replace("@SEED@", save).replace("@STEPS@", steps), encoding="utf-8")
        log = self.qs(path)
        self.assertIn("SEED true" if seed else "SEED none", log)
        snaps = [(int(t), json.loads(s)) for t, s in re.findall(r"SNAP (\d+) (\{.*\})", log)]
        self.assertTrue(snaps, log)
        return log, snaps

    def test_disambiguate_persist_and_clear(self):
        base, shell = self.base, self.shell
        self.patch("modules/settings/pages/WeatherPage.qml", "    id: root", "    id: root\n" + DRIVER)
        config = base / "config/shell-config.json"
        # A second instance represents the desktop shell. On a first
        # login it creates the file and must still observe later saves.
        observer = shell / "observe.qml"
        observer.write_text("""
import Quickshell
import QtQuick
import qs.services
ShellRoot {
    property string coordinates: ShellConfig.options.widgets.weatherLocation
    onCoordinatesChanged: {
        if (coordinates) {
            console.log("desktop observed", coordinates)
            Qt.quit()
        }
    }
}
""")
        with self.start(observer) as desktop:
            try:
                deadline = time.monotonic() + 5
                while not config.exists() and time.monotonic() < deadline:
                    time.sleep(0.05)
                self.assertTrue(config.exists())
                first = self.qs(shell / "settings.qml")
                try:
                    log, _ = desktop.communicate(timeout=5)
                except subprocess.TimeoutExpired:
                    desktop.kill()
                    self.fail("the desktop saw no save:\n" + desktop.communicate()[0] + first)
                self.assertIn("desktop observed 37.2,-93.3", log, first)
            finally:
                stop(desktop)
        self.assertIn("matches 2 true", first)
        self.assertIn("Enter latitude", first)
        self.assertIn("selected 37.2,-93.3 22", first)
        self.assertEqual(json.loads(config.read_text())["widgets"]["weatherLocation"], "37.2,-93.3", first)
        second = self.qs(shell / "settings.qml")
        self.assertIn("restored 37.2,-93.3", second)
        self.assertIn("offline true false", second)
        self.assertIn("cleared true", second)
        saved = json.loads(config.read_text())["widgets"]
        self.assertFalse(saved["weatherCity"] or saved["weatherLocation"] or saved["weatherIpLocation"], second)
        self.assertEqual(self.paths(), ["/v1/search", "/v1/forecast", "/v1/forecast", "/v1/forecast"],
                         first + second)

    def test_no_location_means_no_request(self):
        log, snaps = self.probe(None, "if (probe.held(500)) Qt.quit()",
                                refreshMs=40, retryMinMs=40, retryMaxMs=80, tickMs=40)
        self.assertEqual(self.server.hits, [], log)
        last = snaps[-1][1]
        self.assertTrue(last["ready"] and last["needs"], log)
        self.assertFalse(last["available"] or last["error"] or last["loc"] or last["city"], log)

    def test_backoff_then_recovery(self):
        self.server.route = routes(forecast=lambda n: n > 4)
        log, snaps = self.probe(("Springfield", "37.2,-93.3", False), "if (w.available && probe.held(400)) Qt.quit()",
                                retryMinMs=150, retryMaxMs=600, tickMs=40)
        # Four failures, one success, and nothing after it: no storm.
        self.assertEqual(self.paths(), ["/v1/forecast"] * 5, log)
        times = [t for t, _ in self.server.hits]
        for least, before, after in zip((150, 300, 600, 600), times, times[1:]):
            self.assertGreaterEqual((after - before) * 1000, 0.8 * least, log)
        # The delay doubles up to the cap and is forgotten on success.
        self.assertEqual([d for d, _ in itertools.groupby(s["delay"] for _, s in snaps)], [0, 150, 300, 600, 0], log)
        failing = [s for _, s in snaps if s["error"]]
        self.assertTrue(failing, log)
        for s in failing:
            self.assertEqual((s["kind"], s["available"], s["current"]), ("network", False, False), log)
        last = snaps[-1][1]
        self.assertEqual((last["available"], last["current"], last["error"], last["kind"]), (True, True, "", ""), log)
        self.assertEqual((last["loc"], last["city"], last["temp"]), ("37.2,-93.3", "Springfield", 22), log)

    def test_ambiguous_city_is_not_retried(self):
        log, snaps = self.probe(("Springfield", "", False), """
            if (probe.step === 1 && w.errorKind === "location" && probe.held(600)) {
                console.log("RETRY", Date.now())
                w.retry()
                probe.step = 2
            } else if (probe.step === 2 && !w.loading && w.errorKind === "location" && probe.held(600)) Qt.quit()
            """, refreshMs=40, retryMinMs=50, retryMaxMs=100, tickMs=40)
        hits = self.server.hits
        self.assertEqual(len(hits), 2, log)
        for _, path in hits:
            self.assertTrue(path.startswith("/v1/search?") and "name=Springfield" in path, log)
        # One request in 600 ms of short retry and refresh intervals; the other after retry().
        asked = int(re.search(r"RETRY (\d+)", log).group(1))
        self.assertEqual([t * 1000 < asked for t, _ in hits], [True, False], log)
        failed = [s for _, s in snaps if s["error"]]
        self.assertTrue(failed, log)
        for s in failed:
            self.assertEqual((s["kind"], s["error"]),
                             ("location", "Multiple cities match. Select the correct location."), log)
        for _, s in snaps:
            self.assertFalse(s["available"] or s["loc"] or s["city"] or s["delay"], log)
        self.assertEqual(snaps[-1][1]["kind"], "location", log)

    def test_old_data_expires(self):
        # A legacy city-only entry with one match; only the first forecast succeeds.
        self.server.route = routes(search=ONE, forecast=lambda n: n == 1)
        log, snaps = self.probe(("Springfield", "", False), """
            if (probe.step === 1 && w.available) probe.step = 2
            else if (probe.step === 2 && !w.available && probe.held(100)) Qt.quit()
            """, refreshMs=300, refreshMarginMs=100, staleMs=1500, retryMinMs=100, retryMaxMs=400, tickMs=40)
        first = next(i for i, (_, s) in enumerate(snaps) if s["available"])
        gone = next(i for i, (_, s) in enumerate(snaps) if i > first and not s["available"])
        for _, s in snaps[:first]:
            self.assertFalse(s["loc"] or s["city"], log)  # nothing is published before its forecast
        fresh = snaps[first][1]
        self.assertEqual((fresh["current"], fresh["error"], fresh["updated"]), (True, "", True), log)
        # The refresh fails: the data stays, but is no longer current.
        failing = [s for _, s in snaps[first:gone] if s["error"]]
        self.assertTrue(failing, log)
        for s in failing:
            self.assertEqual((s["kind"], s["current"]), ("network", False), log)
        for _, s in snaps[first:gone]:
            self.assertEqual((s["loc"], s["city"], s["temp"]), ("37.2,-93.3", "Springfield", 22), log)
        # After staleMs it is dropped, with the place that was looked up.
        self.assertGreaterEqual(snaps[gone][0] - snaps[first][0], 0.7 * 1500, log)
        for _, s in snaps[gone:]:
            self.assertEqual((s["available"], s["current"], s["updated"], s["temp"], s["loc"], s["city"], s["kind"]),
                             (False, False, False, 0, "", "", "network"), log)
        paths = self.paths()
        self.assertEqual(paths[:2], ["/v1/search", "/v1/forecast"], log)
        self.assertGreaterEqual(paths.count("/v1/forecast"), 2, log)
        self.assertLessEqual(len(paths), 12, log)

    def test_ip_location_is_published_with_its_forecast(self):
        self.server.route = routes(ip=WHERE, forecast=lambda n: n > 2)
        log, snaps = self.probe(("", "", True), "if (w.available && probe.held(400)) Qt.quit()",
                                retryMinMs=150, retryMaxMs=600, tickMs=40)
        # Each retry asks for the place again; nothing follows the success.
        self.assertEqual(self.paths(), ["/", "/v1/forecast"] * 3, log)
        self.assertTrue(any(s["kind"] == "network" for _, s in snaps), log)
        for _, s in snaps:
            if not s["available"]:
                self.assertFalse(s["loc"] or s["city"], log)
        last = snaps[-1][1]
        self.assertEqual((last["available"], last["error"], last["loc"], last["city"], last["temp"]),
                         (True, "", "37.2,-93.3", "Springfield", 22), log)

    def test_refused_ip_lookup_is_retried_without_a_forecast(self):
        # A refusal depends on the network (rate limit, VPN), so it backs off
        # like any transient failure and never leads to a forecast request.
        self.server.route = routes(ip={"success": False, "message": "Reserved range"})
        log, snaps = self.probe(("", "", True), 'if (w.errorKind === "network" && probe.held(700)) Qt.quit()',
                                retryMinMs=150, retryMaxMs=600, tickMs=40)
        paths = self.paths()
        self.assertEqual(set(paths), {"/"}, log)
        self.assertTrue(2 <= len(paths) <= 5, log)  # 0, 150, 450 ms, then the 600 ms cap
        for _, s in snaps:
            self.assertFalse(s["available"] or s["loc"] or s["city"], log)
            self.assertNotEqual(s["kind"], "location", log)
        self.assertEqual(snaps[-1][1]["error"], "Unable to locate this network. Try a city or coordinates.", log)


if __name__ == "__main__":
    unittest.main()
