"""Local MCP companion for observed, single-level Reminders outlines.

The client owns Core reads and visible UI actions. No titles or notes cross
this interface. A plan alone is never evidence of a write.
"""
import json
import sys


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def identifier(value):
    require(type(value) is str and 0 < len(value) <= 256 and
            value == value.strip(), "invalid_id")
    return value


def outline(snapshot):
    require(type(snapshot) is dict and set(snapshot) == {"list_id", "rows"},
            "invalid_snapshot")
    identifier(snapshot["list_id"])
    rows = snapshot["rows"]
    require(type(rows) is list and 1 <= len(rows) <= 100, "invalid_size")
    parents, counts = {}, {}
    root = None
    for row in rows:
        require(type(row) is dict and set(row) == {"id", "level", "children"},
                "invalid_row")
        key = identifier(row["id"])
        require(key not in parents, "duplicate_id")
        level, size = row["level"], row["children"]
        require(type(level) is int and level in (0, 1), "unsupported_depth")
        require(type(size) is int and 0 <= size < 100, "invalid_count")
        if level == 0:
            root = key
            counts[key] = size
            parents[key] = None
        else:
            require(root is not None and size == 0, "orphan_or_nested")
            counts[root] -= 1
            parents[key] = root
    require(not any(counts.values()), "incomplete_outline")
    return parents


def project(parents, key):
    require(key in parents, "unknown_id")
    children = [k for k, p in parents.items() if p == key]
    return dict(reminder_id=key, parent_id=parents[key],
                subtask_count=len(children), subtasks=children)


def evaluate(name, args):
    require(name in TOOLS and type(args) is dict and
            set(args) == set(TOOLS[name][1]), "invalid_arguments")
    before = args["before"]
    parents = outline(before)
    key = identifier(args["reminder_id"])
    current = project(parents, key)
    if name == "get_subtasks":
        return current
    target = args["parent_id"]
    if target is not None:
        identifier(target)
        require(target in parents and target != key, "invalid_parent")
        require(parents[target] is None, "nested_parent")
    if target == parents[key]:
        require(name == "plan_parent_change", "no_change_to_verify")
        return {"action": "none", **current}
    require(not current["subtasks"], "would_move_children")
    order = list(parents)
    pos = order.index(key)
    if target is not None:
        require(parents[key] is None, "outdent_first")
        require(pos > 0, "parent_must_precede")
        previous = order[pos - 1]
        require((parents[previous] or previous) == target, "parent_must_precede")
        action = "indent"
    else:
        require(pos + 1 == len(order) or parents[order[pos + 1]] is None,
                "only_last_child")
        action = "outdent"
    if name == "plan_parent_change":
        return dict(action=action, reminder_id=key, parent_id=target,
                    status="plan_only")
    after = args["after"]
    result = outline(after)
    require(before["list_id"] == after["list_id"] and list(result) == order,
            "list_or_order_changed")
    parents[key] = target
    require(result == parents, "unexpected_relationships")
    return {"status": "observed_match", **project(result, key)}


ID = {"type": "string", "minLength": 1, "maxLength": 256}


def record(fields):
    return {"type": "object", "properties": fields, "required": list(fields),
            "additionalProperties": False}


ROW = record({"id": ID, "level": {"type": "integer", "enum": [0, 1]},
              "children": {"type": "integer", "minimum": 0, "maximum": 99}})
SNAP = record({"list_id": ID, "rows": {"type": "array", "items": ROW,
                                      "minItems": 1, "maxItems": 100}})
READ = {"before": SNAP, "reminder_id": ID}
CHANGE = {**READ, "parent_id": {"anyOf": [ID, {"type": "null"}]}}
TOOLS = {
    "get_subtasks": ("Resolve parent and direct children from a complete, expanded "
                     "Reminders outline matched to Core IDs. Use reminders-hierarchy.", READ),
    "plan_parent_change": ("Validate one visible indent or outdent (parent_id null). "
                           "Does not write. Use reminders-hierarchy.", CHANGE),
    "verify_parent_change": ("Compare two observed outlines after one UI action. "
                             "Check Core fields separately.", {**CHANGE, "after": SNAP}),
}


def dispatch(request):
    if not isinstance(request, dict) or request.get("jsonrpc") != "2.0":
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600,
                                                      "message": "Invalid Request"}}
    if "id" not in request:
        return None
    reply = {"jsonrpc": "2.0", "id": request["id"]}
    method = request.get("method")
    params = request.get("params", {})
    if not isinstance(params, dict):
        return {**reply, "error": {"code": -32602, "message": "Invalid params"}}
    if method == "initialize":
        version = params.get("protocolVersion")
        if version not in ("2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"):
            version = "2025-06-18"
        result = {"protocolVersion": version, "capabilities": {"tools": {}},
                  "serverInfo": {"name": "reminders-hierarchy", "version": "0.1.0"}}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": [{"name": n, "description": d, "inputSchema": record(f),
                             "annotations": {"readOnlyHint": True}}
                            for n, (d, f) in TOOLS.items()]}
    elif method == "tools/call":
        try:
            name = params.get("name")
            require(isinstance(name, str), "invalid_tool")
            data = evaluate(name, params.get("arguments"))
            error = False
        except ValueError as exc:
            data, error = {"error": str(exc)}, True
        result = {"content": [{"type": "text", "text": json.dumps(data)}],
                  "isError": error}
    else:
        return {**reply, "error": {"code": -32601, "message": "Method not found"}}
    return {**reply, "result": result}


if __name__ == "__main__":
    for line in sys.stdin.buffer:
        try:
            response = dispatch(json.loads(line))
        except (ValueError, RecursionError):
            response = {"jsonrpc": "2.0", "id": None,
                        "error": {"code": -32700, "message": "Parse error"}}
        if response is not None:
            print(json.dumps(response), flush=True)
