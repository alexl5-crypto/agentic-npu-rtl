"""Bind optional prebuilt components into architecture and generated RTL artifacts."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

from multigent.agents.base import AgentRuntimeError
from multigent.agents.source_checks import sv_port_names


SELECTION_FILE = "comp_pipe_selection.json"
SOURCE_DIRECTORY = "comp_pipe"
IDENTIFIER = r"[A-Za-z_][\w$]*"
MODULE_DECLARATION = re.compile(r"\bmodule\s+(?:automatic\s+)?(" + IDENTIFIER + r")\b")
SV_COMMENTS = re.compile(r"/\*.*?\*/|//[^\n]*", flags=re.S)


def digest(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


def read_catalog(path: Path) -> tuple[dict, dict[str, bytes]]:
    """Validate the local catalog and bind its implementations to exact hashes."""
    raw = path.read_bytes()
    entries = json.loads(raw).get("components")
    if not isinstance(entries, list):
        raise AgentRuntimeError("comp_pipe catalog must contain a components list")
    source = {}
    components = {}
    for item in entries:
        name = item["module"]
        if not isinstance(name, str) or not re.fullmatch(r"cp_[A-Za-z0-9_]+", name) or name in components:
            raise AgentRuntimeError(f"Invalid or duplicate comp_pipe module {name!r}")
        relative = Path(item["source"])
        if relative.is_absolute() or ".." in relative.parts or relative.suffix != ".sv":
            raise AgentRuntimeError(f"Invalid comp_pipe source path {relative}")
        contents = (path.parent / relative).read_bytes()
        sv = contents.decode("utf-8")
        declarations = MODULE_DECLARATION.findall(SV_COMMENTS.sub("", sv))
        ports = [p["name"] for p in item["ports"]]
        if declarations != [name] or len(ports) != len(set(ports)) or sv_port_names(sv, name) != set(ports):
            raise AgentRuntimeError(f"comp_pipe source/interface disagrees with catalog for {name}")
        for port in item["ports"]:
            if port["direction"] not in {"input", "output", "inout"} or not isinstance(port["signed"], bool):
                raise AgentRuntimeError(f"Invalid catalog port for {name}: {port['name']}")
            if not isinstance(port["width"], str) or not port["width"].strip():
                raise AgentRuntimeError(f"Missing catalog port width for {name}: {port['name']}")
        width_symbols = {token for p in item["ports"] for token in re.findall(IDENTIFIER, p["width"])}
        local_parameters = set(re.findall(
            r"\blocalparam\s+(?:(?:int|integer|logic|bit|unsigned|signed)\s+)*(" + IDENTIFIER + r")\s*=",
            SV_COMMENTS.sub("", sv),
        ))
        components[name] = {
            "module": name,
            "path": f"{SOURCE_DIRECTORY}/{name}.sv",
            "description": item["description"],
            "parameters": item.get("parameters", {}),
            "local_width_symbols": sorted(width_symbols & local_parameters),
            "ports": item["ports"],
            "requires": sorted(set(item.get("requires", []))),
            "sha256": digest(contents),
        }
        source[name] = contents
    for entry in components.values():
        unknown = set(entry["requires"]) - components.keys()
        if unknown:
            raise AgentRuntimeError(f"{entry['module']} requires missing comp_pipe modules {sorted(unknown)}")
        body = SV_COMMENTS.sub("", source[entry["module"]].decode("utf-8"))
        entry["dependency_bindings"] = [
            {"child": child, "instance": instance, "parameter_overrides": overrides}
            for child in entry["requires"]
            for instance, overrides in _instances(body, child)
        ]
    return {"catalog_sha256": digest(raw), "components": list(components.values())}, source


def component_parameters(selection: dict) -> dict[str, set[str]]:
    return {
        entry["module"]: set(entry["parameters"]) | set(entry.get("local_width_symbols", []))
        for entry in selection["components"]
    }


def reachable(top: str, edges: dict) -> set[str]:
    visited = set()
    pending = [top]
    while pending:
        name = pending.pop()
        if name in visited:
            continue
        visited.add(name)
        pending.extend(edges.get(name, []))
    return visited


def select_components(manifest: dict, catalog: dict) -> dict:
    """Interpret the Architect's reserved module declarations as component choices."""
    modules = {entry["name"]: entry for entry in manifest["modules"]}
    entries = {entry["module"]: entry for entry in catalog["components"]}
    edges = {name: entry["dependencies"] for name, entry in modules.items()}
    linked = reachable(manifest["top"], edges)
    selected = sorted(name for name in modules if name.startswith("cp_"))
    if manifest["top"] in selected:
        raise AgentRuntimeError("The design top must be a generated adapter around any comp_pipe components")
    for name in selected:
        if name not in entries:
            raise AgentRuntimeError(f"{name} is not in the comp_pipe catalog")
        if name not in linked:
            raise AgentRuntimeError(f"Selected comp_pipe {name} is unreachable from the design top")
        declaration = modules[name]
        entry = entries[name]
        if entry["path"] != f"{SOURCE_DIRECTORY}/{name}.sv":
            raise AgentRuntimeError(f"Invalid comp_pipe source path: {entry['path']!r}")
        if set(declaration["dependencies"]) != set(entry["requires"]):
            raise AgentRuntimeError(f"Declare catalog dependencies {entry['requires']} for {name}")
        ports = {p["name"]: (p["direction"], p["signed"]) for p in declaration["ports"]}
        expected = {p["name"]: (p["direction"], p["signed"]) for p in entry["ports"]}
        if ports != expected:
            raise AgentRuntimeError(f"Copy the exact catalog port names, directions and signedness for {name}")
        parameters = set(declaration["parameters"])
        public = set(entry["parameters"])
        local = set(entry.get("local_width_symbols", []))
        if public - parameters or parameters - public - local:
            raise AgentRuntimeError(
                f"Use exact catalog parameter names for {name}: "
                f"missing={sorted(public - parameters)}, extra={sorted(parameters - public - local)}"
            )
    return {"catalog_sha256": catalog["catalog_sha256"], "components": [entries[name] for name in selected]}


