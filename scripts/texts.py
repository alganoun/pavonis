#!/usr/bin/env python3
"""Checks that every text of the app is in French and in English, with the same values in both. scripts/lint.sh runs it.

usage: texts.py [UI/Spaces.swift ...]
  With files of Sources/Pavonis, it only prints their texts that have no translation yet.

A text is written `translated(french: "…", english: "…")`, in a file whose name ends with Texts.swift: see
Sources/Pavonis/Model/AppLanguage.swift. Any other string that reads as a text fails, unless scripts/untranslated.txt still counts it. That count must be exact, so each translation lowers it.
What the script cannot see: a word in lower case, without an accent, that is not given to a view at once. It looks like the
name of a symbol.
"""

import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "Sources/Pavonis"
LEFT = ROOT / "scripts/untranslated.txt"
# They print for developers, and show nothing to the user.
FOR_DEVELOPERS = {"Bench.swift", "PerformanceChecks.swift", "Signposts.swift", "WindowChecks.swift"}
# Written the same in every language.
NAMES = {
    "Claude", "Claude Code", "Codex", "Copilot", "Cursor", "Geist", "GitLab", "Herdr Core", "JetBrains Mono", "Latin-1", "Menlo", "OpenCode",
    "Pavonis", "San Francisco", "SF Mono"}
# Never shown: folders, fonts, what other programs say, and lines of the log.
NOT_SHOWN = {
    "Any-Latin; Latin-ASCII", "AppUsage", "Conversations", "Fonts", "Geist-Medium", "Geist-Regular", "Geist-SemiBold", "Guides",
    "JetBrainsMonoNL-Regular", "Logos", "Menlo-Regular", "Notes", "Pavonis: Metal unavailable:",
    "Pavonis: fonts could not be registered, using the system fonts", "Pavonis: fonts not found, using the system fonts",
    "Pavonis_Pavonis.bundle", "Reviews", "Updates cannot start: %@", "chatgpt authentication required",
    "old mode new mode"}

String = collections.namedtuple("String", "start end said values")
VIEW = re.compile(
    r"(\b(Text|Label|Button|TextField|SecureField|Toggle|Picker|Menu|Section|Link)"
    r"|\.(help|accessibilityLabel|accessibilityValue|accessibilityHint))\(\s*$")
TRANSLATED = re.compile(r"(?<!func )(?<![\w.])translated(Plural)?\(")
# What is left of a call without its strings and blanks. A long text can be cut with `+`, in as many parts in both languages.
SINGLE = re.compile(r"french:(\+*),english:\1,?\)")
PLURAL = re.compile(r"count:.+,french:\((singular:)?,(plural:)?\),english:\((singular:)?,(plural:)?\),?\)")


def end_of_group(code, start, found):
    """The place after the bracket that closes the one at `start`. The strings on the way go in `found`."""
    depth, place = 0, start
    while place < len(code):
        if code.startswith("//", place):
            place = code.find("\n", place) if "\n" in code[place:] else len(code)
        elif code.startswith("/*", place):
            place = code.index("*/", place) + 2
        elif opening := re.compile(r'(#*)("""|")').match(code, place):
            place = end_of_string(code, place, opening, found)
        else:
            depth += (code[place] in "([{") - (code[place] in ")]}")
            place += 1
            if depth == 0 and start < place and code[place - 1] in ")]}":
                return place
    return place


def end_of_string(code, start, opening, found):
    marks, quotes = opening.groups()
    said, values, place = "", [], opening.end()
    while not code.startswith(quotes + marks, place):
        if place >= len(code) or (quotes == '"' and code[place] == "\n"):
            sys.exit(f"texts: a string does not end: {code[start:start + 60]!r}")
        if code.startswith(f"\\{marks}(", place):
            begin = place + 1 + len(marks)
            place = end_of_group(code, begin, found)
            values.append(" ".join(code[begin + 1 : place - 1].split()))
        else:
            length = 2 + len(marks) if code.startswith("\\" + marks, place) else 1
            said += code[place : place + length] if length == 1 else " "
            place += length
    end = place + len(quotes + marks)
    found.append(String(start, end, said, values))
    return end


