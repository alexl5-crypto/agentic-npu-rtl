"""Independent contract review; no RTL or testbench is placed in this prompt."""
import json
from .base import APIAgent, AgentConfig, AgentRuntimeError, SCHEMA_ROOT


class ContractReviewerAgent(APIAgent):
    def __init__(self, *, model=None, api_mode=None):
        defaults = AgentConfig(name="contract_reviewer", role_skill="contract-reviewer")
        super().__init__(AgentConfig(name=defaults.name, role_skill=defaults.role_skill,
                         model=model or defaults.model, api_mode=api_mode or defaults.api_mode))

    def review(self, context, *, run_id):
        # Explicit allowlist: callers cannot accidentally attach downstream code.
        envelope = {key: context[key] for key in ("user_request", "frozen_architecture")}
        for key in ("previous_contract_review", "architect_revision_patch", "comp_pipe_selection"):
            if context.get(key) is not None:
                envelope[key] = context[key]
        instructions = (
            "Review this architecture contract. Dimensions tagged range_kind=index have an "
            "EXCLUSIVE maximum derived from the count parameter: [0, count). Its numeric value "
            "describes the default build; bound_parameter is the symbolic upper bound. For a "
            "different compile-time count, derive the bounds again before checking its indices. "
            "Untagged legacy "
            "bounds remain inclusive parameter-value domains. For atomic ready/valid transactions, "
            "several payload objects can share one channel and one physical handshake pair. "
            "Check any explicit user port list against both signal and module-port lists. "
            "Name extra signals explicitly in findings when requesting their removal.\n"
        )
        if context.get("comp_pipe_selection") is not None:
            instructions += (
                "For prebuilt comp_pipe modules, check that the reviewed architecture uses their exact "
                "catalog interfaces and that adapters meet workload rate, latency, reset, ordering, "
                "and backpressure. In particular an unstalled producer needs reserved space for in-flight results.\n"
                "Catalog parameter values are SystemVerilog definition defaults. Use the design's parent "
                "instance bindings and the supplied trusted dependency_bindings when checking effective capacity "
                "and widths. An overridden default is normal.\n"
            )
        result = self.run_structured(task=instructions + json.dumps(envelope),
                   schema_path=SCHEMA_ROOT / "contract_review.schema.json",
                   log_name=f"contract-review-{run_id}.json")
        self.validate_result(result)
        return result

    @staticmethod
    def validate_result(result):
        if result.get("status") not in {"APPROVED", "REVISION_REQUIRED"}:
            raise AgentRuntimeError("Unknown contract review status")
        if bool(result.get("findings")) != (result["status"] == "REVISION_REQUIRED"):
            raise AgentRuntimeError("Contract review approval and findings disagree")
