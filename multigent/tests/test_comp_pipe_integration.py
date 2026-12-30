import copy
import json
import shutil

import pytest

from multigent.agents.architect import ContractValidationError
from multigent.agents.base import AgentRuntimeError
from multigent.agents.rtl_generator import RTLGeneratorAgent
from multigent.comp_pipe.integration import SELECTION_FILE, elaborate_selection, load_selection, read_catalog, select_components
from multigent.intake.request_builder import build_rtl_context
from multigent.tests.test_architect import FakeArchitectAgent
from multigent.tests.test_rtl_generator import generated_result


PIPE = b"""module cp_filter #(parameter int WIDTH = 1)(input logic clk);
logic toggle;
always_ff @(posedge clk) toggle <= ~toggle;
endmodule
"""


@pytest.fixture
def catalog(tmp_path):
    (tmp_path / "cp_filter.sv").write_bytes(PIPE)
    path = tmp_path / "catalog.json"
    path.write_text(json.dumps({"components": [{
        "module": "cp_filter", "source": "cp_filter.sv",
        "description": "Toggle clock fixture",
        "parameters": {"WIDTH": "1"},
        "ports": [
            {"name": "clk", "direction": "input", "width": "1", "signed": False, "semantics": "clock"},
        ],
    }]}))
    return path


class SelectingArchitect(FakeArchitectAgent):
    def run_structured(self, *, task, **kwargs):
        assert "PREBUILT COMPUTE PIPELINES" in task
        assert "Toggle clock fixture" in task
        result = super().run_structured()
        result["module_manifest"]["modules"][0]["dependencies"] = ["cp_filter"]
        result["module_manifest"]["modules"][1]["name"] = "cp_filter"
        result["module_manifest"]["modules"][1]["parameters"] = ["WIDTH"]
        return result


class GeneratingAdapter(RTLGeneratorAgent):
    enabled = True

    def run_structured(self, *, task, **kwargs):
        assert "Runtime materializes" in task
        assert "always_ff @(posedge clk) toggle" not in task
        result = generated_result()
        instance = "cp_filter u(.clk(clk));" if self.enabled else "if (0) begin : disabled cp_filter u(.clk(clk)); end"
        result["files"] = [dict(
            result["files"][0],
            content=f"module filter_top(input logic clk, rst);\n{instance}\nendmodule\n",
        )]
        result["changed_modules"] = ["filter_top"]
        return result


def assemble(tmp_path, catalog, *, enabled=True):
    target = tmp_path / "architecture"
    request = "Design the test filter."
    result = SelectingArchitect().run(request, output_dir=target, comp_pipe_catalog=catalog)
    ctx = build_rtl_context(user_request=request, architecture_dir=target)
    agent = GeneratingAdapter()
    agent.enabled = enabled
    rtl_dir = tmp_path / "rtl"
    agent.run(ctx, output_dir=rtl_dir)
    return result["module_manifest"], ctx, rtl_dir


def test_materializes_exact_source_only_after_adapter_is_generated(tmp_path, catalog):
    manifest, context, rtl = assemble(tmp_path, catalog)
    selection, sources = load_selection(tmp_path / "architecture", manifest)
    assert selection == context["comp_pipe_selection"]
    assert (rtl / "comp_pipe/cp_filter.sv").read_bytes() == PIPE
    assert set(sources) == {"comp_pipe/cp_filter.sv"}
    deployed = tmp_path / "architecture/comp_pipe/cp_filter.sv"
    deployed.write_bytes(PIPE + b"// changed")
    with pytest.raises(AgentRuntimeError, match="Frozen comp_pipe source changed"):
        build_rtl_context(user_request="fixture", architecture_dir=tmp_path / "architecture")


def test_generation_must_wire_selected_module_and_cannot_write_it(tmp_path, catalog):
    _, context, rtl = assemble(tmp_path, catalog)
    result = generated_result()
    result["files"] = [dict(result["files"][0], content="module filter_top(input logic clk, rst);\nlogic q; always_ff @(posedge clk) q<=rst;\nendmodule\n")]
    result["changed_modules"] = ["filter_top"]
    with pytest.raises(AgentRuntimeError, match="Instantiate selected comp_pipe"):
        RTLGeneratorAgent._validate_result(result=result, context=context, task_type="INITIAL_GENERATION", existing_rtl={})
    attacks = copy.deepcopy(result)
    attacks["task_type"] = "SYNTHESIS_REPAIR"
    attacks["changed_modules"] = ["cp_filter"]
    attacks["files"] = [{"path": "comp_pipe/cp_filter.sv", "module": "cp_filter", "content": PIPE.decode()}]
    with pytest.raises(AgentRuntimeError, match="attempted immutable comp_pipe"):
        RTLGeneratorAgent._validate_result(result=attacks, context=context, task_type="SYNTHESIS_REPAIR", existing_rtl={})
    (rtl / "comp_pipe/cp_filter.sv").write_bytes(PIPE + b"// changed")
    with pytest.raises(AgentRuntimeError, match="Existing RTL changed"):
        RTLGeneratorAgent().run(context, task_type="SYNTHESIS_REPAIR", feedback={}, output_dir=rtl)


