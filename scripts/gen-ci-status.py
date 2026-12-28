#!/usr/bin/env python3
"""gen-ci-status.py <status-dir> --workflows <dir> --outdir <dir>

Renders the CI status table from the per-job status TSVs emitted by
scripts/record-status.sh (one row per platform x allocator x test).

Outputs (deterministic for identical inputs):
  status.svg    - the table embedded in README.md (via raw ci-data URL)
  ci-status.md  - the full detail view (failures, conf results, suppressed)
  status.json   - the raw rows + computed cells (future consumers)
"""

import argparse
import html
import json
import os
import re
import sys
from datetime import datetime, timezone

GREEN, RED, AMBER, GRAY, TEXT, BAND = ("#1a7f37", "#cf222e", "#9a6700",
                                       "#57606a", "#24292f", "#f6f8fa")


def parse_matrix(workflows_dir):
    """(allocators, platforms) from our own static matrix lists."""
    with open(os.path.join(workflows_dir, "platform.yml")) as f:
        ptxt = f.read()
    with open(os.path.join(workflows_dir, "all.yml")) as f:
        atxt = f.read()
    allocs = re.search(r"allocator:\s*\[([^\]]*)\]", ptxt)
    plats = re.search(r"platform:\s*\[([^\]]*)\]", atxt)
    if not allocs or not plats:
        sys.exit("gen-ci-status: cannot find the matrix lists in the workflows")
    allocators = [a.strip() for a in allocs.group(1).split(",") if a.strip()]
    platforms = [x.strip() for x in plats.group(1).split(",") if x.strip()]
    return allocators, platforms


def read_rows(status_dir):
    rows = []
    for name in sorted(os.listdir(status_dir)):
        if not name.endswith(".tsv"):
            continue
        with open(os.path.join(status_dir, name)) as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) != 9:
                    sys.exit(f"gen-ci-status: bad row in {name}: {line!r}")
                rows.append(dict(zip(("platform", "allocator", "test",
                                      "outcome", "seconds", "reason",
                                      "exit", "head", "run"), parts)))
    return rows


def compute(allocators, platforms, rows, run_meta):
    # (platform, allocator) -> {"phase": ..., "tests": {test: outcome},
    #                           "seconds": {test: sec}, "reasons": {test: reason},
    #                           "exit": ...}
    cells = {}
    for r in rows:
        key = (r["platform"], r["allocator"])
        c = cells.setdefault(key, {"phase": None, "tests": {}, "seconds": {},
                                   "reasons": {}, "exit": "", "head": "", "run": ""})
        if r["test"] == "(job)":
            c["phase"] = r["outcome"]
            c["exit"] = r["exit"]
        else:
            c["tests"][r["test"]] = r["outcome"]
            if r["seconds"]:
                c["seconds"][r["test"]] = r["seconds"]
            if r["reason"]:
                c["reasons"][r["test"]] = r["reason"]
        c["head"], c["run"] = r["head"], r["run"]

    table = []
    for alloc in allocators:
        row = {"allocator": alloc, "platforms": {}}
        for plat in platforms:
            c = cells.get((plat, alloc))
            if c is None:
                row["platforms"][plat] = {"state": "infra"}
                continue
            if c["phase"] == "build":
                row["platforms"][plat] = {"state": "build"}
                continue
            bench = {t: o for t, o in c["tests"].items() if not t.startswith("conf:")}
            conf = {t: o for t, o in c["tests"].items() if t.startswith("conf:")}
            row["platforms"][plat] = {
                "state": "data",
                "bench_ok": sorted(t for t, o in bench.items() if o == "ok"),
                "bench_bad": sorted(t for t, o in bench.items() if o in ("fail", "timeout")),
                "suppressed": sorted(t for t, o in bench.items() if o == "skip"),
                "conf_ok": sorted(t for t, o in conf.items() if o == "ok"),
                "conf_bad": sorted(t for t, o in conf.items() if o in ("fail", "timeout")),
                "conf_skip": sorted(t for t, o in conf.items() if o == "skip"),
                "seconds": c["seconds"],
                "reasons": c["reasons"],
                "exit": c["exit"], "head": c["head"], "run": c["run"],
            }
        table.append(row)
    return table


