#!/usr/bin/env python3
"""Create and run the Unexos install smoke workflow via FloMorphic MCP."""

from __future__ import annotations

import json
import sys
import time
import urllib.error
import urllib.request

MCP_URL = "http://localhost:8026/mcp"
CONTEXT_ID = "ctx_unexos_install_smoke_v012"
WORKFLOW_TITLE = "Unexos install smoke (v0.1.2)"


def mcp_call(tool: str, arguments: dict | None = None, req_id: int = 1) -> dict:
    arguments = arguments or {}
    payload = {
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "tools/call",
        "params": {"name": tool, "arguments": arguments},
    }
    req = urllib.request.Request(
        MCP_URL,
        data=json.dumps(payload).encode(),
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        body = json.loads(resp.read())
    if body.get("error"):
        raise RuntimeError(f"MCP error: {body['error']}")
    result = body.get("result", {})
    content = result.get("content") or []
    if not content:
        return result
    text = content[0].get("text", "")
    if result.get("isError"):
        raise RuntimeError(f"{tool} failed: {text}")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return {"raw": text}


def patch_document() -> dict:
    return {
        "title": WORKFLOW_TITLE,
        "plugins": [
            {
                "name": "unexos",
                "actions": [
                    "db.terminology.list",
                    "db.entities.upsert",
                    "graph.relation.upsert",
                    "graph.relation.remove",
                ],
            }
        ],
        "nodes": [
            {"ref": "start", "kind": "startNode", "title": "Start"},
            {
                "ref": "list_vocab",
                "kind": "plugin",
                "title": "List vocabulary roots",
                "key": "vocab",
                "data": {
                    "action": "db.terminology.list",
                    "body": {"parent": ".", "locale": "en", "limit": "50"},
                },
            },
            {
                "ref": "entity_a",
                "kind": "plugin",
                "title": "Upsert smoke entity A",
                "key": "entityA",
                "data": {
                    "action": "db.entities.upsert",
                    "body": {
                        "entity_key": "smoke.install.entity-a",
                        "type_term": "entity-type.system",
                        "name": "Unexos smoke entity A",
                        "code": "SMOKE-A",
                        "status": "knowledge-status.active",
                    },
                },
            },
            {
                "ref": "entity_b",
                "kind": "plugin",
                "title": "Upsert smoke entity B",
                "key": "entityB",
                "data": {
                    "action": "db.entities.upsert",
                    "body": {
                        "entity_key": "smoke.install.entity-b",
                        "type_term": "entity-type.system",
                        "name": "Unexos smoke entity B",
                        "code": "SMOKE-B",
                        "status": "knowledge-status.active",
                    },
                },
            },
            {
                "ref": "graph_edge",
                "kind": "plugin",
                "title": "Arango relation smoke",
                "key": "graph",
                "data": {
                    "action": "graph.relation.upsert",
                    "body": {
                        "fromEntityKey": "smoke.install.entity-a",
                        "toEntityKey": "smoke.install.entity-b",
                        "typeTerm": "relationship-type.depends-on",
                        "processKey": "unexos-install-smoke",
                        "confidence": "1",
                    },
                },
            },
        ],
        "edges": [
            {"from": "start", "to": "list_vocab"},
            {"from": "list_vocab", "to": "entity_a"},
            {"from": "entity_a", "to": "entity_b"},
            {"from": "entity_b", "to": "graph_edge"},
        ],
    }


def wait_process(index_id: int, timeout_sec: int = 120) -> dict:
    deadline = time.time() + timeout_sec
    while time.time() < deadline:
        proc = mcp_call("flo_get_process", {"indexId": index_id}, req_id=index_id + 100)
        status = (proc.get("status") or "").lower()
        if status in ("finished", "failed", "stopped"):
            return proc
        time.sleep(1.5)
    raise TimeoutError(f"process {index_id} did not finish within {timeout_sec}s")


def main() -> int:
    try:
        urllib.request.urlopen(
            urllib.request.Request(
                MCP_URL,
                data=json.dumps(
                    {
                        "jsonrpc": "2.0",
                        "id": 0,
                        "method": "initialize",
                        "params": {
                            "protocolVersion": "2024-11-05",
                            "capabilities": {},
                            "clientInfo": {"name": "unexos-smoke", "version": "1"},
                        },
                    }
                ).encode(),
                headers={
                    "Content-Type": "application/json",
                    "Accept": "application/json, text/event-stream",
                },
                method="POST",
            ),
            timeout=15,
        )
    except urllib.error.URLError as e:
        print(f"Cannot reach FloMorphic MCP at {MCP_URL}: {e}", file=sys.stderr)
        return 1

    doc = patch_document()
    print("Planning smoke workflow patch…")
    plan = mcp_call("flo_plan_patch", {"nodes": doc["nodes"], "edges": doc["edges"]}, 2)
    problems = plan.get("problems") or []
    if problems:
        print("Plan problems:", json.dumps(problems, indent=2))
        return 1
    missing = plan.get("missingActions") or []
    if missing:
        print("Missing plugin actions:", json.dumps(missing, indent=2))
        return 1

    print("Applying workflow…")
    applied = mcp_call(
        "flo_apply_patch",
        {
            "title": WORKFLOW_TITLE,
            "nodes": doc["nodes"],
            "edges": doc["edges"],
        },
        3,
    )
    flow = applied.get("workflow") or applied.get("flow") or {}
    flow_id = flow.get("id") or applied.get("id")
    if not flow_id:
        print("Apply response:", json.dumps(applied, indent=2)[:4000])
        print("Could not read workflow id from apply response", file=sys.stderr)
        return 1
    print(f"Workflow id: {flow_id}")

    mcp_call(
        "flo_upsert_context",
        {
            "id": CONTEXT_ID,
            "document": {"smoke": "unexos-v0.1.2", "startedAt": int(time.time() * 1000)},
        },
        4,
    )

    print("Starting process…")
    started = mcp_call(
        "flo_start_process",
        {
            "flowId": flow_id,
            "contextId": CONTEXT_ID,
            "meta": {"purpose": "unexos-install-smoke"},
        },
        6,
    )
    index_id = started.get("indexId") or started.get("process", {}).get("indexId")
    if index_id is None:
        print("Start response:", json.dumps(started, indent=2))
        print("Could not read process indexId", file=sys.stderr)
        return 1
    print(f"Process indexId: {index_id}")

    proc = wait_process(int(index_id))
    print("Final status:", proc.get("status"))
    if proc.get("error"):
        print("Error:", proc.get("error"))
    ctx = mcp_call("flo_get_context", {"id": CONTEXT_ID}, 7)
    raw_doc = ctx.get("document") or ctx.get("context") or ctx
    if isinstance(raw_doc, str):
        doc_out = json.loads(raw_doc)
    else:
        doc_out = raw_doc
    print("Context keys:", sorted(doc_out.keys()) if isinstance(doc_out, dict) else type(doc_out))
    if isinstance(doc_out, dict):
        for key in ("vocab", "entityA", "entityB", "graph", "smoke"):
            if key in doc_out:
                snippet = json.dumps(doc_out[key], indent=2)
                print(f"--- {key} ---\n{snippet[:2500]}")

    ok = (proc.get("status") or "").lower() == "finished"
    return 0 if ok else 2


if __name__ == "__main__":
    raise SystemExit(main())