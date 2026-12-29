# Optional Reminders hierarchy companion for Codex on macOS

This source-only integration adds a Codex skill and a local stdio MCP planner.
It leaves the shipped 15-tool plugin, its signing requirements and Native
capability checks unchanged. The MCP companion itself has no access to the
Reminders store and performs no UI actions. It accepts a client-observed
outline of IDs, levels and child counts. Accuracy depends on correct observation
and mapping by the client. A match does not establish server-side sync.

## Install from a reviewed checkout

Requires Codex with Computer Use for Mac, the installed Apple Reminders Core
plugin, and Python 3.9 or later. Run from the repository root with a free
skill directory and server name. Start a fresh Codex conversation afterwards.

```sh
set -e
dest="${CODEX_HOME:-$HOME/.codex}/skills/reminders-hierarchy"
test ! -e "$dest"
mkdir -p "$(dirname "$dest")"
cp -R integrations/reminders-hierarchy "$dest"
codex mcp add reminders-hierarchy -- "$(command -v python3)" -I -B "$dest/scripts/hierarchy.py"
```

Ask Codex to use `$reminders-hierarchy` to show the direct children of an
expanded reminder. For a write, ask it to indent an adjacent standalone leaf
under the preceding root or to outdent the last child. A new subtask requires
two steps (Core creation and visible indentation). An interrupted creation can
leave a standalone task. Inspect its ID before continuing.

Use a complete, manually ordered, unsectioned list of at most 100 unique
incomplete titles. Deeper trees, cross-list moves, arbitrary drag-and-drop,
duplicate names, and unattended operation are outside the supported scope.
There is no atomic lock between Core reads and the UI. Do not edit the list
concurrently. The client must stop on conflicting evidence. The planner
rejects invalid counts, cycles, unknown parents and unrelated tree changes,
but cannot detect an omitted root or an inaccurate initial observation alone.

## Verification

Run `python3 -m unittest discover -s tests -p test_reminders_hierarchy.py`
for synthetic stdio tests. On a Russian-language Mac (macOS 27.2.1), a local
trial used two unique disposable reminders in an empty incomplete view.
The client observed the rows, planned indentation, invoked the row action,
observed one direct child, checked the relationship and reversed it. Fresh
Core reads retained both identities, list, notes, priority, completion and
empty schedule. Both temporary reminders were removed and the list checked.
A second trial verified two sibling subtasks under one parent and cleaned
up all three fixtures. The initial observation could precede UI refresh. Refresh the
observation without repeating the action. No other device was checked.

## Remove

Run `codex mcp remove reminders-hierarchy` and move the installed
`reminders-hierarchy` skill directory out of the skills directory. The base
plugin and any existing parent-child relationships remain intact.