def bench_summary(cell):
    n_ok, n_bad, n_sup = len(cell["bench_ok"]), len(cell["bench_bad"]), len(cell["suppressed"])
    if not (n_ok or n_bad or n_sup):
        if cell.get("exit", "0") not in ("", "0"):
            return [("bad", "run \u2717")]
        return []
    parts = []
    if n_bad:
        parts.append(("bad", f"\u2717 {n_bad}"))
    else:
        parts.append(("ok", f"\u2713 {n_ok}/{n_ok + n_bad + n_sup}"))
    if n_sup:
        parts.append(("gray", f"-{n_sup}"))
    return parts


def conf_summary(cell):
    n_ok, n_bad, n_skip = len(cell["conf_ok"]), len(cell["conf_bad"]), len(cell["conf_skip"])
    if not (n_ok or n_bad or n_skip):
        return []
    parts = [("gray", "conf")]
    if n_bad:
        parts.append(("bad", f"\u2717 {n_bad}"))
    else:
        parts.append(("ok", f"\u2713 {n_ok}" + (f"/{n_ok + n_skip}" if n_skip else "")))
    if n_skip:
        parts.append(("gray", f"-{n_skip}"))
    return parts


def render_svg(table, platforms, run_meta):
    col_alloc, col_plat, row_h, top = 120, 190, 34, 56
    width = col_alloc + col_plat * len(platforms) + 24
    height = top + row_h * len(table) + 30
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" '
           f'height="{height}" viewBox="0 0 {width} {height}" '
           f'font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,monospace">',
           f'<rect width="{width}" height="{height}" fill="#ffffff"/>']
    head = f"CI status \u2014 run {run_meta['id']} \u00b7 {run_meta['event']} \u00b7 {run_meta['date']}"
    out.append(f'<text x="16" y="24" font-size="13" fill="{TEXT}">{html.escape(head)}</text>')
    out.append(f'<text x="16" y="42" font-size="11" fill="{GRAY}">'
               f'sys = plumbing baseline (red run = environment broken, not an allocator)'
               f'</text>')
    x = 16
    out.append(f'<text x="{x}" y="{top - 6}" font-size="12" fill="{GRAY}">allocator</text>')
    for i, plat in enumerate(platforms):
        out.append(f'<text x="{col_alloc + 16 + i * col_plat}" y="{top - 6}" '
                   f'font-size="12" fill="{GRAY}">{plat}</text>')
    for r, row in enumerate(table):
        y = top + r * row_h
        baseline = row["allocator"] == "sys"
        if baseline:
            out.append(f'<rect x="8" y="{y - 14}" width="{width - 16}" height="{row_h}" fill="{BAND}"/>')
        out.append(f'<text x="{x}" y="{y + 6}" font-size="12" '
                   f'fill="{TEXT if baseline else GRAY}">{html.escape(row["allocator"])}</text>')
        for i, plat in enumerate(platforms):
            cell = row["platforms"][plat]
            cx = col_alloc + 16 + i * col_plat
            if cell["state"] == "build":
                out.append(f'<text x="{cx}" y="{y + 6}" font-size="12" fill="{RED}">build \u2717</text>')
                continue
            if cell["state"] == "infra":
                out.append(f'<text x="{cx}" y="{y + 6}" font-size="12" fill="{AMBER}">infra \u2717</text>')
                continue
            parts = bench_summary(cell) + conf_summary(cell)
            if not parts:
                out.append(f'<text x="{cx}" y="{y + 6}" font-size="12" fill="{GRAY}">no data</text>')
                continue
            lx = cx
            for j, (kind, txt) in enumerate(parts):
                color = {"ok": GREEN, "bad": RED, "gray": GRAY}[kind]
                out.append(f'<text x="{lx}" y="{y + (6 if j < 2 else 22)}" font-size="12" '
                           f'fill="{color}">{html.escape(txt)}</text>')
                lx += (len(txt) + 2) * 7.2
    out.append(f'<text x="16" y="{height - 10}" font-size="10" fill="{GRAY}">'
               f'{html.escape(run_meta["url"])} \u00b7 \u2717 = failed \u00b7 -n = suppressed for this allocator</text>')
    out.append("</svg>")
    return "\n".join(out) + "\n"


