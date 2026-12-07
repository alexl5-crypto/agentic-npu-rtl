"""Regenerate the portable archive tables from the checked-in data."""
import csv
from collections import Counter
from evidence import ROOT, RELEASE, read


def csv_table(path, rows):
    with path.open("w",newline="") as out:
        writer=csv.DictWriter(out,fieldnames=list(rows[0]),lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    out=ROOT/"reports"/RELEASE
    out.mkdir(parents=True,exist_ok=True)
    runs={p.stem:read(p) for p in sorted((ROOT/"data/trajectories").glob("*.json"))}
    summary=[]
    measurements=[]
    for key,r in runs.items():
        a,b=r["rounds"]
        mask=", ".join("yes" if t else "—" for t in (a["rtl_available"],a["ppa"],b["rtl_available"],b["ppa"]))
        summary.append({"run_id":key,"design_id":r["design_id"],"category":r["category"],"workflow_status":r["workflow_status"],
                        "tuple_slots":mask,"verified_native_tuple":r["complete_native_tuple"],"recorded_implementation_entries":len(r["attempts"]),
                        "wns0_ns":(a["ppa"] or {}).get("wns_ns"),"wns1_ns":(b["ppa"] or {}).get("wns_ns"),
                        "functional_verification":r["functional_verification"],"accounted_calls":(r["accounting"] or {}).get("ledger_calls"),
                        "input_tokens":(r["accounting"] or {}).get("input_tokens"),"output_tokens":(r["accounting"] or {}).get("output_tokens")})
        for x in r["attempts"]:
            metrics=x["metrics"] or {}
            measurements.append({"run_id":key,"category":r["category"],"attempt":x["attempt"],"native_round":x["iteration"],
                                 "native_status":x["native_status"],"routed_ppa_available":bool(metrics),
                                 **{k:metrics.get(k) for k in ("wns_ns","whs_ns","lut","ff","dsp","bram_tiles","uram","estimated_power_w","requested_clock_mhz")},
                                 "unrouted_nets":x.get("route_counts",{}).get("unrouted_nets"),
                                 "nets_with_routing_errors":x.get("route_counts",{}).get("nets_with_routing_errors"),
                                 "nets_with_resource_conflicts":x.get("route_counts",{}).get("nets_with_resource_conflicts"),
                                 "active_seconds":x["active_seconds"],"queue_seconds":x["queue_seconds"]})
    csv_table(out/"trajectories.csv",summary)
    csv_table(out/"attempts.csv",measurements)
    pairs=[]
    for f in sorted((ROOT/"data/pairs").glob("*.json")):
        p=read(f); row={"pair_id":p["pair_id"],"kind":p["kind"]}
        for side in ("control","guided"):
            run=runs[p[side+"_run_id"]]
            name=p.get("control_attempt" if side=="control" else "guided_first_attempt")
            a=next((a for a in run["attempts"] if not name or a["attempt"]==name),None) or {}
            row.update({side+"_run_id":run["run_id"],side+"_attempt":a.get("attempt"),
                        side+"_status":a.get("native_status","NO_IMPLEMENTATION"),
                        side+"_wns_ns":(a.get("metrics") or {}).get("wns_ns"),
                        side+"_nets_with_resource_conflicts":a.get("route_counts",{}).get("nets_with_resource_conflicts")})
        x,y=row["control_wns_ns"],row["guided_wns_ns"]
        row["wns_delta_ns"]=round(y-x,3) if x is not None and y is not None else None
        pairs.append(row)
    csv_table(out/"pairs.csv",pairs)
    categories=Counter(r["category"] for r in runs.values())
    lines=["# December 7 archive scorecard","","The four slots are implemented baseline RTL, legally routed baseline PPA, implemented round-one RTL and legally routed round-one PPA. The native-tuple count also requires a changed RTL set, matching physical configuration and an optimizer plan bound to the baseline. Archived standalone measurements and controlled-arm comparisons have their own populations.","",
           "| Population | Records | Implementation entries | Routed datapoints | Complete native tuples |","|---|---:|---:|---:|---:|"]
    for cat,n in sorted(categories.items()):
        rows=[r for r in runs.values() if r["category"]==cat]; aa=[a for r in rows for a in r["attempts"]]
        lines.append(f"| {cat} | {n} | {len(aa)} | {sum(a['metrics'] is not None for a in aa)} | {sum(r['complete_native_tuple'] for r in rows)} |")
    lines.extend(["","[All trajectory rows](trajectories.csv) · [Attempts and metrics](attempts.csv) · [Paired comparisons](pairs.csv)","","| Record | Historical status | Four slots | WNS0 (ns) | WNS1 (ns) |","|---|---|---|---:|---:|"])
    for row in summary:
        key=row["run_id"]
        def number(k): return "—" if row[k] is None else f"{row[k]:.3f}"
        lines.append(f"| [{key}](../../data/trajectories/{key}.json) | {row['workflow_status']} | {row['tuple_slots']} | {number('wns0_ns')} | {number('wns1_ns')} |")
    (out/"README.md").write_text("\n".join(lines)+"\n")


if __name__=="__main__":
    main()