def save_selection(directory: Path, selection: dict, sources: dict[str, bytes]) -> None:
    for entry in selection["components"]:
        path = directory / entry["path"]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(sources[entry["module"]])
    (directory / SELECTION_FILE).write_text(json.dumps(selection, indent=2) + "\n", encoding="utf-8")


def load_selection(directory: Path, manifest: dict) -> tuple[dict | None, dict[str, str]]:
    receipt = directory / SELECTION_FILE
    if not receipt.is_file():
        return None, {}
    selection = json.loads(receipt.read_text(encoding="utf-8"))
    if select_components(manifest, selection) != selection:
        raise AgentRuntimeError("Frozen comp_pipe selection disagrees with the architecture manifest")
    contents = {}
    for entry in selection["components"]:
        raw = (directory / entry["path"]).read_bytes()
        if digest(raw) != entry["sha256"]:
            raise AgentRuntimeError(f"Frozen comp_pipe source changed: {entry['path']}")
        contents[entry["path"]] = raw.decode("utf-8")
    return selection, contents


def sources_from_context(context: dict) -> dict[str, str]:
    selection = context.get("comp_pipe_selection")
    sources = context.get("_comp_pipe_sources", {})
    if selection is None:
        if sources:
            raise AgentRuntimeError("comp_pipe source supplied without frozen selection")
        return {}
    frozen = context["frozen_architecture"]["module_manifest"]
    if select_components(frozen, selection) != selection:
        raise AgentRuntimeError("RTL context changed the frozen comp_pipe selection")
    expected = {entry["path"]: entry["sha256"] for entry in selection["components"]}
    if expected != {path: digest(text.encode("utf-8")) for path, text in sources.items()}:
        raise AgentRuntimeError("RTL context comp_pipe source hashes disagree with frozen selection")
    return sources


def _instances(body: str, module: str):
    """Read ANSI instance headers, including nested expressions in #(...) overrides."""
    for match in re.finditer(r"\b" + re.escape(module) + r"\b\s*", body):
        tail = body[match.end():]
        overrides = ""
        if tail.startswith("#"):
            tail = tail[1:].lstrip()
            if not tail.startswith("("):
                continue
            depth = 0
            for index, char in enumerate(tail):
                if char == "(":
                    depth += 1
                elif char == ")":
                    depth -= 1
                    if depth == 0:
                        overrides = " ".join(tail[1:index].split())
                        tail = tail[index + 1:].lstrip()
                        break
        declared = re.match(r"(" + IDENTIFIER + r")\s*(?:\[[^\]]*\]\s*)?\(", tail)
        if declared:
            yield declared[1], overrides


