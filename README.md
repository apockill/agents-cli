# agents-cli

The agent runner: one service that holds coding agents' sessions, and `agent`, its CLI. It starts
each session as the harness's own [Agent Client Protocol](https://agentclientprotocol.com) (ACP)
server, holds the connection, and serves a local API. It wraps the vendor's harness and never
replaces it: the loop, prompts, tools, skills, subagents and transcript are the harness's own, and
the runner only starts, watches, steers and stops it. Sessions outlive whoever started them. It's
used with Claude Code (through claude-agent-acp) and the Antigravity CLI (`agy acp`).

```console
$ agent start "Docs: fix the links" ~/src/site task.md    # a job: a session named after its title
session: docs-fix-the-links
$ agent peek docs-fix-the-links                           # its latest output
$ agent send docs-fix-the-links "Skip the changelog."     # steers the running turn
$ agent wait docs-fix-the-links                           # until it's done, asks, or goes quiet
$ agent stop docs-fix-the-links
```

`agent --help` has every verb. The API's routes, bodies and statuses are in
`agent_runner/api_types.py` (`GET /v1/openapi.json`), the events in `agent_runner/events.py`.

## Install

It runs on Linux, with Python 3.13 or later. With Nix, `nix profile install github:apockill/agents-cli`
(or the flake's `packages.<system>.default`); otherwise
`uv tool install git+https://github.com/apockill/agents-cli`. The harnesses are installed and
signed in separately.

## Start it

`agent serve` is the service. Its settings are environment variables (`agent_runner/server.py`
says what each is); the CLI needs only `AGENT_RUNNER_SOCKET`. As a systemd user service,
`~/.config/systemd/user/agent-runner.service`:

```ini
[Service]
ExecStart=%h/.local/bin/agent serve
Environment=AGENT_RUNNER_SOCKET=%h/.local/state/agent-runner/sock
Environment=AGENT_RUNNER_STATE=%h/.local/state/agent-runner
Environment=AGENT_RUNNER_HARNESSES=%h/.config/agent-runner/harnesses.json
# Run with a message as its last argument when you should know something.
Environment="AGENT_RUNNER_NOTIFY=logger -t agent-runner"
# The service has a cgroup of its own (see Transport).
Environment=AGENT_RUNNER_OWN_CGROUP=1
# Variables the harnesses need from outside the harnesses file (pass_env), such as a token.
EnvironmentFile=-%h/.config/agent-runner/env
UMask=0077
# `agent restart` exits with 75, and this starts the service again.
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
```

## The harnesses file

JSON: the harnesses it can start, by name. Every field is described in `agent_runner/config.py`; an
unknown one stops the service.

```json
{
  "default": "claude",
  "harnesses": {
    "claude": {
      "command": ["claude-agent-acp"],
      "env": {
        "CLAUDE_CONFIG_DIR": "/home/me/.claude",
        "CLAUDE_CODE_EXECUTABLE": "/usr/local/bin/claude"
      },
      "pass_env": ["CLAUDE_CODE_OAUTH_TOKEN"],
      "transcript": "/home/me/.claude/projects/{cwd_slug}/{session_id}.jsonl",
      "claude_trust_file": "/home/me/.claude/.claude.json",
      "compact_window_env": "CLAUDE_CODE_AUTO_COMPACT_WINDOW"
    },
    "antigravity": {
      "command": ["agy", "acp", "--dangerously-skip-permissions"],
      "mode": "auto",
      "transcript": "/home/me/.gemini/antigravity-cli/brain/{session_id}/.system_generated/logs/transcript.jsonl"
    }
  },
  "refused_env": ["ANTHROPIC_API_KEY", "GEMINI_API_KEY"],
  "harness_umask": "0022",
  "parked_notify_seconds": 1800
}
```

A command is an absolute path, or found on the session's `PATH` (its starter's). `refused_env`
keeps sessions on a subscription: a key would move them to metered billing.
`--dangerously-skip-permissions` is what it says: agy asks for no tool permission.

## Add a harness

