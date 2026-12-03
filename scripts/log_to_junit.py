import re
import sys
import xml.etree.ElementTree as ET

from pathlib import Path
from collections import Counter

source = Path(sys.argv[1])
output = Path(sys.argv[2])

root = ET.Element("testsuites", name="GNUstep libs-base")

suites = {}
counts = Counter()

current_file = "Unknown"
current_sets = []
diagnostics = []

run_pattern = re.compile(
    r"^Running (.+?)\.\.\.$"
)

result_pattern = re.compile(
    r"^(Passed test|Failed test|Dashed hope|"
    r"Skipped set|Failed set|Failed file):\s*(.*)$"
)

location_pattern = re.compile(
    r"^(.+?)[ :](\d+)\s+\.\.\.\s+(.*)$"
)

timestamp_pattern = re.compile(
    r"^\(([^)]+)\)\s*"
)

for line in source.read_text(
    errors="replace"
).splitlines():

    line = line.strip()

    running = run_pattern.match(line)

    if running:
        current_file = running.group(1)
        current_sets = []
        diagnostics = []
        continue

    if line.startswith("Start set:"):
        current_sets.append(
            line.split("...", 1)[-1].strip()
        )
        continue

    if line.startswith("End set:"):
        if current_sets:
            current_sets.pop()
        continue

    if any(word in line for word in (
        "Segmentation fault",
        "Aborted",
        "uncaught exception"
    )):
        diagnostics.append(line)

    match = result_pattern.match(line)

    if not match:
        continue

    status, detail = match.groups()

    counts[status] += 1

    timestamp = timestamp_pattern.match(detail)

    if timestamp:
        detail = detail[timestamp.end():]

    location = location_pattern.match(detail)

    filename = current_file
    line_number = ""
    description = detail

    if location:
        filename, line_number, description = (
            location.groups()
        )

    suite_name = str(Path(current_file).parent)

    if suite_name not in suites:
        suites[suite_name] = ET.SubElement(
            root,
            "testsuite",
            name=suite_name
        )

    suite = suites[suite_name]

    class_name = current_file.replace("/", ".")

    if current_sets:
        class_name += "." + ".".join(current_sets)

    test = ET.SubElement(
        suite,
        "testcase",
        name=description,
        classname=class_name,
        file=current_file
    )

    if line_number:
        test.set("line", line_number)

    if status == "Failed test":
        ET.SubElement(
            test, "failure", message=description
        ).text = line

    elif status in ("Failed file", "Failed set"):
        ET.SubElement(
            test, "error", message=description
        ).text = "\n".join(diagnostics + [line])

    elif status in ("Skipped set", "Dashed hope"):
        ET.SubElement(
            test, "skipped", message=status
        ).text = line

    ET.SubElement(test, "system-out").text = line

    if status == "Failed file":
        current_sets = []

if not counts:
    sys.exit("No test results found.")

def summarize(element):
    tests = list(element.iter("testcase"))

    element.set("tests", str(len(tests)))

    for attribute, tag in (
        ("failures", "failure"),
        ("errors", "error"),
        ("skipped", "skipped")
    ):
        total = sum(
            test.find(tag) is not None
            for test in tests
        )
        element.set(attribute, str(total))

for suite in suites.values():
    summarize(suite)

summarize(root)

output.parent.mkdir(parents=True, exist_ok=True)

ET.indent(root, space="  ")

ET.ElementTree(root).write(
    output,
    encoding="utf-8",
    xml_declaration=True
)

print("GNUstep results:")

for status, count in counts.items():
    print(f"  {status}: {count}")

print(f"\nJUnit report: {output}")
