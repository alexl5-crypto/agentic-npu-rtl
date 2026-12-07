"""Verify portable manifests, evidence and four-tuple lineage without EDA tools."""
import argparse
import importlib.util
import json
from pathlib import Path
from zipfile import ZipFile
from evidence import ROOT, RELEASE, ROUTED, complete_tuple, digest, read, scored_rounds, slots


def check(condition, message):
    if not condition:
        raise ValueError(message)


def validate_run(run):
    rid = run["run_id"]
    ref = run["evidence"]
    path = ROOT/ref["path"]
    check(path.stat().st_size==ref["bytes"] and digest(path.read_bytes())==ref["sha256"],f"{rid}: archive")
    with ZipFile(path) as z:
        index = json.loads(z.read("EVIDENCE-INDEX.json"))
        check(set(z.namelist())==set(index)|{"EVIDENCE-INDEX.json"} and len(index)==ref["members"]
              and len(z.namelist())==len(index)+1, f"{rid}: member list")
        for name, meta in index.items():
            check(not Path(name).is_absolute() and ".." not in Path(name).parts, name)
            content = z.read(name)
            check(digest(content)==meta["sha256"] and len(content)==meta["bytes"], f"{rid}: {name}")
        for a in run["attempts"]:
            key=a["attempt"]+"/"
            if run["category"]=="native_shell":
                for name,sha in a["rtl"].items():
                    check(index[name]["sha256"]==sha, f"{rid}: shell source {name}")
                check("Route 35-3" in z.read(next(n for n in index if n.endswith("impl_1/runme.log"))).decode(errors="replace"),rid)
                check(a["metrics"] is None,rid)
                continue
            manifest=json.loads(z.read(key+"manifest.json"))
            check(index[key+"manifest.json"]["sha256"]==a["manifest_sha256"],key)
            check(a["rtl"]=={k:v for k,v in manifest["files"].items() if k.startswith("rtl/")},key+"rtl")
            check(a["config_sha256"]==digest(json.dumps(manifest["config"],sort_keys=True).encode()),key+"config")
            result=json.loads(z.read(key+"result.json")) if key+"result.json" in index else {}
            for name,sha in {**manifest["files"],**result.get("reports",{})}.items():
                check(index[key+name]["sha256"]==sha, key+name)
            check(a["native_status"]==result.get("status","NO_RESULT"),key+"status")
            if result.get("status") in ROUTED:
                flags=dict(line.split("\t",1) for line in z.read(key+"timing.tsv").decode().splitlines() if "\t" in line)
                check(flags.get("routed_fully")=="1" and flags.get("routing_errors")=="0" and
                      z.read(key+"completed.marker").strip()==b"VIVADO_OOC_COMPLETE" and
                      result.get("return_code")==0 and result.get("manifest_sha256")==a["manifest_sha256"] and
                      a["metrics"]==result["metrics"] and a["metrics"]["wns_ns"] is not None,key+"ppa")
            else:
                check(a["metrics"] is None,key+"failed PPA")
        plan=run.get("proposal",{})
        if plan:
            raw=json.loads(z.read("optimization/plan-p0.json"))
            check(all(raw.get(k)==v for k,v in plan.items()),rid+" plan")
        picked=scored_rounds(run["attempts"],plan)
        check(run["rounds"]==slots(picked),rid+" round pointers")
        check(run["complete_native_tuple"]==complete_tuple(picked,plan),rid+" tuple classification")


def check_rule():
    rule=ROOT/"rules/accumulator-readout"
    config=read(rule/"rule.json")
    check(digest((rule/"inspector.py").read_bytes())==config["detector_sha256"],"frozen detector")
    spec=importlib.util.spec_from_file_location("archived_inspector",rule/"inspector.py")
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    for fixture,status in config["fixtures"].items():
        actual=module.inspect_rtl(rule/"fixtures"/fixture)
        check(actual["status"]==status and actual["model_calls"]==0,fixture)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--schema",action="store_true",help="also apply JSON Schema (requires jsonschema)")
    args=parser.parse_args()
    release=read(ROOT/f"cohorts/{RELEASE}.json")
    runs={p.stem:read(p) for p in (ROOT/"data/trajectories").glob("*.json")}
    pairs={p.stem:read(p) for p in (ROOT/"data/pairs").glob("*.json")}
    prompts={p.parent.name:read(p) for p in (ROOT/"prompts").glob("*/spec.json")}
    for ids,records in [(release["run_ids"],runs),(release["design_ids"],prompts),(release["pair_ids"],pairs)]:
        check(sorted(records)==ids,"release inventory")
    if args.schema:
        from jsonschema import Draft202012Validator
        for name,records in [("trajectory",runs),("pair",pairs),("prompt",prompts)]:
            schema=read(ROOT/f"schemas/{name}.schema.json")
            validator=Draft202012Validator(schema)
            for row in records.values():
                validator.validate(row)
    for key,p in prompts.items():
        check(key==p["design_id"] and p["request_sha256"]==release["prompt_sha256"][key]
              ==digest((ROOT/"prompts"/key/"request.md").read_bytes()),key)
    for key,r in runs.items():
        check(r["run_id"]==key and r["design_id"] in prompts and r["release"]==RELEASE,key)
        if r.get("parent_run_id"):
            check(r["parent_run_id"] in runs,key)
        validate_run(r)
    for key,p in pairs.items():
        control=runs[p["control_run_id"]]
        guided=runs[p["guided_run_id"]]
        check(p["pair_id"]==key,key)
        if p["kind"]=="archived_inspector_replay":
            source=next(a for a in control["attempts"] if a["attempt"]==p["control_attempt"])
            check(source["rtl"]==p["shared_start_rtl"],key+" original RTL")
            with ZipFile(ROOT/guided["evidence"]["path"]) as z:
                index=json.loads(z.read("EVIDENCE-INDEX.json"))
                raw={"rtl/"+Path(k).name:v["sha256"] for k,v in index.items() if k.startswith("inputs/original-rtl/")}
                check(raw==source["rtl"],key+" replay source")
    check_rule()
    print(f"{len(prompts)} prompts, {len(runs)} records, {len(pairs)} comparisons and both detector fixtures verified.")
    print(f"{sum(len(r['attempts']) for r in runs.values())} archived implementation entries verified.")


if __name__=="__main__":
    main()
