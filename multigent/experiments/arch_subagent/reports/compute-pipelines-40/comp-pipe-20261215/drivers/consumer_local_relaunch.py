"""Source-bound GPT-5.3 adapter optimization for three routed cases."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from multigent.comp_pipe import bench
from multigent.comp_pipe.study import group_environment, save

ROOT = Path(__file__).resolve().parents[1]
RUN = os.environ.get("COMP_PIPE_LOCALITY_ARM", "consumer-local-r01")
if RUN not in {"consumer-local-r01", "consumer-local-codex-r01"}:
    raise ValueError("Unknown consumer-local trial arm")
MODEL = "gpt-5.3-codex"
CASES = {
    "b0001-01-qkv": ("engine-slrs", "b0001_01_qkv_top",
                   ("b0001_01_qkv_top", "qkv_gemm_engine", "readout_arbiter")),
    "b0001-02-attention": ("staged-readout", "b0001_02_attention_top", ("attention_score_engine",)),
    "b0001-06-gru": ("fixed-source", "b0001_06_gru_top", ("b0001_06_gru_top", "gru_gemv_engine")),
}


def paths(case):
    base = ROOT / "runs" / case
    return base / RUN, base / CASES[case][0] / "physical"


def stage(case, *, already_assembled=False):
    arm, parent = paths(case)
    result = bench.read(parent / "result.json")
    receipt = bench.read(parent.parent / "verification.json")
    manifest_sha = bench.digest(parent / "manifest.json")
    if (receipt["status"] != "PASS" or receipt["rtl"] != bench.rtl_hashes(parent / "rtl")
            or result["manifest_sha256"] != manifest_sha or not result.get("metrics")):
        raise RuntimeError("The parent must be a verified routed build")
    guide_sha = bench.digest(arm / "guide.txt")
    if not already_assembled:
        shutil.copytree(parent / "rtl", arm / "rtl")
    author = "Codex local" if already_assembled else MODEL
    shutil.copyfile(arm.parent / "r02" / "request.md", arm / "request.md")
    shutil.copyfile(Path(__file__).with_name("consumer-local-rule.md"), arm / "rule.md")
    save(arm / "experiment.json", {
        "case": case, "arm": "consumer-local adapter optimization", "author": author,
        "comparison_arm": str(parent.parent), "parent_wns_ns": result["metrics"]["wns_ns"],
        "parent_manifest_sha256": manifest_sha, "guide_sha256": guide_sha,
        "rule_sha256": bench.digest(arm / "rule.md"),
    })


def module_header(text):
    text = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)
    return re.sub(r"\s+", "", text[text.index("module "):text.index(");") + 2])


def check_sources(case):
    arm, parent = paths(case)
    _, top, allowed = CASES[case]
    original = bench.rtl_hashes(parent / "rtl")
    revised = bench.rtl_hashes(arm / "rtl")
    changed = {name for name in revised if revised[name] != original.get(name)}
    if original.keys() != revised.keys() or not changed or not changed <= {name + ".sv" for name in allowed}:
        raise RuntimeError(f"Unexpected source changes: {sorted(changed)}")
    name = top + ".sv"
    if module_header((parent / "rtl" / name).read_text()) != module_header((arm / "rtl" / name).read_text()):
        raise RuntimeError("The public declaration changed")
    save(arm / "source-check.json", {"status": "PASS", "changed": sorted(changed), "rtl": revised})


def automatic_placement_guide(arm):
    """Keep the historical QKV input intact, but do not inherit its floorplan."""
    guide = (arm / "guide.txt").read_text()
    guide = guide.replace("Use the parent engine-slrs floorplan, clock and Tcl.",
                          "Use the archived clock and automatic placement.")
    guide = guide.replace("the matched-floorplan result.", "the automatic-placement result.")
    guide = guide.replace("1,536 compute DSPs and 80 RAMB18s in each SLR",
                          "4,608 compute DSPs and 240 RAMB18s across the device")
    return guide


def generate(case):
    from multigent.agents.rtl_generator import RTLGeneratorAgent
    from multigent.agents.source_checks import sv_port_names

    arm, parent = paths(case)
    _, top, allowed = CASES[case]
    info = bench.read(arm / "experiment.json")
    prior = bench.rtl_hashes(parent / "rtl")
    if bench.digest(arm / "guide.txt") != info["guide_sha256"] or prior != bench.rtl_hashes(arm / "rtl"):
        raise RuntimeError("Guide or parent staging has changed")
    top_text = (parent / "rtl" / (top + ".sv")).read_text()
    ports = [{"name": p} for p in sorted(sv_port_names(top_text, top))]
    modules = [{"name": Path(name).stem, "ports": ports if Path(name).stem == top else []} for name in prior]
    context = {
        "user_request": (arm / "request.md").read_text(),
        "fixed_rtl_constraints": "Preserve the public module declaration, arithmetic, reset and transport.",
        "synthesis_policy": "Use the archived part, clock, I/O and DSP/BRAM structure. Leave placement to Vivado. Do not assign sites, pblocks or SLRs.",
        "frozen_architecture": {
            "architecture_contract": {
                "source": "Exact independently verified parent RTL", "parent_rtl_sha256": prior,
                "scope": "Local control retiming per case guide. Update private wrapper ports together only "
                         "where authorized. Preserve compute/library blocks and public behavior.",
                "case_guide": automatic_placement_guide(arm),
            },
            "interface_contract": {"top_module": top, "declaration": top_text.split(");", 1)[0] + ");"},
            "module_manifest": {"modules": modules},
            "acceptance_criteria": "Independent arithmetic and protocol regressions. Preserve public behavior.",
        },
    }
    feedback = {"frozen_verifier": True, "optimization_plan": {
        "affected_modules": list(allowed),
        "protected_modules": [m["name"] for m in modules if m["name"] not in allowed],
        "rule": (arm / "rule.md").read_text(),
        "directive": "Implement narrow locality rewrite from case guide. Emit complete changed files only.",
    }}
    if (arm / "retry-feedback.txt").is_file():
        feedback["independent_check_feedback"] = (arm / "retry-feedback.txt").read_text()
    save(arm / "rtl-context.json", context)
    save(arm / "rule-feedback.json", feedback)
    result = RTLGeneratorAgent(model=MODEL).run(
        context, task_type="PPA_OPTIMIZATION", feedback=feedback, output_dir=arm / "rtl", run_id=RUN)
    save(arm / "rtl-generation.json", {k: v for k, v in result.items() if k != "files"})
    if result["status"] != "RTL_GENERATED":
        raise RuntimeError("RTL agent " + result["status"])
    check_sources(case)


def extra_test(case, name):
    arm, _ = paths(case)
    dest = arm / name
    dest.mkdir()
    shutil.copytree(arm / "rtl", dest / "rtl")
    config = bench.read(arm / "experiment.json")
    save(dest / "experiment.json", {**config, "testbench": name})
    bench.check_simulation(dest)


def protocol_receipts(case, arm, rtl):
    if case == "b0001-01-qkv":
        receipts = [arm / "locality-candidate-check" / "verification.json"]
    elif case == "b0001-02-attention":
        receipts = [arm / "tb_attention_staged_readout" / "verification.json"]
        focused = sorted((arm / "local-control-check").glob("run.*/sources.sha256"))[-1]
        found = {}
        for line in focused.read_text().splitlines():
            sha, filename = line.split(maxsplit=1)
            if filename.startswith("rtl/"):
                found[filename.removeprefix("rtl/")] = sha
        if found != rtl:
            raise RuntimeError("Focused Attention test source set differs from physical input")
        for stage in (1, 3):
            if not re.search(r"^PASS attention local control ",
                             (focused.parent / f"run-{stage}.log").read_text(), re.M):
                raise RuntimeError("Focused Attention protocol fixture did not pass")
    else:
        receipts = [arm / "tb_gru_registered_load" / "verification.json"]
    result = {}
    for path in receipts:
        receipt = bench.read(path)
        if receipt["status"] != "PASS" or receipt["rtl"] != rtl:
            raise RuntimeError(f"Protocol fixture receipt has a different source set: {path}")
        result[str(path.relative_to(arm))] = bench.digest(path)
    if case == "b0001-02-attention":
        for filename in ("sources.sha256", "run-1.log", "run-3.log"):
            path = focused.parent / filename
            result[str(path.relative_to(arm))] = bench.digest(path)
    return result


def prepare(case):
    arm, parent = paths(case)
    rtl = bench.rtl_hashes(arm / "rtl")
    checks = protocol_receipts(case, arm, rtl)
    physical = bench.prepare(arm)
    manifest_file = physical / "manifest.json"
    manifest = bench.read(manifest_file)
    seed_manifest = bench.read(parent / "manifest.json")
    if seed_manifest["config"] != manifest["config"]:
        raise RuntimeError("Physical configuration changed")
    # bench.prepare already restored the original clock, I/O and tool recipe.
    # A comparison parent's extra Tcl may bind entire engines to fixed SLRs.
    if seed_manifest["files"].get("constraints.xdc") != manifest["files"].get("constraints.xdc"):
        raise RuntimeError("Archived clock or I/O constraints differ from parent")
    diagnostics = physical / "consumer-local-pre-route.tcl"
    shutil.copyfile(Path(__file__).with_name(diagnostics.name), diagnostics)
    run_tcl = physical / "run.tcl"
    recipe = run_tcl.read_text()
    if re.search(r"engine-slrs\.tcl|qkv_\w+_engine_placement|create_pblock|USER_SLR_ASSIGNMENT", recipe, re.I):
        raise RuntimeError("Unexpected placement policy in archived recipe")
    if recipe.count("\nroute_design\n") != 1:
        raise RuntimeError("Cannot identify the parent route command")
    run_tcl.write_text(recipe.replace("\nroute_design\n", f"\nsource {diagnostics.name}\nroute_design\n"))
    manifest["files"][diagnostics.name] = bench.digest(diagnostics)
    manifest["files"]["run.tcl"] = bench.digest(run_tcl)
    manifest["protocol_verification_sha256"] = checks
    save(manifest_file, manifest)
    compare = bench.read(arm / "comparison.json")
    compare["placement"] = "automatic"
    compare["parent_had_engine_constraints"] = "engine-slrs.tcl" in seed_manifest["files"]
    compare["immediate_parent_wns_ns"] = bench.read(arm / "experiment.json")["parent_wns_ns"]
    compare["treatment_manifest_sha256"] = bench.digest(manifest_file)
    save(arm / "comparison.json", compare)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("stage", "record", "generate", "_generate", "verify", "extra", "prepare"))
    parser.add_argument("case", choices=CASES)
    parser.add_argument("--testbench")
    args = parser.parse_args()
    if args.action == "generate":
        environment = group_environment(paths(args.case)[0])
        environment.update(NPU_AGENT_REASONING_EFFORT="medium", NPU_AGENT_MAX_OUTPUT_TOKENS="16384")
        return subprocess.run([sys.executable, str(Path(__file__).resolve()), "_generate", args.case],
                              env=environment, check=False).returncode
    if args.action == "verify":
        check_sources(args.case)
        bench.check_simulation(paths(args.case)[0])
    elif args.action == "record":
        stage(args.case, already_assembled=True)
    elif args.action == "extra":
        extra_test(args.case, args.testbench)
    else:
        {"stage": stage, "_generate": generate, "prepare": prepare}[args.action](args.case)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