def validate_instances(files: dict[str, str], manifest: dict, selection: dict) -> None:
    """Check declarations and reachable source instances before committing a candidate.

    Elaboration and functional verification are still required to establish that
    generate conditions and port bindings implement the intended architecture.
    """
    chosen = {entry["module"] for entry in selection["components"]}
    if not chosen:
        return
    text = {}
    for path, source in files.items():
        stripped = SV_COMMENTS.sub("", source)
        matches = list(MODULE_DECLARATION.finditer(stripped))
        if len(matches) != 1 or matches[0][1] in text:
            raise AgentRuntimeError(f"Expected one distinct module in assembled RTL file {path}")
        text[matches[0][1]] = stripped[matches[0].end():]
    modules = {entry["name"]: entry for entry in manifest["modules"]}
    if text.keys() != modules.keys():
        raise AgentRuntimeError("Assembled comp_pipe RTL differs from the frozen module manifest")
    edges = {
        name: [child for child in entry["dependencies"] if next(_instances(text[name], child), None)]
        for name, entry in modules.items()
    }
    missing = chosen - reachable(manifest["top"], edges)
    if missing:
        raise AgentRuntimeError(f"Instantiate selected comp_pipe modules from reachable declared parents: {sorted(missing)}")


def elaborate_selection(
    rtl_dir: Path, manifest: dict, selection: dict, *, verilator: str = "verilator", timeout: int = 180,
) -> list[str]:
    """Verify immutable source bytes and selected instances after generate elaboration."""
    chosen = {entry["module"] for entry in selection["components"]}
    if not chosen:
        return []
    for entry in selection["components"]:
        if digest((rtl_dir / entry["path"]).read_bytes()) != entry["sha256"]:
            raise AgentRuntimeError(f"Assembled comp_pipe source changed: {entry['path']}")
    direct = {child for entry in manifest["modules"] if entry["name"] not in chosen
              for child in entry["dependencies"] if child in chosen}
    with tempfile.TemporaryDirectory(prefix="comp-pipe-elab-") as scratch:
        tree_path = Path(scratch) / "tree.json"
        command = [
            verilator, "--json-only", "--sv", "-Wno-fatal", "--top-module", manifest["top"],
            "--json-only-output", str(tree_path), "--json-only-meta-output", str(Path(scratch) / "meta.json"),
            *[str(path.resolve()) for path in sorted(rtl_dir.rglob("*.sv"))],
        ]
        result = subprocess.run(command, cwd=scratch, capture_output=True, text=True, timeout=timeout)
        if result.returncode:
            raise AgentRuntimeError(f"comp_pipe elaboration failed: {result.stderr}")
        tree = json.loads(tree_path.read_text(encoding="utf-8"))
    modules = {node["addr"]: node for node in tree["modulesp"] if node["type"] == "MODULE"}

    def cell_links(value):
        if isinstance(value, list):
            for item in value:
                yield from cell_links(item)
        elif isinstance(value, dict):
            if value.get("type") == "CELL":
                yield value["modp"]
            else:
                yield from cell_links(list(value.values()))

    top = [key for key, module in modules.items() if module.get("origName") == manifest["top"]
           and module.get("level") == 1]
    if len(top) != 1:
        raise AgentRuntimeError("Could not identify the design top in the elaborated comp_pipe hierarchy")
    links = {key: list(cell_links(node)) for key, node in modules.items()}
    instantiated = {modules[key]["origName"] for key in reachable(top[0], links)}
    if direct - instantiated:
        raise AgentRuntimeError(f"Selected comp_pipe modules missing after elaboration: {sorted(direct - instantiated)}")
    return sorted(chosen & instantiated)


def main() -> None:
    import argparse

    parser = argparse.ArgumentParser(description="Check selected comp_pipe instances in assembled RTL")
    parser.add_argument("--architecture-dir", required=True, type=Path)
    parser.add_argument("--rtl-dir", required=True, type=Path)
    parser.add_argument("--verilator", default="verilator")
    args = parser.parse_args()
    manifest = json.loads((args.architecture_dir / "module_manifest.json").read_text(encoding="utf-8"))
    selection, _ = load_selection(args.architecture_dir, manifest)
    if selection is None:
        raise AgentRuntimeError("Architecture has no comp_pipe selection receipt")
    modules = elaborate_selection(args.rtl_dir, manifest, selection, verilator=args.verilator)
    print(json.dumps({"elaborated_comp_pipe_modules": modules}))


if __name__ == "__main__":
    main()
