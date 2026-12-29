# Hierarchy prototype validation

Scope: source experiment on upstream 337d33b. Review the adjacent changes
as a prototype. This is not a release signoff or an admission record.

Scenario: create a child, attach and detach a leaf, create a group, group
and ungroup a list. Preserve unrelated fields, reject stale input, and stop
after any uncertain write.

- macOS 27.2.1 (26B131), Reminders 7.0 (4080.45), arm64.
- The installed 0.8.0 plugin's native diagnostics reported
  group_container_permission_denied. No hierarchy capability has reviewed
  admission. No production host was connected or signed.
- The manual metadata probe matched 17 method encodings. It did not open a
  store. The synthetic runtime test passed all six operation paths and the
  interruption cases. The shipped ZIP excludes the experiment.
- **Live acceptance blocked.** No real family or group was read via this
  adapter. No live saves or sync checks ran. No fixtures were created in
  the user's store, so no cleanup was necessary.

See the [integration checklist](../../experiments/hierarchy/README.md) for
the outstanding prerequisites and repeatable local tests.