def reads_as_text(code, string):
    said = " ".join(string.said.split())
    if said in NAMES | NOT_SHOWN or said.startswith("Library/") or not re.search(r"[^\W\d_]", said):
        return False
    return bool(
        re.search(r"[À-ÿŒœ’«»…]|[^\W\d_][,.:;]? +[^\W\d_]|^[A-ZÀ-Þ][a-zà-ÿ]", said) or VIEW.search(code[max(0, string.start - 80) : string.start]))


def check(code):
    """The texts without a translation, and what is wrong in those that have one, each with its place."""
    strings = []
    place = 0
    while place < len(code):
        place = end_of_group(code, place, strings)
    problems, translated = [], []
    # The strings of a comment are not in `strings`, so a call without any is in one.
    for call in TRANSLATED.finditer(code):
        end = end_of_group(code, call.end() - 1, [])
        own = [string for string in strings if call.start() < string.start and string.end < end]
        outer = sorted(s for s in own if not any(o.start < s.start and s.end < o.end for o in own))
        if not outer:
            continue
        translated.append((call.start(), end))
        half = len(outer) // 2
        labels = re.sub(r"\s+", "", "".join(
            code[a:b] for a, b in zip([call.end(), *(s.end for s in outer)], [*(s.start for s in outer), end])))
        if not (PLURAL if call[1] else SINGLE).fullmatch(labels):
            problems.append((call.start(), "each language takes one string, or a singular and a plural after a count"))
        elif any(not re.search(r"\w", string.said) and not string.values for string in outer):
            problems.append((call.start(), "a language has no text"))
        elif any(sorted(a.values) != sorted(b.values) for a, b in zip(outer[:half], outer[half:])):
            problems.append((call.start(), "the languages do not have the same values"))
    left = [s for s in strings if reads_as_text(code, s) and not any(a < s.start < b for a, b in translated)]
    return sorted(left), problems


# What the check must say of a few lines, so that it cannot go blind without a word.
EXAMPLES = [
    ('Text(translated(french: "Créer", english: "Create"))', 0, 0),
    ('translated(french: "Lu à \\(at.time)", english: "Read at \\(at.time)")', 0, 0),
    ('translatedPlural(count: count, french: ("\\(count) lu", "\\(count) lus"), english: ("\\(count) read", "\\(count) read"))', 0, 0),
    ('translated(french: "Lu. " + "Fini.", english: "Read. " + "Done.")', 0, 0),
    ('Image(systemName: "clock") // Text("Créer")', 0, 0),
    ('Text("Créer")', 1, 0),
    ('Text("manuel")', 1, 0),
    ('let title = isNew ? "Nouveau" : "x.circle"', 1, 0),
    ('"\\(isNew ? "Créé" : "x")"', 1, 0),
    ('translated(french: "Lu à \\(at.time)", english: "Read")', 0, 1),
    ('translatedPlural(count: count, french: ("\\(count) lu", "\\(count) lus"), english: ("One read", "\\(count) read"))', 0, 1),
    ('translated(french: "Créer", english: "")', 0, 1),
    ('translated(french: title, english: "Create")', 0, 1),
]


def main(files):
    for code, left, problems in EXAMPLES:
        if tuple(map(len, check(code))) != (left, problems):
            sys.exit(f"texts: this check is broken, it is wrong about {code}")
    allowed = {} if files else {
        name: int(count) for count, name in (line.split() for line in LEFT.read_text().splitlines())}
    failed = False
    for path in [APP / file for file in files] or sorted(APP.rglob("*.swift")):
        name = path.relative_to(APP).as_posix()
        if name in FOR_DEVELOPERS:
            continue
        code = path.read_text()
        left, problems = check(code)
        if not name.endswith("Texts.swift"):
            problems += [(call.start(), "a translated text goes in a file of UI/Texts") for call in TRANSLATED.finditer(code)]
        line = lambda place: f"Sources/Pavonis/{name}:{code.count(chr(10), 0, place) + 1}"
        for place, problem in problems:
            failed = True
            print(f"{line(place)}: {problem}")
        count = allowed.pop(name, 0)
        if len(left) > count:
            failed = True
            for string in left:
                print(f"{line(string.start)}: no translation: {code[string.start:string.end]}")
        if len(left) != count and not files:
            failed = True
            print(f"{name}: {len(left)} texts without a translation, and {LEFT.name} says {count}")
    for name in allowed:
        failed = True
        print(f"{name}: {LEFT.name} has it, but there is no such file")
    return failed and not files


sys.exit(main(sys.argv[1:]))
