#!/usr/bin/env python3
"""Writes Config/translations.py into the app and widget String Catalogs.

Checks that every translation uses the same placeholders as the English key
(%lld = number, %@ = text; numbered %1$lld forms allowed when the order changes).
Run from the repository root:  python3 Config/apply_translations.py
"""
import json
import re
import sys

sys.path.insert(0, "Config")
from translations import APP, DO_NOT_TRANSLATE, LANGS, WIDGET, WIDGET_DO_NOT_TRANSLATE  # noqa: E402

SPEC = re.compile(r"%(?:(\d+)\$)?(lld|@)")


def specifiers(s):
    """Placeholder types in argument order, honoring %n$ positions. '%%' is not a placeholder."""
    s = s.replace("%%", "")
    found = SPEC.findall(s)
    if any(pos for pos, _ in found):
        if not all(pos for pos, _ in found):
            raise ValueError("mixes numbered and plain placeholders")
        by_pos = {int(pos): kind for pos, kind in found}
        return [by_pos[i] for i in sorted(by_pos)]
    return [kind for _, kind in found]


def apply(path, table, skip):
    catalog = json.load(open(path))
    strings = catalog["strings"]
    problems = []
    for key, values in table.items():
        if key not in strings:
            # Keys the compiler can't see (level tips from data): add them by hand.
            strings[key] = {"extractionState": "manual"}
        assert len(values) == len(LANGS), key
        want = specifiers(key)
        locs = {}
        for lang, value in zip(LANGS, values):
            try:
                got = specifiers(value)
            except ValueError as e:
                problems.append(f"{lang}: {key!r}: {e}")
                continue
            if sorted(got) != sorted(want) or (got != want and "$" not in value):
                problems.append(f"{lang}: {key!r} placeholders {got} != {want}")
            locs[lang] = {"stringUnit": {"state": "translated", "value": value}}
        strings[key]["localizations"] = locs
    for key in skip:
        if key in strings:
            strings[key]["shouldTranslate"] = False
    missing = [k for k in strings if k not in table and k not in skip]
    json.dump(catalog, open(path, "w"), ensure_ascii=False, indent=2, sort_keys=True)
    return problems, missing


ok = True
for path, table, skip in [("ShadowArchitect/Localizable.xcstrings", APP, DO_NOT_TRANSLATE),
                          ("ShadowWidget/Localizable.xcstrings", WIDGET, WIDGET_DO_NOT_TRANSLATE)]:
    problems, missing = apply(path, table, skip)
    print(f"{path}: {len(table)} translated, {len(problems)} problems, {len(missing)} untranslated")
    for p in problems:
        print("  PROBLEM", p)
    for m in missing:
        print("  MISSING", repr(m))
    ok = ok and not problems and not missing
sys.exit(0 if ok else 1)
