# signal-mcp

Signal message history and sending for MCP clients, on top of
[signal-cli](https://github.com/AsamK/signal-cli)'s daemon. signal-cli keeps no
message history, so this package records one.

One executable runs in two modes:

- `signal-mcp ingest` subscribes to the daemon's received messages and writes
  each one into a SQLite history. That includes messages the account sends
  from its other devices, along with edits, remote deletes and reactions.
  Run it as a long-lived service.
- `signal-mcp serve` is an MCP server over the history and the daemon. The
  read tools open the database with writes refused and never connect to
  signal-cli.
  - `signal_list_conversations` lists conversations, most recent first.
  - `signal_read_conversation` reads one conversation, newest first, paged by
    `before`.
  - `signal_search` runs a full-text search for messages containing every
    word.
  - `signal_find` finds people and groups by name.
  - `signal_send` sends text, files, or both to a conversation id and adds
    the message to the history. Each file travels in the call itself, as a
    name and base64 content, so the tool works the same from a remote
    client as from a local one; signal-cli receives it as a data URI and
    nothing is written to disk. Clients that let tools be gated one by one should ask before
    each call.

Disappearing messages are deleted from the history when their timer, counted
from the time they were sent, runs out. View-once messages are recorded without
their text or media.

The history begins when the ingester first runs. A linked signal-cli device
receives no history from before it was linked, but Signal Desktop keeps the
history it received since it was linked:

```
signal-mcp import-desktop ~/.config/Signal [config.dhall]
```

adds every message from Desktop's database that the history lacks, with its
edits, deletions and reactions. Messages already recorded are left as they
are, so running it again adds nothing. It needs `sqlcipher` on the PATH and
the plain key Desktop keeps in `config.json`; a key sealed in the system
keyring is not supported.

## The daemon

Run signal-cli in multi-account mode with manual receiving, so that messages
wait on Signal's servers whenever the ingester is not subscribed:

```
signal-cli daemon --socket=/path/to/socket --receive-mode manual --no-receive-stdout
```

The daemon also accepts a socket passed by systemd socket activation
(`StandardInput=socket`). The socket is the only access control, so keep it in
a directory only the account owner can reach.

## Config

Config lives at `$XDG_CONFIG_HOME/signal-mcp/config.dhall`, or at a path given
after the mode. It is a [Dhall](https://dhall-lang.org) file typed by the
[`Config.dhall`](Config.dhall) schema. Nothing is read from the environment,
because MCP clients start servers with little of it:

```dhall
let Config = ./Config.dhall

in  Config::{
    , database = "/home/me/.local/share/signal-mcp/messages.db"
    , socket = "/home/me/.local/state/signal-cli/socket"
    -- Required only when signal-cli holds several accounts:
    -- , account = Some "+15555550100"
    }
```

A misspelled or missing field fails the load.
