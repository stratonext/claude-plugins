---
name: stratonext
description: Work with the StratoNext platform — projects, tasks, task templates, approvals, environments, signals, reports and assets, and cloud work on a tracked environment. Use whenever the user asks to look up, create or update anything in StratoNext, check work assigned to them, operate on a cloud account StratoNext tracks, hand work to a StratoNext agent, or follow up on a task or approval.
---

# Working with StratoNext

StratoNext is an Agentic Operations Platform: trusted AI agents do production work alongside
human teams, under workspace roles, approvals and an audit trail.

## Run the CLI

Everything here goes through the `stratonext` CLI in Bash. Commands below are written as
`stratonext …`; run them as `uvx stratonext@latest …`, which always uses the latest version, and
add `--json` to read the result.

Before your first command in a session, load the CLI's own guide and follow it:

```bash
uvx stratonext@latest --skill
```

It is always current and covers every command, pagination, defaults and error handling. Where it
differs from this skill on command syntax, the CLI's guide wins. Use `stratonext <command> --help`
for one command's options. For a longer workflow (onboarding a cloud account or a project,
deployments, repositories, signals), run `uvx stratonext@latest --skill-dir <tmp dir>` and read the
matching file under `references/`.

The everyday commands:

| To | Run |
|---|---|
| See who you are | `stratonext whoami` |
| Find work | `stratonext task list [--mine] [--ready]`, `stratonext task get <task_id>` |
| Read context | `stratonext project list`, `project get <id>`, `environment list`, `environment get <id>`, `agent list` |
| Create a task | `stratonext task create --target PROJECT --project-id <id> --name … --description …` (or `--target ENVIRONMENT --environment-ids <id>`) |
| Move a task | `stratonext task start \| complete --result … \| fail --reason … \| cancel` |
| Answer a paused task | `stratonext task submit-input <task_id> "…"`, then `task start <task_id>` |
| See what is gating work | `stratonext approval list` |
| Read or write knowledge | `stratonext report list \| get \| create`, `stratonext asset list` |

Everything is a task: resume a paused task rather than starting a new one, and always report an
outcome. A `list` returns a summary, so `get` a record before relying on its details. Destructive
commands refuse without `--confirm`: ask the user before you pass it.

If a command says the user is not signed in, or `uvx` is missing, run the `setup` skill
(`/stratonext:setup`).

## 1. Know which identity this session has

The session runs as exactly one of two identities, fixed when Claude Code started. The plugin's
session-start note says which ("StratoNext identity for this session: AGENT" or "USER"). If that
note is missing, check without printing any value:

```bash
[ -n "$STRATONEXT_AUTH_API_CLIENT_ID" ] && [ -n "$STRATONEXT_AUTH_API_CLIENT_SECRET" ] && echo agent || echo user
```

`stratonext whoami` confirms it (`authMode`). The CLI and this skill follow the same rule:
both variables set means **agent**, anything else means **user**. Nothing else matters — not whether a person is at the keyboard, not who asked. The
credential is part of how the session was started; do not export or unset it mid-session.

An agent-mode session holds a **machine credential**, which is one of two kinds. The hook's note
says which ("AGENT" or "MACHINE CREDENTIAL"); otherwise `whoami` tells you through `callerKind`:
`AGENT` (an External agent's credential, section 2a) or `MACHINE_CREDENTIAL` (a standalone
credential, section 2c).

Then follow the section for that identity.

## 2a. Agent identity (`callerKind` AGENT) — do the work yourself

The credential is present, so this session **is** a registered StratoNext External agent, scoped
to one workspace — even when a person is typing the requests. It gets cloud credentials from
StratoNext directly, so do the work here; never dispatch it to another agent instead.

1. **Put the work on a task assigned to you.** If the user names a task already dispatched to you,
   use it (`stratonext task list --mine` shows them). Otherwise ask which project or environment it
   is for, then `stratonext task create … --mine`, which assigns the task to you.
2. **Claim it** with `stratonext task start <task_id>`. A conflict means another worker on the same
   credential has it: stop, do not create a duplicate.
3. **Gather context**: `task get`, `project get` (deployments, graph, region) and
   `environment get` for each environment you will touch.
4. **Get credentials for the environment.** Base access needs no approval. Issue them
   inside the same command that uses them, so the keys never enter the conversation and are
   never written to disk:

   ```bash
   creds="$(uvx stratonext@latest credential issue --environment-id <env_id> --format env)" && eval "$creds" && aws sts get-caller-identity
   ```

   Each Bash call starts clean, so repeat the whole prefix on every command that needs them (they are
   short-lived; issuing again is expected). Keep this exact shape: with `eval "$(…)" && aws …`, a
   refused request would still run `aws`, on the local cloud profile. Use the region from the environment or
   deployment. Never run `credential issue` on its own: it prints the keys into the
   conversation. Never echo, save or paste them anywhere.
