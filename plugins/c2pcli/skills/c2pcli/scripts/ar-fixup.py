#!/usr/bin/env python3
"""Make c2pcli 2.0.0-rc.1 assessment results pass strict OSCAL validators.

c2pcli writes findings with empty "title" and "description" (OSCAL requires a non-empty single line),
and, when run from a component definition (-d/-n) rather than an assessment plan (-a), sets
import-ap.href to "REPLACE_ME". trestle and oscal-cli both reject that output.

Usage:
  ar-fixup.py IN.json [-o OUT.json] [--import-ap HREF]

  Without -o, prints a summary and writes nothing (dry run). With -o, writes the fixed file
  (OUT may equal IN). Fills each empty finding title/description from its target, e.g.
  "cm-8.3_smt: not-satisfied". --import-ap sets import-ap.href when it is REPLACE_ME or empty.
"""
# Standard library only, so it runs with any python3 without installing anything.
import argparse
import json
import sys


def main() -> int:
    # The first docstring line doubles as the --help description.
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("input")
    ap.add_argument("-o", "--output", help="write fixed JSON here (omit for a dry run)")
    ap.add_argument("--import-ap", help="href for import-ap when it is REPLACE_ME/empty")
    a = ap.parse_args()

    with open(a.input, encoding="utf-8") as f:
        doc = json.load(f)
    # OSCAL JSON wraps the model in a single top-level key named after the model type.
    ar = doc.get("assessment-results")
    if not isinstance(ar, dict):
        print("error: not an OSCAL assessment-results document", file=sys.stderr)
        return 2

    # 1. Findings: fill blank title/description with text built from the target,
    #    e.g. "cm-8.3_smt: not-satisfied", so each finding stays identifiable.
    #    Only empty or whitespace-only values are replaced; real text is kept.
    fixed_titles = fixed_desc = 0
    for result in ar.get("results", []):
        for finding in result.get("findings", []):
            target = finding.get("target", {})
            label = target.get("target-id", "finding")
            state = target.get("status", {}).get("state", "")
            text = f"{label}: {state}" if state else label
            if not str(finding.get("title", "")).strip():
                finding["title"] = text
                fixed_titles += 1
            if not str(finding.get("description", "")).strip():
                finding["description"] = f"Finding for {text}"
                fixed_desc += 1

    # 2. import-ap.href: c2pcli writes the placeholder "REPLACE_ME" when it has no
    #    assessment plan to point at. Only replace it if the caller supplied a
    #    real href; never invent one.
    href = ar.get("import-ap", {}).get("href", "")
    href_note = f"import-ap.href = {href!r}"
    if href in ("", "REPLACE_ME"):
        if a.import_ap:
            ar.setdefault("import-ap", {})["href"] = a.import_ap
            href_note += f" -> {a.import_ap!r}"
        else:
            href_note += " (still a placeholder; pass --import-ap, or generate with -a <assessment-plan>)"

    # Report what changed. Without -o nothing is written, so it is safe to run first.
    print(f"findings: filled {fixed_titles} empty titles, {fixed_desc} empty descriptions")
    print(href_note)
    if a.output:
        with open(a.output, "w", encoding="utf-8") as f:
            # Re-serialise the whole document; key order is preserved, formatting is normalised.
            json.dump(doc, f, indent=2)
            f.write("\n")
        print(f"wrote {a.output}")
    else:
        print("dry run: nothing written (use -o)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
