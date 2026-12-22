#!/usr/bin/env python3
"""Print what is on an Android screen from a uiautomator dump read on stdin.

    adb -s SERIAL shell uiautomator dump /sdcard/window_dump.xml
    adb -s SERIAL exec-out cat /sdcard/window_dump.xml | python3 screen.py
"""
import re
import sys

xml = sys.stdin.read()
packages = sorted(set(re.findall(r'package="([^"]+)"', xml)))
print("packages:", ", ".join(packages) or "(none: no window could be dumped)")
pattern = re.compile(
    r'<node [^>]*?text="([^"]*)"[^>]*?resource-id="([^"]*)"[^>]*?class="([^"]*)"[^>]*?'
    r'clickable="(true|false)"[^>]*?bounds="(\[[^]]*\]\[[^]]*\])"'
)
shown = 0
for text, rid, cls, clickable, bounds in pattern.findall(xml):
    if not text.strip():
        continue
    shown += 1
    if shown > 40:
        break
    print("  %s | %s | %s%s %s" % (text, rid.split("/")[-1], cls.split(".")[-1], " [tappable]" if clickable == "true" else "", bounds))
