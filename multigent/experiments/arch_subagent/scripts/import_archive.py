"""Build the portable seed dataset from the lab archive. See DATASET.md."""
import argparse
import re
import shutil
import sqlite3
from pathlib import Path

from evidence import Bundle, RELEASE, ROOT, attempt, complete_tuple, digest, read, scored_rounds, selected, slots, write, seconds, route_counts


def accounting(database, run_id):
    if not database.is_file():
        return None
    with sqlite3.connect(f"{database.as_uri()}?mode=ro", uri=True) as db:
        row = db.execute("""SELECT COUNT(*), SUM(input_tokens), SUM(cached_tokens), SUM(output_tokens),
                         SUM(estimate_nanos), SUM(CASE WHEN state='RESERVED' THEN 1 ELSE 0 END)
                         FROM calls WHERE run_id=?""", (run_id,)).fetchone()
    if row[0]:
        return dict(zip(("ledger_calls", "input_tokens", "cached_tokens", "output_tokens", "estimated_cost_nanodollars",
                         "reserved_calls"), row))


def copy_prompt(name, request, spec, family, source):
    base = ROOT / "prompts" / name
    base.mkdir(parents=True, exist_ok=True)
    (base/"request.md").write_bytes(request.read_bytes())
    write(base/"spec.json", {"design_id":name, "family":family, "split":"archive_development",
                             "source":source, "request_sha256":digest(request.read_bytes()), "contract":spec})
    return name


def run_status(path):
    completion = read(path/"completion.json", {})
    review = read(path/"review-request.json", {})
    latest = read(path/"state/latest.json", {})
    status = completion.get("status") or review.get("status") or latest.get("status") or "NO_WORKFLOW_STATUS"
    errors = [str(e) for e in completion.get("errors", [])]
    if completion.get("orchestration_error"):
        errors.append(completion["orchestration_error"])
    if any("BUDGET_EXHAUSTED" in str(e).upper() or "BUDGETEXHAUSTED" in str(e).upper() for e in errors):
        return status, "budget_stop"
    if completion.get("reason"):
        errors.append(completion["reason"])
    return status, (errors[-1].splitlines()[0][:500] if errors else status)