def test_rejects_unreachable_architect_selection(tmp_path, catalog):
    class Unwired(SelectingArchitect):
        def run_structured(self, **kwargs):
            result = super().run_structured(**kwargs)
            result["module_manifest"]["modules"][0]["dependencies"] = []
            return result
    with pytest.raises(ContractValidationError, match="unreachable"):
        Unwired().run("Fixture", output_dir=tmp_path / "architecture", comp_pipe_catalog=catalog)


def test_library_parameter_is_scoped_to_its_own_module(tmp_path, catalog):
    class Leaking(SelectingArchitect):
        def run_structured(self, **kwargs):
            result = super().run_structured(**kwargs)
            result["module_manifest"]["modules"][0]["parameters"] = ["WIDTH"]
            return result
    with pytest.raises(ContractValidationError, match="filter_top references unknown parameter WIDTH"):
        Leaking().run("Fixture", output_dir=tmp_path / "architecture", comp_pipe_catalog=catalog)


def test_rejects_catalog_parameter_alias_at_prebuilt_boundary(tmp_path, catalog):
    class WrongAlias(SelectingArchitect):
        def run_structured(self, **kwargs):
            result = super().run_structured(**kwargs)
            result["module_manifest"]["modules"][1]["parameters"] = ["LOCAL_WIDTH"]
            return result
    with pytest.raises(ContractValidationError, match=r"missing=\['WIDTH'\], extra=\['LOCAL_WIDTH'\]"):
        WrongAlias().run("Fixture", output_dir=tmp_path / "architecture", comp_pipe_catalog=catalog)


def test_keeps_explicit_no_fit_without_materialization(tmp_path, catalog):
    target = tmp_path / "architecture"
    FakeArchitectAgent().run("Fixture with local datapath", output_dir=target, comp_pipe_catalog=catalog)
    context = build_rtl_context(user_request="Fixture with local datapath", architecture_dir=target)
    assert json.loads((target / SELECTION_FILE).read_text())["components"] == []
    assert context["_comp_pipe_sources"] == {}


@pytest.mark.skipif(not shutil.which("verilator"), reason="Verilator elaboration not installed")
@pytest.mark.parametrize("enabled", [True, False])
def test_elaboration_rejects_instances_in_disabled_generate_branch(tmp_path, catalog, enabled):
    manifest, context, rtl = assemble(tmp_path, catalog, enabled=enabled)
    if enabled:
        assert elaborate_selection(rtl, manifest, context["comp_pipe_selection"]) == ["cp_filter"]
    else:
        with pytest.raises(AgentRuntimeError, match="missing after elaboration"):
            elaborate_selection(rtl, manifest, context["comp_pipe_selection"])


@pytest.mark.skipif(not shutil.which("verilator"), reason="Verilator elaboration not installed")
def test_elaboration_allows_inactive_library_alternative_but_protects_source(tmp_path, catalog):
    root = catalog.parent
    fixture = json.loads(catalog.read_text())
    leaf = dict(fixture["components"][0], module="cp_alternative", source="cp_alternative.sv")
    fixture["components"][0]["requires"] = ["cp_alternative"]
    fixture["components"].append(leaf)
    catalog.write_text(json.dumps(fixture))
    (root / "cp_alternative.sv").write_bytes(PIPE.replace(b"cp_filter", b"cp_alternative"))
    (root / "cp_filter.sv").write_bytes(PIPE.replace(b"endmodule", b"""
if (WIDTH > 1) begin : alternative
    cp_alternative u(.clk(clk));
end
endmodule"""))
    catalog_data, sources = read_catalog(catalog)
    manifest = {"top": "top", "modules": [
        {"name": "top", "dependencies": ["cp_filter"]},
        {"name": "cp_filter", "dependencies": ["cp_alternative"], "parameters": ["WIDTH"], "ports": leaf["ports"]},
        {"name": "cp_alternative", "dependencies": [], "parameters": ["WIDTH"], "ports": leaf["ports"]},
    ]}
    selection = select_components(manifest, catalog_data)
    rtl = tmp_path / "rtl"
    (rtl / "comp_pipe").mkdir(parents=True)
    (rtl / "top.sv").write_text("module top(input logic clk); cp_filter u(.clk(clk)); endmodule\n")
    for entry in selection["components"]:
        (rtl / entry["path"]).write_bytes(sources[entry["module"]])
    assert elaborate_selection(rtl, manifest, selection) == ["cp_filter"]
    (rtl / "comp_pipe/cp_alternative.sv").write_bytes(b"modified")
    with pytest.raises(AgentRuntimeError, match="Assembled comp_pipe source changed"):
        elaborate_selection(rtl, manifest, selection)
