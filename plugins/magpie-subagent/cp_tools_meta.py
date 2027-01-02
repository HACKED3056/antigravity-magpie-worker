"""Constants and MCP tool schemas for the Magpie subagent bridge."""

from __future__ import annotations

SERVER_NAME = "magpie-subagent-bridge"
SERVER_VERSION = "1.5.0"

MCP_TOOLS: list[dict] = [
    {
        "name": "magpie_list_models",
        "description": "List available models, optionally filtered by a search query.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "Substring filter on model name."},
                "refresh": {"type": "boolean", "description": "Bypass the model cache."},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "magpie_tier",
        "description": "Read or modify tier assignments and concurrency limits.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "action": {"type": "string", "enum": ["get", "set", "clear"], "default": "get"},
                "tier": {"type": "string", "description": "Tier name, e.g. fast/standard/deep."},
                "model": {"type": "string", "description": "Model id to bind to the tier."},
                "tiers": {"type": "object", "description": "Full or partial map of tier bindings."},
                "max_concurrent": {"type": "integer", "minimum": 1, "maximum": 10},
                "default_backend": {"type": "string", "enum": ["builtin", "opencode"]},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "magpie_ledger",
        "description": "Inspect the delegation ledger of past and running external window tasks.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "limit": {"type": "integer", "minimum": 1, "description": "Max entries to return."},
                "status_filter": {"type": "string", "description": "running|done|error|interrupted"},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "magpie_ask",
        "description": "Ask a single question to a Magpie-routed model and return its answer.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "prompt": {"type": "string", "description": "Question or instruction."},
                "tier": {"type": "string"},
                "model": {"type": "string"},
                "system": {"type": "string"},
                "temperature": {"type": "number", "minimum": 0, "maximum": 2},
            },
            "required": ["prompt"],
            "additionalProperties": False,
        },
    },
    {
        "name": "magpie_launch_window",
        "description": (
            "DEFAULT preferred delegation tool: writes a structured task brief (.task.md) "
            "with execution contract header and 5-section .report.md acceptance contract, "
            "opens a visible interactive Windows Terminal window running opencode or claude "
            "with the prompt auto-injected so the user can watch live TUI progress and steer "
            "at any time, and writes completion status to .done.json for automatic ledger reconciliation."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Full task specification, file scope, and acceptance criteria."},
                "workspace": {"type": "string", "description": "Absolute workspace path."},
                "cli": {"type": "string", "enum": ["opencode", "claude"], "default": "opencode", "description": "External interactive CLI to launch (default: opencode)."},
                "tier": {"type": "string", "description": "Optional tier (deep/standard/fast) to resolve model from tiers.json."},
                "model": {"type": "string", "description": "Optional explicit model id (e.g. opencode-go/deepseek-v4.1-flash)."},
                "effort": {"type": "string", "enum": ["minimal", "low", "medium", "high", "max"], "description": "Reasoning effort (passed as --effort to claude [cli-flag]; annotated for opencode [prompt-only])."},
                "title": {"type": "string", "description": "Optional Windows Terminal tab title."},
                "agent": {"type": "string", "description": "Optional agent name passed as --agent to opencode (e.g. oh-my-openagent agent)."},
                "write_scopes": {"type": "array", "items": {"type": "string"}, "description": "Allowed file or directory prefixes this window may modify (used for overlap warning and contract)."},
                "lane_id": {"type": "string", "description": "Optional parallel lane identifier."},
                "depends_on": {"type": "array", "items": {"type": "string"}, "description": "Optional list of upstream task_ids or lane_ids this task depends on."},
                "allow_subdispatch": {"type": "boolean", "description": "Explicitly allow or forbid L2 sub-dispatch inside the external window (e.g. oh-my-openagent)."},
            },
            "required": ["task", "workspace"],
            "additionalProperties": False,
        },
    },
    {
        "name": "magpie_status",
        "description": "Check the status, .done.json reconciliation result, and .report.md tail of an external window task.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "job_id": {"type": "string", "description": "External window task identifier (task_id)."},
                "tail_lines": {"type": "integer", "minimum": 0, "description": "Report lines to include (default 40)."},
            },
            "required": ["job_id"],
            "additionalProperties": False,
        },
    },
]
