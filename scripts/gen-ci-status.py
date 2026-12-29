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
RED_BG, AMBER_BG, ZEBRA, SEP = "#ffebe9", "#fff8c5", "#f7f9fb", "#e1e6eb"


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


def is_patched(alloc):
    """true if the alloc carries one of our patches (patches/<name>.patch);
    nomesh is mesh's unmeshed build and hml is hm's light one, so each is
    patched whenever its base is"""
    pdir = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        os.pardir, "patches")
    alloc = {"nomesh": "mesh", "hml": "hm"}.get(alloc, alloc)
    return os.path.exists(os.path.join(pdir, alloc + ".patch"))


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
                                   "reasons": {}, "exit": "", "head": "", "run": "",
                                   "job_reason": ""})
        if r["test"] == "(job)":
            c["phase"] = r["outcome"]
            c["exit"] = r["exit"]
            c["job_reason"] = r["reason"]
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
            if c["phase"] == "lib":
                row["platforms"][plat] = {"state": "lib", "job_reason": c["job_reason"]}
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


def render_svg(table, platforms, run_meta):
    # rects/lines first, then text: no background may paint over a label
    col_alloc, w_conf, w_bench, gap = 96, 56, 56, 10
    group = w_conf + gap + w_bench
    plat_gap, row_h, top, left = 20, 26, 84, 14

    def gx(i):
        return left + col_alloc + i * (group + plat_gap)

    width = gx(len(platforms) - 1) + group + 24
    bottom = top + row_h * len(table)
    height = bottom + 42
    rects = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" '
             f'height="{height}" viewBox="0 0 {width} {height}" '
             f'font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,monospace">',
             f'<rect width="{width}" height="{height}" fill="#ffffff"/>']
    texts = []

    def psv(p, s, f):
        return f"{p}/{s}/{f}"

    def parts(cell):
        dash = ("\u2014", GRAY)
        if cell["state"] == "build":
            return None, RED_BG, dash, ("build \u2717", RED)
        if cell["state"] == "lib":
            return None, RED_BG, dash, ("lib \u2717", RED)
        if cell["state"] == "infra":
            return None, AMBER_BG, dash, ("infra \u2717", AMBER)
        n_ok, n_bad, n_sup = (len(cell["bench_ok"]), len(cell["bench_bad"]),
                              len(cell["suppressed"]))
        n_cok, n_cbad, n_cskip = (len(cell["conf_ok"]), len(cell["conf_bad"]),
                                  len(cell["conf_skip"]))
        bench_red = False
        total = n_ok + n_bad + n_sup
        if total:
            bench = (psv(n_ok, n_sup, n_bad), RED if n_bad else GREEN)
            bench_red = n_bad > 0
        elif cell.get("exit", "0") not in ("", "0"):
            bench = ("run \u2717", RED)
            bench_red = True
        else:
            bench = dash
        ctotal = n_cok + n_cbad + n_cskip
        if ctotal:
            conf = (psv(n_cok, n_cskip, n_cbad), RED if n_cbad else GREEN)
        else:
            conf = dash
        return (RED_BG if n_cbad else None), (RED_BG if bench_red else None), conf, bench

    head = f"CI status \u2014 run {run_meta['id']} \u00b7 {run_meta['event']} \u00b7 {run_meta['date']}"
    texts.append(f'<text x="{left}" y="24" font-size="13" fill="{TEXT}">{html.escape(head)}</text>')
    texts.append(f'<text x="{left}" y="56" font-size="12" font-weight="bold" '
                 f'fill="{TEXT}">allocator</text>')
    for i, plat in enumerate(platforms):
        cx = gx(i)
        texts.append(f'<text x="{cx + group / 2}" y="56" font-size="12" font-weight="bold" '
                     f'fill="{TEXT}" text-anchor="middle">{html.escape(plat)}</text>')
        texts.append(f'<text x="{cx + w_conf / 2}" y="70" font-size="10" fill="{GRAY}" '
                     f'text-anchor="middle">conf</text>')
        texts.append(f'<text x="{cx + w_conf + gap + w_bench / 2}" y="70" font-size="10" '
                     f'fill="{GRAY}" text-anchor="middle">bench</text>')

    for r, row in enumerate(table):
        y = top + r * row_h
        baseline = row["allocator"] == "sys"
        if baseline or r % 2 == 1:
            rects.append(f'<rect x="{left - 6}" y="{y - 17}" width="{width - 2 * left + 12}" '
                         f'height="{row_h}" fill="{BAND if baseline else ZEBRA}"/>')
        weight = ' font-weight="bold"' if baseline else ""
        label = row["allocator"] + ("*" if is_patched(row["allocator"]) else "")
        texts.append(f'<text x="{left}" y="{y + 5}" font-size="12"{weight} '
                     f'fill="{TEXT if baseline else GRAY}">{html.escape(label)}</text>')
        for i, plat in enumerate(platforms):
            conf_bg, bench_bg, conf, bench = parts(row["platforms"][plat])
            cx = gx(i)
            for bg, bx0, bw in ((conf_bg, cx, w_conf),
                                (bench_bg, cx + w_conf + gap, w_bench)):
                if bg:
                    rects.append(f'<rect x="{bx0}" y="{y - 9}" width="{bw}" '
                                 f'height="{row_h - 4}" rx="3" fill="{bg}"/>')
            for anchor, (txt, color) in ((cx + w_conf / 2, conf),
                                         (cx + w_conf + gap + w_bench / 2, bench)):
                texts.append(f'<text x="{anchor}" y="{y + 5}" font-size="12" fill="{color}" '
                             f'text-anchor="middle">{html.escape(txt)}</text>')

    for i in range(1, len(platforms)):
        sx = gx(i) - 10
        rects.append(f'<line x1="{sx}" y1="{top - 34}" x2="{sx}" y2="{bottom}" '
                     f'stroke="{SEP}" stroke-width="1"/>')

    any_patched = any(is_patched(row["allocator"]) for row in table)
    legend = "cells: passed/skipped/failed \u00b7 red = failures \u00b7 details: ci-status.md"
    if any_patched:
        legend += " \u00b7 * = our patch"
    if len(legend) * 6.0 > width - 28:
        legend = "cells: passed/skipped/failed \u00b7 red = failures"
        if any_patched:
            legend += " \u00b7 * = our patch"
    texts.append(f'<text x="{left}" y="{height - 16}" font-size="10" fill="{GRAY}">{legend}</text>')
    return "\n".join(rects + texts) + "\n</svg>\n"


def render_md(table, platforms, run_meta):
    out = [f"# CI status \u2014 run {run_meta['id']}",
           "",
           f"{run_meta['event']} \u00b7 {run_meta['date']} \u00b7 [run {run_meta['id']}]({run_meta['url']})",
           "",
           "`sys` is the plumbing baseline: its failure (and only its failure) "
           "turns a CI run red. Every other allocator is data, not gating.",
           "",
           "`alloc*` carries one of our patches on the pinned upstream version "
           "(see `patches/`).",
           ""]
    for plat in platforms:
        out += [f"## {plat}", "", "| allocator | bench | conformance | failures | suppressed |",
                "|---|---|---|---|---|"]
        for row in table:
            cell = row["platforms"][plat]
            alloc = row["allocator"] + ("*" if is_patched(row["allocator"]) else "")
            if cell["state"] == "build":
                out.append(f"| {alloc} | build \u2717 | | | |")
                continue
            if cell["state"] == "lib":
                out.append(f"| {alloc} | lib \u2717 | | {cell.get('job_reason', '')} | |")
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
