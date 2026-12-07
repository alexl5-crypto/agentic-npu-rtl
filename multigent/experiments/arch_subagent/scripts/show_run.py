"""Show the scored slots and optionally unpack a verified run into a new directory."""
import argparse
import json
from pathlib import Path
from zipfile import ZipFile
from evidence import ROOT, read
from check_dataset import validate_run

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id",choices=sorted(p.stem for p in (ROOT/"data/trajectories").glob("*.json")))
    parser.add_argument("--extract",type=Path,help="new output directory")
    args=parser.parse_args()
    run=read(ROOT/"data/trajectories"/(args.run_id+".json"))
    validate_run(run)
    print(json.dumps({k:run[k] for k in ["run_id","category","workflow_status","functional_verification",
                                         "complete_native_tuple","rounds"]},indent=2))
    if args.extract:
        args.extract.mkdir(parents=True,exist_ok=False)
        with ZipFile(ROOT/run["evidence"]["path"]) as archive:
            archive.extractall(args.extract)
        print(f"Extracted {run['evidence']['members']} verified evidence files to {args.extract}")
