#!/usr/bin/env python3
"""Medicine and water alerts with Ascent closed, on an emulator only.

Checks that alerts fire with the app closed and the phone locked, that
"+250 ml" and "All taken" are saved and shown without opening Ascent first,
and that alerts survive a restart and an app update.

  ORG_GRADLE_PROJECT_ascentDeviceQa=true flutter build apk --profile \\
      -t integration_test/closed_app_fixture.dart
  scripts/test_closed_app_alerts.py build/app/outputs/flutter-apk/app-profile.apk [emulator-5554]

Uses the QA package (com.arun.ascent.qa) and refuses a real phone.
"""
import io
import os
import re
import sqlite3
import subprocess
import sys
import tarfile
import tempfile
import time

APK = sys.argv[1]
SERIAL = sys.argv[2] if len(sys.argv) > 2 else "emulator-5554"
PKG = "com.arun.ascent.qa"
ADB = os.environ.get("ADB", os.path.expanduser("~/Android/Sdk/platform-tools/adb"))
if not SERIAL.startswith("emulator-"):
    sys.exit("Emulator only: this test never runs on a real phone.")


def adb(*args, binary=False, check=True):
    r = subprocess.run([ADB, "-s", SERIAL, *args], capture_output=True, timeout=240)
    if check and r.returncode:
        raise RuntimeError(f"adb {args}: {r.stderr.decode()}{r.stdout.decode()[-400:]}")
    return r.stdout if binary else r.stdout.decode(errors="replace")


def sh(cmd, check=False):
    return adb("shell", cmd, check=check)


def until(what, test, seconds, every=2):
    end = time.time() + seconds
    while time.time() < end:
        got = test()
        if got:
            return got
        time.sleep(every)
    raise AssertionError(f"Timed out after {seconds}s: {what}")


def say(text):
    print(f"[{time.strftime('%H:%M:%S')}] {text}", flush=True)


def running():
    return sh(f"pidof {PKG}").strip()


def alarms():
    """How many of the plugin's alerts Android is holding for Ascent."""
    text = sh("dumpsys alarm")
    text = text.split("Past-due non-wakeup alarms")[0]
    return len(
        re.findall(
            rf"tag=\*walarm\*:{re.escape(PKG)}/com\.dexterous\.\S*ScheduledNotificationReceiver",
            text,
        )
    )


def shown():
    """The channel ids of Ascent's notifications on screen now."""
    text = sh("dumpsys notification --noredact")
    live = text.split("Notification List:")[-1].split("\n  \n")[0]
    return [
        r
        for r in re.split(r"(?=NotificationRecord\()", live)
        if r.startswith("NotificationRecord(") and f"pkg={PKG}" in r
    ]


def notice(word):
    return [r for r in shown() if word in r]


def query(sql):
    with tempfile.TemporaryDirectory() as d:
        raw = adb("exec-out", f"run-as {PKG} tar cf - app_flutter", binary=True)
        with tarfile.open(fileobj=io.BytesIO(raw)) as t:
            for m in t.getmembers():
                name = os.path.basename(m.name)
                if name.startswith("ascent_db.sqlite"):
                    with open(os.path.join(d, name), "wb") as f:
                        f.write(t.extractfile(m).read())
        with sqlite3.connect(os.path.join(d, "ascent_db.sqlite")) as db:
            return db.execute(sql).fetchall()


def screen():
    sh("uiautomator dump /sdcard/ui.xml")
    return sh("cat /sdcard/ui.xml")


def tap(label):
    """Taps [label] in the shade, opening the alert first when it is small."""

    def find():
        m = re.search(
            rf'(?:text|content-desc)="{re.escape(label)}"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',
            screen(),
            re.I,
        )
        if m:
            return [int(x) for x in m.groups()]
        # Expand whatever is folded, top first.
        e = re.search(
            r'content-desc="Expand[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',
            screen(),
        )
        if e:
            x1, y1, x2, y2 = map(int, e.groups())
            sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")
        return None

    x1, y1, x2, y2 = until(f'"{label}" in the shade', find, 40)
    sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")