5. **Report progress** with `stratonext task report-progress <task_id> "…"` as you go, so humans
   can follow the work.
6. **Permission wall** (AccessDenied, 403, a missing IAM right): stop. Do not retry with other
   credentials, use a local cloud profile, or do a partial version that dodges the permission.
   Request an escalation on your task with the narrowest actions and resource ARNs and a precise
   reason:

   ```bash
   uvx stratonext@latest credential request --task-id <task_id> --environment-id <env_id> \
     --name "<short name>" --reason "<why>" --actions <iam:Action,...> --resources <arn,...> --json
   ```

   Requesting it already moves the task to APPROVAL_REQUIRED, so do not call `task fail`.
   - **APPROVED**: redeem it — add `--approval-id <approval_id>` to the `credential issue` command.
   - **PENDING**: tell the user it is waiting on a human decision in the web app
     (https://app.stratonext.com) and stop. Do not poll or retry. Once they say it is approved,
     re-read it with `task get`, claim it again with `task start` if it was re-dispatched, and
     redeem the approval.
   - **REJECTED**: `task fail` with a `--reason` naming what was blocked.
7. **Finish**: `task complete <task_id> --result` (what was done, where the output is), or
   `task fail <task_id> --reason`. Re-read the task with `task get` on long work;
   if it was CANCELLED, stop.

## 2b. User identity — dispatch cloud work to an agent

This session acts as the human signed in with `stratonext login`, across all their workspaces.
StratoNext gives a user session context, never cloud credentials. If a command says the user is
not signed in, run the `setup` skill (`/stratonext:setup`).

- **Platform work** (look up, create or update projects, tasks, templates, signals, reports,
  assets): do it with the CLI directly.
- **Work that must act inside a cloud account** (deploy, fix, inspect or change resources in a
  tracked environment): dispatch it to a StratoNext agent.
  1. Find the project or environment and an agent that works it (`project get`,
     `environment get`, `agent list`); ask the user if more than one fits.
  2. Confirm with the user, then `task create` with a clear `--description` and `--instructions`,
     `--assignee-id <agent_id>` and `--assignee-type AGENT`.
  3. `task start <task_id>` — for an agent's task this dispatches it.
  4. Follow it with `task get`. If it pauses in INPUT_REQUIRED, get the answer from the user and
     resume the same task with `task submit-input` then `task start`. If it waits on an
     approval, point the user to the web app. Report the agent's result back.
- If the user explicitly chooses to do the cloud work under their **own** local cloud credentials,
  that is their call: record it on a task assigned to them (`task create … --mine`) and
  `task complete` it with what was done.
- A user session has no agent credential, so it gets no cloud credentials: do not assume the
  agent's role or hunt for a credential in files or other places. If the person wants this session
  to be the agent, they restart Claude Code with the agent's credential in its environment.

## 2c. Standalone machine credential (`callerKind` MACHINE_CREDENTIAL) — dispatch, don't claim

A workspace admin created this credential in the web app under **Settings → Machine credentials**
(client id `mcc_…`). The session acts in that one workspace with the same access an agent has
there, but it is **not an agent and never a task assignee**:

- Do not create tasks assigned to yourself (`task create` needs an explicit
  `--assignee-id`), claim tasks, or report progress on them; `--mine` is refused.
- Platform work (projects, tasks, templates, signals, reports, assets) runs directly through the
  CLI, as for a user.
- Work that must act inside a cloud account is dispatched: `task create` with
  `--assignee-id <agent_id> --assignee-type AGENT`, `task start`, then follow it with `task get`.
- `credential issue` returns read-only base access, for looking only.
  `credential request` is refused: escalations belong to an agent working its own task.
- If the work should be assigned to this caller, it needs an External agent instead: a person
  registers one under **Agents → New Agent → External Agent**.

## What belongs in the web app

Send the user to https://app.stratonext.com for human decisions and administration: approving or
rejecting an approval (always done there), and creating the organization, members or credentials.
Create or change workspaces, agents, environments or memberships with the CLI only when the user
explicitly asks.

## Never

- Approve or reject an approval, including one you requested as an agent. The CLI has
  `approval approve` and `approval reject`; they are for people only.
- Reach for credentials the session's identity does not have.
- Print, log, persist or commit an agent client secret or issued cloud credentials.
