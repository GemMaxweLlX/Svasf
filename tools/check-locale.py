#!/usr/bin/env python3
"""Check the locale files of both mods against English.

For every language it reports:
  * keys that English does not have (left over after a rename, or a typo in the section or key),
  * keys defined twice in one section,
  * __1__-style parameters that differ from English,
  * rich-text icons ([item=...], [entity=...], ...) that differ from English: a translated or misspelt
    prototype name shows as a broken icon in the game,
  * unbalanced brackets and [color]/[font] tags.

Missing translations are only counted: the game falls back to English for them.

    python3 tools/check-locale.py            # exit code 1 if there is a problem
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODS = ["FreightForwarding", "IntermodalContainers-continued"]
ICON = re.compile(r"\[(?:img|item|entity|fluid|technology|virtual-signal|recipe|tile|planet|space-location|"
                  r"item-group|achievement|quality|special-item)=[^\]]*\]")
PARAM = re.compile(r"__\d+__")


def load(folder, problems, lang):
    keys = {}
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".cfg"):
            continue
        section = ""
        path = os.path.join(folder, name)
        with open(path, encoding="utf-8-sig") as f:
            for number, line in enumerate(f, 1):
                line = line.rstrip("\r\n")
                stripped = line.strip()
                if not stripped or stripped.startswith(("#", ";")):
                    continue
                match = re.match(r"^\[(.*)\]$", stripped)
                if match:
                    section = match.group(1)
                    continue
                if "=" not in line:
                    problems.append(f"{lang}/{name}:{number}: line is neither a section nor key=value")
                    continue
                key, value = line.split("=", 1)
                if value.startswith(key + "="):
                    problems.append(f"{lang}/{name}:{number}: {key}: the value repeats the key")
                full = section + "." + key
                if full in keys:
                    problems.append(f"{lang}/{name}:{number}: {full} is defined twice")
                keys[full] = (f"{lang}/{name}:{number}", value)
    return keys


def balanced(value):
    depth = 0
    for ch in value:
        depth += ch == "["
        depth -= ch == "]"
        if depth < 0 or depth > 1:
            return False
    if depth:
        return False
    for tag in ("color", "font"):
        if len(re.findall(r"\[" + tag + "=", value)) != len(re.findall(r"\[/" + tag + r"\]", value)):
            return False
    return True


def check_mod(mod):
    problems = []
    root = os.path.join(ROOT, mod, "locale")
    english = load(os.path.join(root, "en"), problems, "en")
    for key, (where, value) in english.items():
        if not balanced(value):
            problems.append(f"{where}: {key}: unbalanced brackets or tags")
    summary = []
    for lang in sorted(os.listdir(root)):
        if lang == "en" or not os.path.isdir(os.path.join(root, lang)):
            continue
        keys = load(os.path.join(root, lang), problems, lang)
        for key, (where, value) in keys.items():
            if key not in english:
                problems.append(f"{where}: {key} is not in English")
                continue
            source = english[key][1]
            if set(PARAM.findall(source)) != set(PARAM.findall(value)):
                problems.append(f"{where}: {key}: parameters {sorted(set(PARAM.findall(value)))}, "
                                f"English has {sorted(set(PARAM.findall(source)))}")
            if sorted(ICON.findall(source)) != sorted(ICON.findall(value)):
                problems.append(f"{where}: {key}: icons {sorted(ICON.findall(value))}, "
                                f"English has {sorted(ICON.findall(source))}")
            if not balanced(value):
                problems.append(f"{where}: {key}: unbalanced brackets or tags")
        done = sum(1 for key in english if key in keys)
        summary.append(f"{lang} {done * 100 // max(len(english), 1)}%")
    print(f"{mod}: {len(english)} English keys; translated: {', '.join(summary)}")
    return problems


def main():
    problems = []
    for mod in MODS:
        problems += check_mod(mod)
    for problem in problems:
        print("PROBLEM: " + problem)
    print(f"{len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
