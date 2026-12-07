"""Extract reported setup paths for the original 30 trajectories in the seed release."""
import re
from zipfile import ZipFile

from evidence import RELEASE, ROOT, read
from scorecard import csv_table


def field(block, pattern):
    match = re.search(pattern, block, re.MULTILINE)
    if match is None:
        raise ValueError(f"Missing report field {pattern!r} in {block[:160]!r}")
    return match[1].strip()


def parse_report(report):
    headers = list(re.finditer(r"^Slack \((?:MET|VIOLATED)\)", report, re.MULTILINE))
    if not headers:
        raise ValueError("Timing report has no path headers")
    for index, header in enumerate(headers):
        end = headers[index + 1].start() if index + 1 < len(headers) else len(report)
        block = report[header.start():end]
        if field(block, r"^\s*Path Type:\s*([^\n]+)").split()[0] != "Setup":
            raise ValueError("Expected a setup path")
        levels = field(block, r"^\s*Logic Levels:[ \t]*([^\n]+)")
        dsp = re.search(r"\bDSP_ALU=(\d+)", levels)
        yield {
            "rank": index + 1,
            "report_line": report.count("\n", 0, header.start()) + 1,
            "slack_ns": field(block, r"^Slack \(\w+\)\s*:\s*(-?[\d.]+)ns"),
            "source": field(block, r"^\s*Source:\s*([^\n]+)"),
            "destination": field(block, r"^\s*Destination:\s*([^\n]+)"),
            "logic_levels": int(levels.split()[0]),
            "dsp_alu": int(dsp[1]) if dsp else 0,
            "route_delay_pct": field(block, r"Data Path Delay:.*?route [\d.]+ns \(([\d.]+)%\)"),
            "logic_level_detail": levels,
        }


def main():
    rows = []
    for path in sorted((ROOT / "data/trajectories").glob("*.json")):
        run = read(path)
        if run["category"] not in {"gemm_original", "toy_original"}:
            continue
        attempts = {a["attempt"]: a for a in run["attempts"]}
        with ZipFile(ROOT / run["evidence"]["path"]) as archive:
            for iteration, point in enumerate(run["rounds"]):
                attempt = point["attempt"]
                if not attempt:
                    continue
                if point["ppa"]:
                    stage, filename = "routed", "critical_paths.rpt"
                elif attempts[attempt]["route_flags"].get("routing_errors") == "1":
                    stage, filename = "placed", "pre_route_critical_paths.rpt"
                else:
                    continue
                member = f"{attempt}/{filename}"
                for item in parse_report(archive.read(member).decode()):
                    rows.append({"run_id": run["run_id"], "round": iteration, "stage": stage,
                                 "report_member": member, **item})
    csv_table(ROOT / "reports" / RELEASE / "setup-paths.csv", rows)


if __name__ == "__main__":
    main()