def render_md(table, platforms, run_meta):
    out = [f"# CI status \u2014 run {run_meta['id']}",
           "",
           f"{run_meta['event']} \u00b7 {run_meta['date']} \u00b7 [run {run_meta['id']}]({run_meta['url']})",
           "",
           "`sys` is the plumbing baseline: its failure (and only its failure) "
           "turns a CI run red. Every other allocator is data, not gating.",
           ""]
    for plat in platforms:
        out += [f"## {plat}", "", "| allocator | bench | conformance | failures | suppressed |",
                "|---|---|---|---|---|"]
        for row in table:
            cell = row["platforms"][plat]
            alloc = row["allocator"]
            if cell["state"] == "build":
                out.append(f"| {alloc} | build \u2717 | | | |")
                continue
            if cell["state"] == "infra":
                out.append(f"| {alloc} | infra \u2717 | | | |")
                continue
            n_ok, n_bad, n_sup = (len(cell["bench_ok"]), len(cell["bench_bad"]),
                                  len(cell["suppressed"]))
            if n_ok or n_bad or n_sup:
                bench = f"\u2717 {n_bad}" if n_bad else f"\u2713 {n_ok}/{n_ok + n_bad + n_sup}"
            else:
                bench = "run \u2717" if cell.get("exit", "0") not in ("", "0") else ""
            conf_all = len(cell["conf_ok"]) + len(cell["conf_bad"]) + len(cell["conf_skip"])
            conf = f"\u2713 {len(cell['conf_ok'])}/{conf_all}" if conf_all else ""
            fails = []
            for t in cell["bench_bad"] + cell["conf_bad"]:
                name = t.split(":", 1)[1] if t.startswith("conf:") else t
                reason = cell["reasons"].get(t, "")
                fails.append(f"{name}: {reason}" if reason else name)
            sup = cell["suppressed"] + [t.split(":", 1)[1] for t in cell["conf_skip"]]
            out.append(f"| {alloc} | {bench} | {conf} | {', '.join(fails) or ''} | "
                       f"{', '.join(sup) or ''} |")
        out.append("")
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("status_dir")
    ap.add_argument("--workflows", default=".github/workflows")
    ap.add_argument("--outdir", required=True)
    args = ap.parse_args()

    allocators, platforms = parse_matrix(args.workflows)
    rows = read_rows(args.status_dir)
    run_meta = {
        "id": os.environ.get("RUN_ID", "local"),
        "url": os.environ.get("RUN_URL", ""),
        "event": os.environ.get("RUN_EVENT", "local"),
        "date": os.environ.get("RUN_DATE", ""),
    }

    table = compute(allocators, platforms, rows, run_meta)
    os.makedirs(args.outdir, exist_ok=True)
    with open(os.path.join(args.outdir, "status.svg"), "w") as f:
        f.write(render_svg(table, platforms, run_meta))
    with open(os.path.join(args.outdir, "ci-status.md"), "w") as f:
        f.write(render_md(table, platforms, run_meta))
    with open(os.path.join(args.outdir, "status.json"), "w") as f:
        json.dump({"run": run_meta, "allocators": allocators, "platforms": platforms,
                   "table": table}, f, indent=1, sort_keys=True)
    print(f"gen-ci-status: {len(allocators)} allocators x {len(platforms)} platforms, "
          f"{len(rows)} rows -> {args.outdir}")


if __name__ == "__main__":
    main()
