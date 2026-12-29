# ReminderKit hierarchy experiment

Source-only proposal for review. No shipped tool, signed binary, allowlist,
or user configuration changes. There is no live host in this branch.
The experiment cannot be enabled by an environment variable or MCP argument.

## Scope

- Resolve an exact native UUID through an injected store and matching model
  class. Reject a different identity, missing selector or fetch error.
- Read a reminder family, a list's parent group, or an account's groups.
  A nil result means unknown. A failed read never means zero children.
- Stage one child creation, attach or detach, group creation, list grouping
  or ungrouping. Only one hierarchy level is supported. Moving directly
  between parents is intentionally unsupported. Do not emulate it as two
  uncoordinated saves.
- Require fresh, consistent endpoints and the host's approval at both reads.
  Make at most one synchronous save attempt. Request CloudKit sync. Compare
  both directions, membership order and preserved field guards afterwards.
  Any ambiguous post-save result is verification_pending. Reconcile by
  reading, never replay the request. Local verification cannot prove sync.

## Test

Run from the repository root on macOS with Foundation and clang.

```sh
python3 -B -m unittest discover -s tests -p test_hierarchy_experiment.py
```

The test compiles only Hierarchy.m and Synthetic.m. It exercises a fake
store, including rejected identities, access denial, stale revisions, changed
fields, incomplete read-back and failed saves. It never loads ReminderKit.
The separate manual metadata probe has no store or save path. Do not put
it in CI. A match only confirms the listed method encodings.

```sh
build_dir="$(mktemp -d)"
xcrun clang -Wall -Werror -fobjc-arc -framework Foundation \
  experiments/hierarchy/Probe.m -o "$build_dir/probe"
"$build_dir/probe"
```

## Remaining release work

The signed helper must supply an RHHost implementation. Never accept a host,
admission result, selector, field guard or model handle from an MCP caller.
Bind separate read and write capabilities to reviewed OS/app builds, schema
fingerprints and helper provenance. Keep the public Core surface independent.
An approved host must check account ownership, list permissions, unshared
status, supported types, section membership and a complete child view
(including completed items). Refuse masked, incomplete or unbounded reads.
Map Core and native IDs with independent evidence. Do not equate titles,
EventKit external IDs and native object IDs.

Each freshFrame must reconstruct the same bounded scope from a fresh store.
Use immutable rows keyed by canonical uppercase native UUIDs. Include all
affected endpoints and sibling order. For group creation, provide an account
row with kind account, id/account/scope equal to the account UUID, null parent
and ordered group IDs as children. A group's parent is null. A list's parent
is its group ID. Supply host-derived revision and stable fields per ID,
including alarms with multiplicity, recurrence, dates, text, assignments,
attachments and unrelated native fields. Bind creation to a durable
idempotency record, verify the newly allocated ID and all intended fields.
Never report an inferred relation as saved. Do not clear existing notes.

On an admitted build, use disposable fixtures to test each operation and
interruption through the normal installed MCP. Independently inspect UI
ordering, a second synced device and cleanup. Resolve any discrepancy in
private method semantics before exposing write tools. A synchronous save
does not exclude a race after the final preflight. This prototype deliberately
does not alter production capability admission.