Any harness that speaks ACP on stdio: add an entry to the harnesses file. Then check one thing live,
since ACP doesn't define it: a message sent while a turn runs must neither cancel the turn nor go
unanswered (`agent_runner/vendors.py`). It should need no code. Where a harness differs, let it say
so in one small option with a plain default, and don't rely on a feature only one of them has.

## What it does and doesn't

**Vendor defaults.** The runner sets no compaction window, effort, mode or tools of its own, and no
model but the harnesses file's; a caller may, for a reason it can state.

**No fallbacks.** A harness that can't start, a missing or expired sign-in, or a dying harness fails
the session with the reason, fails the call, and runs the notify command. It also runs, once each:
at a usage limit (once per reset), after 3 failed turns in a row, when a permission or question
waits 30 minutes (`parked_notify_seconds`), when a stop or restart cuts turns (named), and when a
record can't be read. A failure to notify is in the session's `notify_error` and the service's log.

## State

`$AGENT_RUNNER_STATE/sessions/<name>/`: `session.json`, `events.jsonl`, `agent.log` (the harness's
stderr).

## Transport

HTTP/1.1 on the unix socket, mode `0600`: the service's user only. Run the service with
`UMask=0077`, so records and event logs (tool outputs, file contents) are that user's only too;
older files are made so at start, and one that can't be stops the runner. The harnesses can keep
another umask (`harness_umask`), since they write files in repositories others read. Bodies are
checked strictly: an unknown field or a wrong type is a `400` naming it.

**From inside a session the API is refused (`403`)** unless the session was started with
`allow_runner`. Every session runs as the same user, so the runner tells who calls from the
socket's peer pid (`peers.py`): a process descended from a session's agent, one carrying the
session's marker (`AGENT_RUNNER_SESSION`), or, with `AGENT_RUNNER_OWN_CGROUP=1`, any process in the
service's own cgroup. So a fenced session can't start an unfenced one, or steer or stop another, by
any client.

## States

| state | meaning |
|---|---|
| `starting` | the agent process is starting, or its session is being created or resumed |
| `running` | a turn is in progress |
| `waiting` | the agent waits for an answer to a permission request or a question (`pending`) |
| `idle` | the agent is up between turns (it may still send updates: agy finishing subagent work) |
| `limited` | the last turn hit the usage limit: `limit` says which and until when; sends get `429` until then, and the session goes `idle` by itself at the reset |
| `offline` | no agent process (a runner restart, a reboot); the next send resumes the agent's session |
| `failed` | the agent couldn't start, its sign-in failed, or it died; `reason` says why; a send retries by resuming, once a session was created |
| `stopped` | ended by `stop`; final. Ended sessions stay on record 30 days, or until the name is reused |

## Behaviour worth knowing

- **Restarts lose no session.** A restart or reboot ends the harness processes, not their sessions;
  the next message resumes each (session/resume, same transcript). A turn that was running is lost
  and the notify command says which; `agent restart` refuses while turns run unless forced. Queued
  messages are in the record and survive.
- **A message to a running turn goes in at once** (`steered`), as a second prompt unless the
  harness advertises steering. Such a prompt is `queued` while a permission or question is open
  (until that is answered), or if the harness refuses it (with an error event).
- **Usage limits are read from the harness's error data** (claude-agent-acp's `errorKind:
  "rate_limit"`, `rateLimit.resetsAt`), never from its text. `limit` stays in the record until a
  turn succeeds, so an offline session still shows it.
- **A start waits for signs of life** (the first update plus up to 3 s, at most 30 s), so a rejected
  sign-in or model fails the start, not a later turn.
- **The transcript is the record**, the events the live channel: `transcript` is the vendor's own
  file, subagents included. One harness process serves a session across turns.
- **Folder trust:** with `claude_trust_file`, a session's folder is marked trusted at start, as
  accepting Claude's trust dialog would; otherwise Claude ignores the project's permission allow
  rules.
- **Permissions:** Claude's own mode over ACP is `auto`, so few tool calls ask (the session waits for
  an answer).
- **claude.ai connectors:** a session signed in with an inference-only token (`claude setup-token`)
  loads none of the account's connectors. `ENABLE_CLAUDEAI_MCP_SERVERS=false` makes sure for one
  session.
