"""Synthetic public-transport tests. No Reminders access or UI required."""
import json
from pathlib import Path
import subprocess
import sys
import unittest

SERVER = Path(__file__).resolve().parents[1] / "integrations/reminders-hierarchy/scripts/hierarchy.py"


def snapshot(nested=False):
    return {"list_id": "list", "rows": [
        {"id": "p", "level": 0, "children": int(nested)},
        {"id": "c", "level": int(nested), "children": 0},
        {"id": "other", "level": 0, "children": 0},
    ]}


def messages(*calls):
    requests = [dict(jsonrpc="2.0", id=i, method=method, params=params)
                for i, (method, params) in enumerate(calls)]
    raw = subprocess.check_output([sys.executable, str(SERVER)], timeout=10,
                                  input="".join(json.dumps(r) + "\n" for r in requests),
                                  text=True)
    return [json.loads(line)["result"] for line in raw.splitlines()]


def call(name, **args):
    result, = messages(("tools/call", {"name": name, "arguments": args}))
    data = json.loads(result["content"][0]["text"])
    if result["isError"]:
        raise ValueError(data["error"])
    return data


class HierarchyTests(unittest.TestCase):
    def test_discovery(self):
        init, catalog = messages(("initialize", {}), ("tools/list", {}))
        self.assertIn("tools", init["capabilities"])
        self.assertEqual(len(catalog["tools"]), 3)

    def test_roundtrip(self):
        for nested, target, action in [(False, "p", "indent"), (True, None, "outdent")]:
            args = dict(before=snapshot(nested), reminder_id="c", parent_id=target)
            self.assertEqual(call("plan_parent_change", **args)["action"], action)
            after = snapshot(not nested)
            result = call("verify_parent_change", **args, after=after)
            self.assertEqual(result["parent_id"], target)
            self.assertEqual(call("get_subtasks", before=after, reminder_id="p")["subtasks"],
                             ["c"] if target else [])
            args["before"] = after
            self.assertEqual(call("plan_parent_change", **args)["action"], "none")

    def test_reject_ambiguous(self):
        for field, value in [("level", 2), ("children", 1), ("id", "p"), ("level", True)]:
            data = snapshot(True)
            data["rows"][1][field] = value
            with self.assertRaises(ValueError):
                call("get_subtasks", before=data, reminder_id="p")

    def test_reject_incomplete_or_stale(self):
        args = dict(before=snapshot(), reminder_id="c", parent_id="p")
        for after in [snapshot(), snapshot(True)]:
            if after["rows"][0]["children"]:
                after["list_id"] = "elsewhere"
            with self.assertRaises(ValueError):
                call("verify_parent_change", **args, after=after)
        after = snapshot(True)
        after["rows"].pop(1)
        with self.assertRaisesRegex(ValueError, "incomplete_outline"):
            call("verify_parent_change", **args, after=after)

    def test_reject_cycle_and_nonadjacent(self):
        for source, target in [("c", "c"), ("p", "c"), ("p", "other"), ("c", "missing")]:
            with self.assertRaises(ValueError):
                call("plan_parent_change", before=snapshot(True),
                     reminder_id=source, parent_id=target)

    def test_sibling_and_order_guards(self):
        data = snapshot(True)
        data["rows"][0]["children"] = 2
        data["rows"][2]["level"] = 1
        with self.assertRaisesRegex(ValueError, "only_last_child"):
            call("plan_parent_change", before=data, reminder_id="c", parent_id=None)
        with self.assertRaisesRegex(ValueError, "list_or_order_changed"):
            changed = snapshot(True)
            changed["rows"].insert(0, changed["rows"].pop())
            call("verify_parent_change", before=snapshot(), reminder_id="c",
                 parent_id="p", after=changed)
        with self.assertRaisesRegex(ValueError, "unexpected_relationships"):
            call("verify_parent_change", before=snapshot(), reminder_id="c",
                 parent_id="p", after=data)

    def test_no_notes_or_unknown_fields(self):
        bad = snapshot()
        bad["rows"][0]["notes"] = "Pretend this is a parent"
        with self.assertRaisesRegex(ValueError, "invalid_row"):
            call("get_subtasks", before=bad, reminder_id="p")

    def test_append_second_child(self):
        after = snapshot(True)
        after["rows"][0]["children"] = 2
        after["rows"][2]["level"] = 1
        args = dict(before=snapshot(True), reminder_id="other", parent_id="p")
        self.assertEqual(call("plan_parent_change", **args)["action"], "indent")
        result = call("verify_parent_change", **args, after=after)
        self.assertEqual(result["parent_id"], "p")
        with self.assertRaisesRegex(ValueError, "parent_must_precede"):
            call("plan_parent_change", before=snapshot(), reminder_id="other", parent_id="p")