class Importer:
    def __init__(self, storage, documents):
        self.storage = storage
        self.study = storage/"ppa-guidance-study-20261201"
        self.docs = documents/"ppa-guidance-study-20261201"
        self.gemm = storage/"gemm-trajectories-20261201"
        self.runs = {}
        self.pairs = []
        self.prompts = set()

    def save(self, record, bundle):
        rid = record["run_id"]
        if rid in self.runs:
            raise ValueError(f"Duplicate run {rid}")
        record["archive_key"] = bundle.root.relative_to(self.storage).as_posix()
        record["release"] = RELEASE
        record["evidence"] = bundle.finish(ROOT/"data/evidence"/(rid+".zip"))
        write(ROOT/"data/trajectories"/(rid+".json"),record)
        self.runs[rid] = record
        self.prompts.add(record["design_id"])

    def pair(self, pid, **fields):
        data = {"pair_id":pid, **fields}
        write(ROOT/"data/pairs"/(pid+".json"),data)
        self.pairs.append(pid)

    def native(self, p, rid, design, group, database=None, parent=None):
        bundle = Bundle(p)
        for pattern in ("architecture/*contract.yaml", "architecture/acceptance_criteria.yaml",
                        "architecture/module_manifest.json", "optimization/plan-p*.json",
                        "attempts/*-rtl_generator/rtl/*.sv", "rtl/*.sv", "inputs/original-rtl/*.sv",
                        "patchup/inspection-*.json", "reviews/pre-*.json", "reviews/post-*.json"):
            bundle.glob(pattern)
        # Keep implemented RTL, pre-check candidates and unimplemented terminal drafts distinct.
        attempts = []
        for f in (p/"synthesis").glob("*/manifest.json"):
            m = re.search(r"-p(\d+)-.*-attempt(\d+)$",f.parent.name)
            if not m:
                raise ValueError(f"Unrecognized native attempt {f.parent.name}")
            attempts.append(attempt(bundle,f.parent,int(m[1]),int(m[2])))
        attempts.sort(key=lambda a:a["attempt_number"])
        plan = read(p/"optimization/plan-p0.json", {})
        picked = scored_rounds(attempts,plan)
        status, reason = run_status(p)
        native_model = read(p/"state/latest.json",{}).get("model")
        record = {"run_id":rid, "design_id":design, "category":group, "parent_run_id":parent,
                  "workflow_status":status, "status_detail":reason, "model":native_model,
                  "functional_verification":"NOT_RUN", "attempts":attempts, "rounds":slots(picked),
                  "complete_native_tuple":complete_tuple(picked,plan),
                  "proposal":selected(plan,["action","evidence_manifest_sha256","affected_modules","summary"]),
                  "accounting":accounting(database,p.name) if database else None,
                  "draft_rtl_files":sorted(k for k in bundle.files if k.startswith("rtl/"))}
        record["first_submitted_attempt"] = attempts[0]["attempt"] if attempts else None
        if group=="inspector_replay":
            record["inspections"]=[selected(read(bundle.files[k]),["status","rule","issues","ppa_iteration","rtl_sha256"])
                                   for k in sorted(bundle.files) if k.startswith("patchup/")]
            record["reviews"]=[selected(read(bundle.files[k]),["decision","signature","readout_fixed","notes","time"])
                               for k in sorted(bundle.files) if k.startswith("reviews/")]
        self.save(record,bundle)
        return record

    def main_campaigns(self):
        ledger = self.gemm/"budget.sqlite3"
        for p in sorted((self.gemm/"runs").iterdir()):
            spec = read(p/"spec.json")
            if not spec:
                continue
            copy_prompt(p.name,p/"request.txt",{k:v for k,v in spec.items() if k!="request"},spec["family"],"gemm")
            self.native(p,p.name,p.name,"gemm_original",ledger)
        for p in sorted((self.study/"tuple-campaign-20261202/runs").glob("toy1-*")):
            spec = read(p/"requirements.json")
            spec.pop("source_requirements",None)
            family = re.sub(r"\d.*", "", p.name.split("-",2)[2])
            copy_prompt(p.name,p/"request.txt",spec,family,"toy")
            self.native(p,p.name,p.name,"toy_original",ledger)
        patch = self.study/"accum-readout-patchup-20261203"
        debug = self.study/"debugging-runs/b0001-03-gated-ffn-routing-recovery-20261203-r1"
        for entry in read(patch/"manifest.json")["runs"]:
            design = entry["case"]
            rid = f"inspector-{design}"
            p = patch/"runs"/design
            replay = self.native(p,rid,design,"inspector_replay",debug/"budget.sqlite3",design)
            before = self.runs[design]
            original = next(a for a in before["attempts"] if a["attempt"].endswith("/"+Path(entry["original_bundle"]).name))
            raw = {f"rtl/{f.name}":digest(f.read_bytes()) for f in (p/"inputs/original-rtl").glob("*.sv")}
            if raw!=original["rtl"]:
                raise ValueError(f"Replay seed mismatch {rid}")
            self.pair(rid,kind="archived_inspector_replay",control_run_id=design,guided_run_id=rid,
                      rule="UNREGISTERED_GLOBAL_ACCUMULATOR_READOUT",shared_start_rtl=raw,
                      control_attempt=original["attempt"],guided_first_attempt=next((a["attempt"] for a in replay["attempts"]),None),
                      limitations="Same archived starting RTL. Added readout latency allowed. No functional simulation. Recovery and manual reviews differ from a prospective budget-matched trial.")
        temporary = self.study/"temporary-selector-agent-test-20261203"
        temp_pairs = {x["case"]:x for x in read(temporary/"paired-results.json")}
        for case in sorted((temporary/"cases").iterdir()):
            design = case.name
            if design not in temp_pairs:
                self.native(case/"generation",f"temporary-{design}-generation",design,"temporary_generation",parent=design)
                continue
            for arm in ("control","temporary-agent"):
                self.native(case/arm,f"temporary-{design}-{arm}",design,"temporary_selector_arm",parent=design)
            raw = temp_pairs[design]
            self.pair("temporary-"+design,kind="temporary_selector_workflow",control_run_id=f"temporary-{design}-control",
                      guided_run_id=f"temporary-{design}-temporary-agent",shared_start_rtl=raw["rtl_before_agent"],
                      shared_identical_source_evidence=raw.get("shared_identical_source_evidence"),
                      functional_verification=raw.get("functional_verification"),wns_delta_ns=raw.get("delta_wns_ns_if_both_legally_routed"),
                      limitations="Earlier temporary-agent workflow. The archived pair review did not establish identical source evidence. Separate from the seven inspector replays.")
        self.native(debug,"debug-routing-gated-ffn","b0001-03-gated-ffn","routing_recovery_debug",
                    debug/"budget.sqlite3","b0001-03-gated-ffn")

    def comparison_point(self,root,rid,design,category,verification,iteration=None,model=None):
        bundle = Bundle(root)
        for f in ("verification.json","assessment.json","counts.json","results.xml"):
            bundle.add(root/f)
        bundle.glob("*_tb.py")
        a = attempt(bundle,root/"synthesis",iteration,0)
        self.save({"run_id":rid,"design_id":design,"category":category,"parent_run_id":None,
                   "workflow_status":a["native_status"],"model":model,"accounting":None,
                   "functional_verification":verification,"attempts":[a],"rounds":slots(scored_rounds([a],{})),
                   "complete_native_tuple":False},bundle)
        return a

    def additional(self):
        inventory = read(self.docs/"tuple-campaign-20261202/tuples-latest.json")
        seen = {}
        for item in inventory["supplemental_pairs"]:
            ids = []
            for side in ("before","after"):
                source = Path(item[side]["ppa_result"])
                rel = source.parts[source.parts.index("ppa-guidance-study-20261201")+1:-2]
                root = self.study.joinpath(*rel)
                rid = "fixed-"+"-".join(rel)
                design = {"D01 mapping":"toy1-d01-dot64","D03 reduction":"toy1-d03-gemv32x128",
                          "D05 retiming":"toy1-d05-dot64-500mhz","LSTM512 cofactor":"b0001-07-lstm",
                          "LSTM512 command":"b0001-07-lstm"}[item["name"]]
                if rid not in seen:
                    seen[rid] = self.comparison_point(root,rid,design,"supplemental_measurement",item["functional_verification"])
                ids.append(rid)
            before,after = [seen[i] for i in ids]
            if before["constraint_sha256"]!=after["constraint_sha256"] or before["config_sha256"]!=after["config_sha256"]:
                raise ValueError(f"Unmatched fixed measurements {item['name']}")
            self.pair("fixed-"+item["name"].lower().replace(" ","-"),kind=item["actor"],control_run_id=ids[0],
                      guided_run_id=ids[1],wns_delta_ns=round(after["metrics"]["wns_ns"]-before["metrics"]["wns_ns"],3),
                      limitations="Separately measured edits; LSTM comparisons share the same parent.")
        relaunch = self.study/"relaunches/c04-c05-h06-20261202-r1"
        for code,case in [("c02","c02-upfront-bundle"),("c03","c03-upfront-lookup"),("c04","c04-upfront-pipeline"),
                          ("c05","c05-upfront-conv"),("h06","h06-dot128-500mhz")]:
            prompt = self.study/("paired-runs" if code=="h06" else "cohorts")/(case+"-control" if code=="h06" else case)
            spec = read(prompt/"public-spec.json",{})
            copy_prompt(case,prompt/"request.txt",spec,case,"guidance_study")
            protocol_dir = self.study/"pairs"/case if code=="h06" else prompt
            protocol = read(protocol_dir/("pair.json" if code=="h06" else "registration.json"))
            guide = protocol_dir/("frozen-guidance.md" if code=="h06" else "guidance.md")
            guidance_path = ROOT/"rules/historical-guidance"/(code+".md")
            guidance_path.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(guide,guidance_path)
            points = []
            for arm in ("control","guided"):
                base = (relaunch/code/arm if code in {"c04","c05","h06"} else prompt/"arms"/arm)/"candidate"
                verification = read(base/"verification.json",{})
                points.append(self.comparison_point(base,f"{code}-{arm}",case,"historical_guidance_arm",
                              verification.get("verification_mode","UNKNOWN")+"_"+verification.get("status","UNKNOWN"),
                              1 if code=="h06" else 0, protocol.get("model")))
            self.pair(code,kind="shared_baseline_guidance" if code=="h06" else "upfront_generation_guidance",
                      control_run_id=f"{code}-control",guided_run_id=f"{code}-guided",model=protocol.get("model"),
                      guidance_sha256=digest(guide.read_bytes()),guidance_path=guidance_path.relative_to(ROOT).as_posix(),
                      shared_prompt_sha256=digest((prompt/"request.txt").read_bytes()),
                      budget=protocol.get("budgets",selected(protocol,["max_ppa_proposals","max_functional_repairs_per_proposal","max_synthesis_repairs_per_proposal"])),
                      shared_baseline_manifest_sha256=protocol.get("baseline_manifest_sha256"),
                      wns_delta_ns=(round(points[1]["metrics"]["wns_ns"]-points[0]["metrics"]["wns_ns"],3)
                                    if all(a["metrics"] for a in points) else None),
                      limitations="Historical arm outputs are separate measurements; these are not baseline-to-round-one tuples.")

    def shell(self):
        p = self.storage/"u55c-tracking-slr-hbm-20261204"
        b = Bundle(p)
        for pattern in ("src/*","build/physical/*.rpt","build/physical/placement.tsv",
                        "build/physical/readout_audit/summary.tsv","build/physical/readout_audit/cone.tsv",
                        "build/physical/readout_audit/audit.tcl","build/physical/readout_audit/summarize.py",
                        "build/sim/run.log","build/engine-hashes.txt","build/*.xo","build/hw-native-01/invocation.json",
                        "build/hw-native-01/queue.json","ROUTING_FAILURE_ANALYSIS_20261205.md"):
            b.glob(pattern)
        runlog = next(p.glob("build/hw-native-01/**/impl_1/runme.log"))
        b.add(runlog)
        design="b0001-05-tracking"
        rtl = {k:digest(v.read_bytes()) for k,v in b.files.items() if k.startswith("src/") and v.suffix in {".v",".sv",".cpp"} and not k.endswith("_tb.sv")}
        queue=read(p/"build/hw-native-01/queue.json")
        a={"attempt":"build/hw-native-01","iteration":0,"attempt_number":1,"native_status":"ROUTING_FAILED",
           "metrics":None,"rtl":rtl,"active_seconds":seconds(queue),"queue_seconds":queue.get("wait_seconds"),
           "config":{"part":"xcu55c","target_mhz":225},"route_flags":{},
           "route_counts":route_counts(p/"build/physical/route_status.rpt")}
        self.save({"run_id":"u55c-native-tracking","design_id":design,"category":"native_shell","model":None,
                   "parent_run_id":design,"workflow_status":"ROUTING_FAILED","accounting":None,"attempts":[a],
                   "status_detail":"Global congestion level 7; Test0 and Test1 inherited this one implementation.",
                   "verification_evidence":"build/sim/run.log","functional_verification":"FAR_WRAPPER_AND_RELAY_SIM_PASS",
                   "rounds":slots([a,None]),"complete_native_tuple":False},b)

    def finish(self):
        sources = {
            "gemm":"gemm-trajectories-20261201",
            "toy":"ppa-guidance-study-20261201/tuple-campaign-20261202",
            "inspector":"ppa-guidance-study-20261201/accum-readout-patchup-20261203",
            "temporary":"ppa-guidance-study-20261201/temporary-selector-agent-test-20261203",
            "debug":"ppa-guidance-study-20261201/debugging-runs",
            "shell":"u55c-tracking-slr-hbm-20261204",
            "guidance_study":"ppa-guidance-study-20261201",
            "catalogue":"ppa-guidance-study-20261201/catalogue/release-0000"}
        write(ROOT/"data/sources.json", {"release":RELEASE,"source_keys_relative_to":"--archive-root",
              "collections":sources,"portable_evidence":"data/evidence/<run-id>.zip",
              "excluded_bulk":["Vivado checkpoints","simulator build directories","controller logs","API request and response payloads"],
              "original_runtime_receipts":{str(f.relative_to(self.storage)):digest(f.read_bytes()) for f in
                    sorted(self.storage/value/"runtime-sha256.json" for value in sources.values()) if f.is_file()}})
        write(ROOT/f"cohorts/{RELEASE}.json", {"release":RELEASE,"split":"archive_development","held_out":[],
              "owners":None,"prompt_sha256":{p:read(ROOT/"prompts"/p/"spec.json")["request_sha256"] for p in sorted(self.prompts)},
              "design_ids":sorted(self.prompts),"run_ids":sorted(self.runs),"pair_ids":sorted(self.pairs),
              "settings":"Historical profiles differ by collection. See each attempt and its hashed input manifest."})
        catalogue=self.study/"catalogue/release-0000"
        for card in sorted(catalogue.glob("[0-9][0-9]_*.md")):
            expected=read(catalogue/"release.json")["files"][card.name]
            if digest(card.read_bytes())!=expected: raise ValueError(card)
            out=ROOT/"rules/historical-catalogue"/card.name
            out.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(card,out)


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive-root",type=Path,required=True)
    parser.add_argument("--documents-root",type=Path,required=True)
    args=parser.parse_args()
    imp=Importer(args.archive_root.resolve(),args.documents_root.resolve())
    imp.main_campaigns()
    imp.additional()
    imp.shell()
    imp.finish()
