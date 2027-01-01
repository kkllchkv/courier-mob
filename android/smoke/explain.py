"""Turns failed checks into GitHub annotations: those are public, logs need a sign-in."""
import glob
import re
import sys
import xml.etree.ElementTree as ET


def annotate(title, text):
    text = text.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
    print(f"::error title={title}::{text}")


for path in sys.argv[1:]:
    with open(path, encoding="utf-8", errors="replace") as log:
        lines = [line.rstrip() for line in log]
    problems = [line for line in lines if re.match(r"e: |.*(FAILED$|FAILED \[)|\* What went wrong|Caused by", line)]
    if problems:
        annotate(path, "\n".join(problems[:15]))

for path in glob.glob("android/*/build/**/TEST-*.xml", recursive=True):
    for case in ET.parse(path).iter("testcase"):
        for failure in case.findall("failure"):
            stack = (failure.text or "").splitlines()
            ours = [line for line in stack[1:] if "courier" in line]
            annotate(case.get("name"), "\n".join(stack[:1] + ours[:6]))

# What was on the screens, as Appium would see it. The moment of a failure also goes to the annotations.
for path in sorted(glob.glob("android/smoke/build/outputs/**/*.xml", recursive=True)):
    name = path.rsplit("/", 1)[-1]
    if name.startswith("TEST-"):
        continue
    seen = []
    for node in ET.parse(path).iter("node"):
        parts = [node.get("resource-id"), node.get("text"), node.get("content-desc")]
        if any(parts) and node.get("package") != "com.android.systemui":
            seen.append(" | ".join(part or "" for part in parts) + ("" if node.get("enabled") == "true" else " | off"))
    print(f"--- {name}", *seen, sep="\n")
    if name.startswith("failed-"):
        annotate("Screen of " + name, "\n".join(seen[:40]))