def seed(what):
    """Sets an alert up, then closes Ascent the way Android does, and locks."""
    sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
    sh(f"am force-stop {PKG}")
    sh("logcat -c")
    sh(f"run-as {PKG} sh -c 'mkdir -p files; echo {what} > files/qa_setup'", check=True)
    sh(f"am start -n {PKG}/com.arun.ascent.MainActivity")
    until("seeding", lambda: f"QA-SEEDED {what}" in sh("logcat -d -s flutter"), 90)
    assert alarms() > 0, "Nothing was scheduled"
    sh("input keyevent KEYCODE_HOME")
    time.sleep(3)

    def close():
        sh(f"am kill {PKG}")
        return not running()

    until("Ascent to close", close, 60)
    sh("input keyevent KEYCODE_SLEEP")
    assert alarms() > 0, "Closing the app lost the alerts"


def shade():
    sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
    time.sleep(1)
    sh("cmd statusbar expand-notifications")
    time.sleep(2)


def water():
    seed("water")
    until("the water alert", lambda: notice("ascent_water"), 180)
    say("water alert came with Ascent closed and the phone locked")
    shade()
    tap("+250 ml")
    until("the drink", lambda: query("select sum(amount_ml) from water_logs") == [(250,)], 30)
    sh("cmd statusbar collapse")
    until("the next water alert", lambda: alarms() > 0, 20)
    say("+250 ml was saved without opening Ascent")


def doses():
    seed("doses/3")
    until("the dose alert", lambda: notice("QA One"), 300)
    say("dose alert came with Ascent closed and the phone locked")
    shade()
    tap("All taken")
    until(
        "both doses",
        lambda: query(
            "select count(*) from medicine_logs where is_taken = 1"
        ) == [(2,)],
        30,
    )
    until("the answered alert to go", lambda: not notice("QA One"), 20)
    sh("cmd statusbar collapse")
    say("All taken marked both doses without opening Ascent")


def waters():
    return [r for r in notice("ascent_water") if "GROUP_SUMMARY" not in r]


def drank():
    return query("select coalesce(sum(amount_ml), 0) from water_logs")[0][0]


def again():
    """Two buttons in a row while Ascent's background helper is still alive."""
    seed("pair")
    until("two water alerts", lambda: len(waters()) >= 2, 180)
    for total in (250, 500):
        shade()
        tap("+250 ml")
        until(f"{total} ml", lambda: drank() == total, 30)
        sh("cmd statusbar collapse")
        assert running(), "The helper is gone, so this proves nothing"
    say("two buttons in a row were both saved")


def swiped():
    """A button tapped after Ascent is swiped from recents."""
    seed("water")
    sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
    sh(f"am start -n {PKG}/com.arun.ascent.MainActivity")  # the real app now
    time.sleep(15)
    sh("input keyevent KEYCODE_HOME")
    time.sleep(2)
    task = re.search(rf"taskId=(\d+): {re.escape(PKG)}/", sh("am stack list"))
    assert task, "No Ascent task to swipe away"
    sh(f"am stack remove {task[1]}")
    time.sleep(3)
    say("swiped away; process " + ("still alive" if running() else "gone"))
    until("the water alert", lambda: notice("ascent_water"), 180)
    shade()
    tap("+250 ml")
    until("the drink", lambda: drank() == 250, 30)
    sh("cmd statusbar collapse")
    say("a button tapped after a swipe-away was saved")


def restart():
    seed("doses/6")
    before = alarms()
    adb("reboot")
    time.sleep(8)
    adb("wait-for-device")
    until("the phone to start", lambda: sh("getprop sys.boot_completed").strip() == "1", 240)
    until("alerts after a restart", lambda: alarms() >= before, 120)
    say(f"{before} alerts are set again after a restart, Ascent never opened")
    until("the dose alert after a restart", lambda: notice("QA One"), 480)
    say("dose alert came after a restart")


def update():
    seed("doses/5")
    before = alarms()
    adb("install", "-r", APK)
    until("alerts after an update", lambda: alarms() >= before, 60)
    say(f"{before} alerts are set after an app update, Ascent never opened")
    until("the dose alert after an update", lambda: notice("QA One"), 420)
    say("dose alert came after an update")


adb("install", "-r", "-g", APK)
sh(f"cmd appops set {PKG} SCHEDULE_EXACT_ALARM allow")
wanted = os.environ.get("ONLY", "water,doses,again,swiped,restart,update").split(",")
failed = []
for test in (water, doses, again, swiped, restart, update):
    if test.__name__ not in wanted:
        continue
    say(f"— {test.__name__}")
    try:
        test()
    except Exception as e:  # noqa: BLE001 - report every check, then fail
        failed.append(test.__name__)
        say(f"FAILED {test.__name__}: {e}")
say("FAILED: " + ", ".join(failed) if failed else "All passed")
sys.exit(bool(failed))
