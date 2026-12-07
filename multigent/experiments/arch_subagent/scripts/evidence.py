"""Portable evidence bundles for the December 2026 archive release (standard library)."""
import hashlib
import json
import re
from datetime import datetime
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
RELEASE = "archive-20261207"
ROUTED = {"TIMING_FAILED", "PASS"}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path, default=None):
    return json.loads(path.read_bytes()) if path.is_file() else default


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + "\n")


def selected(data, keys):
    return {k: data[k] for k in keys if k in data}


def seconds(queue):
    start, end = queue.get("execution_started_at"), queue.get("finished_at")
    if start and end:
        return round((datetime.fromisoformat(end) - datetime.fromisoformat(start)).total_seconds(), 3)


class Bundle:
    def __init__(self, root):
        self.root = root
        self.files = {}

    def add(self, path):
        if not path.is_file():
            return None
        key = path.relative_to(self.root).as_posix()
        self.files[key] = path
        return key

    def glob(self, pattern):
        return [self.add(p) for p in sorted(self.root.glob(pattern)) if p.is_file()]

    def finish(self, destination):
        destination.parent.mkdir(parents=True, exist_ok=True)
        index = {}
        with ZipFile(destination, "w") as archive:
            for key, path in sorted(self.files.items()):
                content = path.read_bytes()
                index[key] = {"bytes": len(content), "sha256": digest(content)}
                self._member(archive, key, content)
            self._member(archive, "EVIDENCE-INDEX.json", json.dumps(index, sort_keys=True).encode())
        return {"path": destination.relative_to(ROOT).as_posix(), "bytes": destination.stat().st_size,
                "sha256": digest(destination.read_bytes()), "members": len(index)}

    @staticmethod
    def _member(archive, key, data):
        info = ZipInfo(key, (1980, 1, 1, 0, 0, 0))
        info.external_attr = 0o100644 << 16
        archive.writestr(info, data, compress_type=ZIP_DEFLATED, compresslevel=6)


def route_counts(report):
    if not report.is_file():
        return {}
    counts = {}
    for label, value in re.findall(r"# of ([a-z ]+)[.]+\s*:\s*([0-9,]+)\s*:",report.read_text(errors="replace")):
        counts[label.replace(" ","_")] = int(value.replace(",",""))
    return counts


def attempt(bundle, path, iteration, order):
    manifest_file = path / "manifest.json"
    manifest = read(manifest_file)
    result = read(path / "result.json", {})
    manifest_sha = digest(manifest_file.read_bytes())
    status = result.get("status", "NO_RESULT")
    expected = {**manifest["files"], **result.get("reports", {})}
    # Study bundles may cite only native source, constraints, Tcl and tool reports.
    for name, checksum in expected.items():
        if Path(name).is_absolute() or ".." in Path(name).parts or Path(name).suffix not in {
                ".sv", ".v", ".svh", ".vh", ".tcl", ".xdc", ".rpt", ".tsv"}:
            raise ValueError(f"Unexpected native evidence member {name}")
        member = path / name
        if not member.is_file() or digest(member.read_bytes()) != checksum:
            raise ValueError(f"Native hash mismatch {member}")
        bundle.add(member)
    if result.get("manifest_sha256") and result["manifest_sha256"] != manifest_sha:
        raise ValueError(f"Result cites different source manifest {path}")
    for name in ("manifest.json", "result.json", "completed.marker", "timing.tsv", "route_status.rpt",
                 "pre_route_critical_paths.rpt", "pre_route_utilization.rpt", "repair-evidence.json"):
        bundle.add(path / name)
    # Keep the router's actionable error even for attempts that stopped before a report.
    diagnostics = []
    log = path / "vivado.log"
    if log.is_file() and status not in ROUTED:
        with log.open(errors="replace") as stream:
            for line in stream:
                if re.match(r"^(ERROR|CRITICAL WARNING):",line):
                    diagnostics.append(line.strip()[:600])
    timing = {}
    flags = path / "timing.tsv"
    if flags.is_file():
        timing = dict(line.split("\t", 1) for line in flags.read_text().splitlines() if "\t" in line)
    metrics = None
    if status in ROUTED:
        if not (result.get("return_code") == 0 and (result.get("metrics") or {}).get("wns_ns") is not None
                and timing.get("routed_fully") == "1" and timing.get("routing_errors") == "0"
                and result.get("manifest_sha256") == manifest_sha
                and (path / "completed.marker").read_text().strip() == "VIVADO_OOC_COMPLETE"):
            raise ValueError(f"Cannot verify routed PPA for {path}")
        metrics = result["metrics"]
    rtl = {k:v for k,v in manifest["files"].items() if k.startswith("rtl/")}
    config = manifest["config"]
    queue = read(path / "tool-queue.json", {})
    return {"attempt": path.relative_to(bundle.root).as_posix(), "iteration": iteration,
            "attempt_number": order, "native_status": status, "metrics": metrics,
            "route_flags": selected(timing, ["routed_fully","routing_errors"]),
            "route_counts": route_counts(path / "route_status.rpt"),
            "diagnostics": diagnostics[-8:], "manifest_sha256": manifest_sha, "rtl": rtl,
            "constraint_sha256": manifest["files"].get("constraints.xdc"), "top_module": manifest["top_module"],
            "config": selected(config, ["part","clock_port","period_ns","max_threads","ppa_requirements"]),
            "config_sha256": digest(json.dumps(config,sort_keys=True).encode()),
            "verification": selected(manifest["verification"], ["status","verification_mode","functional_verification"]),
            "active_seconds": seconds(queue), "queue_seconds": queue.get("wait_seconds"),
            "queue_status": queue.get("status")}


def scored_rounds(attempts, plan):
    picked = []
    for iteration in (0, 1):
        members = [a for a in attempts if a["iteration"] == iteration]
        finished = [a for a in members if a["native_status"] != "NO_RESULT"]
        choices = finished or members
        if iteration == 0 and plan.get("evidence_manifest_sha256"):
            bound = [a for a in members if a["manifest_sha256"] == plan["evidence_manifest_sha256"]]
            if bound:
                choices = bound
        picked.append(choices[-1] if choices else None)
    return picked


def slots(picked):
    return [{"attempt": a["attempt"], "rtl_available": bool(a["rtl"]), "ppa": a["metrics"]}
            if a else {"attempt": None, "rtl_available": False, "ppa": None} for a in picked]


def complete_tuple(picked, plan):
    zero, one = picked
    return bool(zero and one and zero["metrics"] and one["metrics"]
                and plan.get("action") == "OPTIMIZE" and plan.get("evidence_manifest_sha256") == zero["manifest_sha256"]
                and zero["config_sha256"] == one["config_sha256"]
                and zero["constraint_sha256"] == one["constraint_sha256"] and zero["rtl"] != one["rtl"])
