#!/usr/bin/env python3
"""Audit the published 40-design table using Python's standard library, without Vivado.

Run with no arguments from any working directory. This checks saved evidence and
arithmetic. It does not repeat synthesis, simulation or the search for best runs.
"""
import argparse
import csv
import hashlib
import json
import re
import sys
from collections import Counter
from decimal import Decimal, InvalidOperation
from pathlib import Path

RECOVERIES = {"b0002-10-hybrid", "c03-upfront-lookup"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"), parse_float=Decimal)


def match(pattern, text):
    found = re.search(pattern, text, re.MULTILINE)
    require(found, f"report lacks {pattern!r}")
    return found[1]


def summary(path):
    text = path.read_text(encoding="utf-8")
    require(re.search(r"Design State\s*:\s*Routed", text), "not a routed summary")
    # The first WNS table is the full design. The later ones are per clock.
    fields = match(r"^\s*WNS\(ns\).*WHS\(ns\).*\n.*\n(.+)", text).split()
    period = match(r"^primary\s+\{[^}]+\}\s+(\S+)", text)
    return Decimal(fields[0]), Decimal(fields[4]), Decimal(period)


def check_route(directory, wns, whs, seen):
    status = directory / "route_status.rpt"
    if status.exists():
        text = status.read_text(encoding="utf-8")
        total, routed, errors = (int(match(label + r"\.+\s*:\s*(\d+)", text))
                                 for label in ("routable nets", "fully routed nets",
                                               "nets with routing errors"))
        require(total == routed > 0 and errors == 0, "incomplete or illegal routing")
        seen["route reports"] += 1
    tsv = directory / "timing.tsv"
    if tsv.exists():
        data = dict(csv.reader(tsv.read_text().splitlines(), delimiter="\t"))
        require(Decimal(data["wns_ns"]) == wns and Decimal(data["whs_ns"]) == whs,
                "timing.tsv disagrees with timing summary")
        require(data["routed_fully"] == "1" and data["routing_errors"] == "0"
                and data["critical_drc_count"] == "0", "route or critical DRC failure")
        seen["timing TSVs"] += 1
    require(status.exists() or tsv.exists(), "missing routing evidence")


def check_sources(directory, design, period, seen):
    run = directory.parent
    config = run / "experiment.json"
    if config.exists():
        require(load(config)["case"] == design, "wrong experiment ID")
    receipt = run / "verification.json"
    rtl = run / "rtl"
    require(receipt.is_file() and rtl.is_dir(), "missing simulation evidence")
    recorded = load(receipt)
    hashes = {p.relative_to(rtl).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
              for p in rtl.rglob("*.sv")}
    require(hashes and recorded["status"] == "PASS" and hashes == recorded["rtl"],
            "simulation receipt or RTL mismatch")
    tests = Path(__file__).resolve().parents[4] / "comp_pipe/tests"
    tb = tests / Path(recorded["testbench"]).name
    require(hashlib.sha256(tb.read_bytes()).hexdigest() == recorded["testbench_sha256"],
            "testbench differs from simulation receipt")
    seen["testbench hashes"] += 1
    seen["RTL receipts"] += 1
    manifest = directory / "manifest.json"
    util = directory / "utilization.rpt"
    require(manifest.is_file() and util.is_file(), "missing manifest or utilization report")
    bundle = load(manifest)
    config = bundle["config"]
    require(bundle["verification"] == recorded, "different simulation supplied to implementation")
    require(all(bundle["files"].get("rtl/" + name) == digest
                for name, digest in hashes.items()), "RTL missing from physical manifest")
    for name, digest in bundle["files"].items():
        item = (directory / name).resolve()
        require(item.is_relative_to(directory.resolve()), "manifest path outside physical directory")
        require(hashlib.sha256(item.read_bytes()).hexdigest() == digest,
                f"mismatched physical source {name}")
    result = load(directory / "result.json")
    require(result["manifest_sha256"] == hashlib.sha256(manifest.read_bytes()).hexdigest(),
            "result belongs to a different implementation")
    seen["implementation manifests"] += 1
    require(abs(period - Decimal(str(config["period_ns"]))) <= Decimal("0.0005"),
            "target period differs from manifest")
    text = util.read_text(encoding="utf-8")
    labels = {"lut": "CLB LUTs", "ff": "CLB Registers", "dsp": "DSPs",
              "bram_tiles": "Block RAM Tile", "uram": "URAM"}

    def usage(key):
        value = match(r"^\|\s*" + labels[key] + r"\s*\|\s*([\d,.]+)", text)
        return Decimal(value.replace(",", ""))

    for key, limit in config.get("ppa_requirements", {}).items():
        if "max" in limit:
            require(usage(key) <= limit["max"], f"{key} exceeds limit")
    dsp = config.get("rtl_integrity_requirements", {}).get("modeled_dsp")
    if dsp is not None:
        require(usage("dsp") == dsp, "DSP count differs from requested parallelism")
    seen["resource checks"] += 1


def control_score(folder, period, seen):
    report = folder / "timing_summary.rpt"
    if report.exists():
        wns, whs, clock = summary(report)
        if (folder / "route_status.rpt").exists() or (folder / "timing.tsv").exists():
            evidence = Counter()
            check_route(folder, wns, whs, evidence)
            seen.update({"control " + key: n for key, n in evidence.items()})
        require(period == clock, "control and block clock periods differ")
        seen["control summaries"] += 1
        return wns
    if (folder / "timing.tsv").exists():
        data = dict(csv.reader((folder / "timing.tsv").read_text().splitlines(), delimiter="\t"))
        require(data["routed_fully"] == "1" and data["routing_errors"] == "0", "bad control route")
        seen["control TSVs"] += 1
        return Decimal(data["wns_ns"])
    result = load(folder / "result.json")
    require(result["status"] in {"PASS", "TIMING_FAILED"}, "control has no timing result")
    seen["control result records"] += 1
    return Decimal(result["metrics"]["wns_ns"])


def verify(row, root, seen, check_controls):
    design = row["design"]
    report = root / row["report"]
    wns, whs, period = summary(report)
    require((wns, whs) == (Decimal(row["best_block_ns"]), Decimal(row["hold_ns"])),
            "setup or hold differs from table")
    passed = wns >= 0 and whs >= 0
    require(row["timing_pass"] == str(passed), "timing pass flag differs")
    require(int(row["block_attempts"]) > 0, "invalid attempt count")
    check_route(report.parent, wns, whs, seen)
    check_sources(report.parent, design, period, seen)
    paths = report.with_name("critical_paths.rpt")
    if paths.exists():
        slack = match(r"^Slack \(\w+\)\s*:\s*([-.\d]+)ns", paths.read_text())
        require(Decimal(slack) == wns, "first critical path disagrees with WNS")
        seen["critical path reports"] += 1
    if design in RECOVERIES:
        require(not row["control_ns"] and not row["gain_ns"] and row["outcome"] == "Recovered route",
                "recovery cannot have a numeric gain")
        cohort = root / "comp-pipe-20261220"
        if check_controls:
            if design == "c03-upfront-lookup":
                failed = load(cohort / "controls" / design / "result.json")
                require("Synth 8-4556" in failed["error"], "expected memory synthesis failure")
            else:
                control = cohort / "runs" / design / "control-fixed/physical"
                failed = load(control / "result.json")
                require("Route 35-4445" in (control / "vivado.log").read_text(),
                        "expected DSP cascade routing failure")
            require(failed["status"] == "IMPLEMENTATION_FAILED" and not failed["metrics"],
                    "expected failed control without timing")
        seen["recoveries"] += 1
    else:
        control = Decimal(row["control_ns"])
        if check_controls:
            measured = control_score(root / "no-block" / design, period, seen)
            require(measured == control, f"control evidence says {measured}, table says {control}")
        require(wns - control == Decimal(row["gain_ns"]) > 0 and row["outcome"] == "Higher WNS",
                "gain or outcome disagrees with measured slack")
        seen["higher WNS"] += 1
    seen["timing passes"] += int(passed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("table", nargs="?", type=Path,
                        default=Path(__file__).with_name("updated-40.csv"))
    parser.add_argument("--table-controls-only", action="store_true",
                        help="use only the CSV control values for an unpackaged source table")
    args = parser.parse_args()
    seen = Counter()
    with args.table.open(newline="", encoding="utf-8") as stream:
        rows = list(csv.DictReader(stream))
    require(len(rows) == len({r["design"] for r in rows}) == len({r["report"] for r in rows}) == 40,
            "expected 40 distinct designs and reports")
    require(Counter(r["cohort"] for r in rows) == {"1-3": 30, "4": 10}, "unexpected cohort counts")
    for row in rows:
        try:
            verify(row, args.table.parent, seen, not args.table_controls_only)
        except (OSError, ValueError, KeyError, IndexError, InvalidOperation) as error:
            raise ValueError(f"{row['design']}: {error}") from error
    require((seen["higher WNS"], seen["recoveries"], seen["timing passes"]) == (38, 2, 34),
            "unexpected outcome totals")
    print("Verified 40 distinct designs")
    if args.table_controls_only:
        print("Control evidence skipped. Gains use the CSV values.")
    for label, n in sorted(seen.items()):
        print(f"{label}: {n}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError) as exc:
        sys.exit(f"FAIL: {exc}")
