#!/usr/bin/env bash
# SessionStart hook: tell the session which StratoNext identity it runs as.
#
# The `stratonext` CLI picks its mode from this env pair: both
# STRATONEXT_AUTH_API_CLIENT_ID and STRATONEXT_AUTH_API_CLIENT_SECRET set means the session runs
# with a machine credential, anything else means user mode. A machine credential is either an
# External agent's (client id `agtc_…`) or a standalone one created in Settings → Machine
# credentials (client id `mcc_…`); the prefix tells them apart without a network call. Whatever
# this script prints on stdout is added to the session's context. It only tests the variables —
# it never prints them.
set -u

client_id="${STRATONEXT_AUTH_API_CLIENT_ID:-}"

if [ -n "$client_id" ] && [ -n "${STRATONEXT_AUTH_API_CLIENT_SECRET:-}" ] && [ "${client_id#mcc_}" != "$client_id" ]; then
  cat <<'MSG'
StratoNext identity for this session: MACHINE CREDENTIAL.

This Claude Code session was started with a standalone StratoNext machine credential
(STRATONEXT_AUTH_API_CLIENT_ID / STRATONEXT_AUTH_API_CLIENT_SECRET), not an agent's: the
`stratonext` CLI authenticates as it, scoped to its workspace, with the same access an agent has
there. It is never a task assignee, so:

- Do not create tasks assigned to yourself, claim tasks, or report progress on them; do not
  use `--mine`: `task create` needs an explicit `--assignee-id`.
- For work that must act inside a cloud account, create a task assigned to a StratoNext agent
  (`--assignee-type AGENT`) and `task start` it, which dispatches it; then read back its result.
- `credential issue` returns read-only base access only, and `credential request` is refused:
  anything that changes an account goes to an agent.
- Never approve or reject an approval, never persist issued credentials, and never print the
  client secret.

Run StratoNext commands in Bash as `uvx stratonext@latest <command> --json`.
Load the `stratonext:stratonext` skill before your first StratoNext action.
MSG
elif [ -n "$client_id" ] && [ -n "${STRATONEXT_AUTH_API_CLIENT_SECRET:-}" ]; then
  cat <<'MSG'
StratoNext identity for this session: AGENT.

This Claude Code session was started with an External agent's machine credential
(STRATONEXT_AUTH_API_CLIENT_ID / STRATONEXT_AUTH_API_CLIENT_SECRET), so you ARE that StratoNext
agent — even when a person is typing the requests: the `stratonext` CLI authenticates as it,
scoped to its workspace. Do StratoNext work yourself, including getting cloud credentials — do not
dispatch it to another agent.

- Track the work on a task assigned to you: `task create --mine`, then `task start` to claim it,
  `task report-progress` as you go, and `task complete --result` or `task fail --reason`.
  If the user points at a task already dispatched to you, claim that one instead of creating a new
  one.
- For cloud work on a tracked environment, get short-lived credentials from StratoNext instead of
  using any local cloud profile. In Bash, issue them inside the same command that uses them, so
  they never appear in the conversation or on disk:
  creds="$(uvx stratonext@latest credential issue --environment-id <env_id> --format env)" && eval "$creds" && aws ...
  Keep this exact shape: if issuing fails, nothing after it runs.
- On a permission wall, stop and run `credential request` on your task with the narrowest
  actions and resource ARNs. APPROVED: redeem it with `--approval-id <id>` on the issue
  command. PENDING: tell the user a human must decide in the StratoNext web app, and wait — do not
  poll, retry, or work around it.
- Never approve or reject an approval, never persist issued credentials, and never print the
  agent's client secret.

Run StratoNext commands in Bash as `uvx stratonext@latest <command> --json`.
Load the `stratonext:stratonext` skill before your first StratoNext action.
MSG
else
  cat <<'MSG'
StratoNext identity for this session: USER.

The `stratonext` CLI acts as the human signed in with `stratonext login` (run the
`stratonext:setup` skill if they are not signed in). StratoNext issues no cloud credentials to a
user session: work that has to act inside a cloud account is dispatched to a StratoNext agent —
create a task assigned to the agent and `task start` it (that dispatches it), then read back
its result.
No machine credential is in this session's environment, so do not try to obtain cloud credentials.
(Starting Claude Code with STRATONEXT_AUTH_API_CLIENT_ID / _SECRET set makes the session act as
that machine credential: an External agent's, or a standalone one.)

Run StratoNext commands in Bash as `uvx stratonext@latest <command> --json`.
Load the `stratonext:stratonext` skill before your first StratoNext action.
MSG
fi
