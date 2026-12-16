# sysinit

Nix-managed dotfiles for macOS on Apple Silicon and NixOS.
This repository owns system configuration, Home Manager modules, package overlays,
and shared shell and agent tooling.

## Build and apply

Install Nix, clone this repository, and select a host from [hosts/](hosts/).
Review the host settings before applying them to another machine.

```sh
nix develop
nh darwin build .#lv426
nh darwin switch .#lv426
```

For NixOS, use the configured Linux host:

```sh
nh os build .#arrakis
nh os switch .#arrakis
```

A build checks the configuration without activating it. A switch applies it.
Use the installed `nh` for routine builds and switches.

After the first switch with Comin enabled, NixOS hosts and the personal Mac
pull from `stable`. CI advances that branch after building the same revision's
system closures and standalone Home Manager profiles on their native platforms.
Comin switches only after a successful build. Use `comin status` to inspect
deployments and pending reboots.

Comin retains five successful boot entries. System profile pruning retains the
current generation, four recent alternatives, and any separate NixOS booted
generation. For an automatic fleet
rollback, revert the failing change on `main` and let the normal checks and
promotion publish the revert. For a host-local recovery, use a retained
generation and verify `/run/current-system` and the affected services. Check
`comin status` after recovery to see whether another deployment is pending.

System and Home Manager `stateVersion` values belong to host or profile
definitions. Review changes to them as compatibility migrations.

## Structure

| Path | Purpose |
| --- | --- |
| `flake.nix`, `flake/` | Dependency declarations and output assembly, including package exports, cache bundles, and development shells |
| `hosts/` | Host identities, profiles, and machine settings |
| `features/` | Reusable feature modules registered through flake-parts |
| `modules/darwin/` | macOS system and desktop configuration |
| `modules/nixos/` | NixOS system configuration |
| `modules/home/` | Home Manager profile composition and shared subsystems |
| `modules/shared/` | Shared options and command paths |
| `overlays/` | Custom packages and upstream patches |
| `pkgs/` | Local command implementations |
| `hack/` | Maintenance and validation commands |
| `checks/` | Behavior and configuration checks |

The `minimal`, `dev`, and `workstation` profiles add shell tools, development tools,
and desktop applications in that order.

To trace a setting on Arrakis, Urth, or LV426, start with the host's entry in
[`hosts/default.nix`](hosts/default.nix). The host supplies identity and feature
choices. [`lib/builders.nix`](lib/builders.nix) selects the system builder, and the
platform's Home Manager module passes the choices to the shared home profile.
Vorgossos runs Ubuntu. The homelab Ansible inventory owns its server configuration.

Inspect the merged value or find the files that set it with `nix eval`.

```sh
nix eval --json .#nixosConfigurations.arrakis.config.services.tailscale.enable
nix eval --json .#nixosConfigurations.arrakis.options.services.tailscale.enable.definitionsWithLocations
```

Reusable capabilities and their supporting files live under `features/`.
`features/module-exports.nix` registers named module entry points. Hosts and
profiles choose the variants they need. Larger features such as Neovim, Firefox,
GitHub tooling, Taskwarrior, and mail own their configuration and supporting files.
Related small modules live together under shell, CLI, development, Kubernetes,
and telemetry. Workstation profiles add their Git and SSH policy. NixOS and
Darwin share the Tailscale service module and select their own Stylix integration. Named Base16 schemes
come from the pinned Tinted Theming source. Arrakis selects the remote builder
role explicitly.

Seshy owns session configuration, Tether owns transport configuration, and
WezTerm owns terminal configuration. The review and workspace features supply
their own command packages. The flake's `perSystem` module supplies one package
set per platform to packages, checks, development shells, and host builders.

[sysinit.nvim](https://github.com/roshbhatia/sysinit.nvim) owns the editor configuration.
[sysinit.wezterm](https://github.com/roshbhatia/sysinit.wezterm) owns the terminal configuration.
This flake pins both repositories and supplies host settings.

## Agent Command Center

`agents` opens the session list. Press `Enter` to read a conversation on its
owning machine. Use `h` and `l` to switch between the conversation, changes
recorded in the turn, the current checkout, and recorded test results.
`Esc` returns to the list. Press `a` to attach to a running terminal,
`s` to resume the selected conversation, or `n` to start one.

The shell commands use the same session references. Copy the reference from
`agents sessions`. Use `--host local` to query only this machine or
`--repo .` to find conversations for the current repository.
`agents new HARNESS --host HOST --repo PATH` starts a conversation in the
specified directory on the destination.

```sh
agents sessions --host arrakis --json
agents review "$session" --json
agents handoff "$session" --to local --harness goose --preview
agents handoff "$session" --to local --harness goose --apply --expect "$digest"
agents handoffs --json
```

Press `H` to preview a handoff in the terminal. The preview names the
destination and shows the messages and file metadata it will receive.
Goose can import those messages into a new conversation. Other harnesses
receive a Markdown brief. The receipt records the destination and the path
to its brief. A cross-host transfer requires the reviewed digest and an
eligible personal checkout.

`agents cloud codex` opens the provider's hosted session picker. For an
existing hosted conversation, use `agents cloud HARNESS --session ID`.
To submit a task to a configured environment, use
`agents cloud HARNESS --environment ID --prompt 'task'`.
Send a follow-up with `agents cloud HARNESS --session ID --prompt 'message'`.
Once the provider acknowledges a submission, `agents sessions --host cloud`
shows its native ID and submitting checkout. Review shows the local receipt.
Attach opens the hosted conversation for its current status and transcript.
`agents control codex pair` requests a pairing code from the host daemon.
On machines with local-only repositories, start and pair require
`--allow-host-control` from a permitted personal checkout. Stop works from any directory.
`agents control claude start` opens a Claude session with Remote Control.
Append `--preview` to inspect the command before contacting the provider.

`agents info` shows registered harnesses, installed versions, and live
WezTerm pane counts. `agents info HARNESS` shows instructions and skill paths,
live panes, and recent sessions where the harness offers native discovery.
Codex uses its app server, OpenCode uses its project session list, and Goose
uses its working-directory session list. Use `--json` for scripts and
`agents attention --json HOST` for remote panes.

`agents board` opens the Taskwarrior board with linked queue attempts. Use
`agents board --json` for scripts. `agents threads` opens Atuin’s captured
conversations for the current folder and its subfolders. Add `--all` to
include other folders. Use `agents threads search QUERY` to search transcripts.
Remote handoffs retain the `task-board` receiver used by existing hosts.

Run `agents` or `agents center` in the current terminal to see local sessions,
configured WezTerm hosts, and Namespace Devboxes. Use `agents launch` for the
harness chooser or `agents HARNESS` to start one directly.
In the WezTerm session switcher (Cmd+S), press `^` for Namespace or `$` for
Seshy worktrees. In a shell, `ere devbox attach` opens Namespace's terminal picker
and `ere devbox list` lists boxes. Run `agents providers` to check which
provider manifests the center can read and which actions each supports.
Use `agents center --host arrakis` to start
on one machine and `@` to change the machine filter. To open it beside the
originating pane, use **Open Agent Command Center** in the WezTerm palette
or run `ty shortcut agents center`. Both views use the current session as
context. Leaf and Reviewr use the shared preview placement rules.

- `1` shows sessions needing input, running work, and the six most recent
  finished or saved sessions. Use `z` for older history or `/` to filter all session titles and metadata.
  `2` shows sessions and tasks
  related to the originating pane. `3` opens the Taskwarrior board.
  Use `[` and `]` to move between views.
- `Tab` cycles through All, Work, Personal, and Unclassified. Use `r` for a
  fresh snapshot. Drag the divider to resize the preview. In narrow panes
  the preview sits below the list, and the divider moves up and down.
- Use `d` for live details and `Esc` to return to the list.
  A Namespace row reports the VM state. Attach requires a running box.
  Press `s` on a saved agent thread to explicitly resume it on its owning box.
  The preview shows the request, latest reply, and latest tool from the current
  turn. A session waiting for input puts its question or permission request first. Press `?` for keys
  and actions available on that session. Details show recent messages
  and tool calls, newest first. Codex reads its rollout file on the owning machine. OpenCode
  reads its session API. Other local harnesses use the Atuin capture or the
  linked WezTerm pane. Leaf renders linked plans. Reviewr opens explicitly
  linked saved turns.
- `b` opens Atuin’s native Threads picker on the selected machine for search,
  resume, and fork. Exit the picker to return to the center. Remote history,
  transcripts, and session actions use SSH to the owning machine.
- `m` opens a reply to the selected Codex or OpenCode session.
  `Enter` queues it through the harness and `Esc` discards the draft.
  Codex consumes a queued message when its thread runs. Use `s` to resume
  a saved capture in its harness. The selected session refreshes every five
  seconds. A reply stays queued until its message appears in the owning
  session. The preview shows provider failures and interruptions.
- `A` answers a pending OpenCode form or permission request. The footer shows
  the expected answer. For a permission request, enter `once` or `reject`.
  Use the native harness for an external form or Codex approval.

In the WezTerm command palette, **Resize panes** enters resize mode.
Use `h`, `j`, `k`, and `l` repeatedly to adjust the split by three cells.
The tabline shows `RESIZE` until you press `Esc`.

Taskwarrior owns lane state. Link a pull request with
`taskwarrior <uuid> modify prurl:<canonical-GitHub-PR-URL>`. The Review lane
uses GitHub's open, non-draft review state. Use `depends:<uuid>` or
`wait:<date>` for blocked or waiting work. A handoff annotation can contain an
exact `review://…?turn=…` link and a separate `Plan: /absolute/path.md` line.

To register an additional source, supply a `provider/v1` manifest under
`sysinit.tasks.commandCenter.providers`. Use the capability
`agent-center.discover` to return rows with `id`, `title`, `host`, `workspace`,
`agent`, and `status`. Rows may include a Taskwarrior `task` UUID, a `repo`,
a native `session_id`, a `review_url`, or a `plan` path. A manifest may also
declare `agent-center.resume` and `agent-center.transcript`. Both receive the
selected row’s `session_id`, `host`, and `harness` (the value of `agent` in the
discovery row). The transcript action returns a Markdown string for Leaf.
Providers that accept replies declare `agent-center.send`, which receives the
same fields plus `text` and acknowledges delivery with an OK result.
The UI supports the statuses `waiting`, `working`, `done`, `saved`, and
`offline`.

A terminal provider may return a `terminal` record with opaque action IDs for
`attach`, `resume`, or `browse`. The center sends the selected ID to
`agent-center.terminal`. The provider checks the current target and returns an
argument vector. The center runs it in the foreground and regains the terminal
when it exits.

## Ere on Arrakis

`ere --host arrakis` selects the Nix-managed profile for Codex and OpenCode.
Codex runs in a dedicated KVM guest so its workspace-write sandbox can
create namespaces. OpenCode runs in a Docker container with a named volume.
Each runner retains its workspace and native session state. Both discover the
shared Sysinit skill catalog from their own environment.

```sh
ere --host arrakis ls
ere --host arrakis login codex
ere --host arrakis login opencode
ere --host arrakis start codex
ere --host arrakis eval opencode --skill code-search,code-validate-change
```

In WezTerm, choose **Open Ere Runner on Arrakis** from the command palette
or run `ty shortcut ere arrakis` to open the picker in a split. The shared
`ere-runner` skill covers native session operations and evals.

Use `ere --host arrakis eval` to check native skill discovery and the session lifecycle
without making a model request. The Codex eval also executes a command under
its workspace-write policy.

On a new client, create the context with
`docker context create ere-arrakis --docker host=ssh://arrakis` and authorize
the Codex guest's SSH key in the client's known hosts. On Arrakis, build the
Docker image with `nix build .#ere-agent-image` and load it with
`docker load --input result`. The `ere-codex-vm` package supplies the
read-only base disk for the persistent domain defined by
`~/.config/ere/arrakis-codex.xml`. Keep the base image rooted while the
workspace overlay references it.

## Validate changes

```sh
nix fmt -- --check
nix develop --command bash hack/lint.sh --all
nix flake check
```

[AGENTS.md](AGENTS.md) describes repository conventions and known failure modes.
Edit managed configuration in its Nix source.
Keep related Nushell statements together and use blank lines between logical
steps. Run `nix fmt -- path/to/script.nu` to format one script.

## Create a separate host repository

```sh
nix flake init -t github:roshbhatia/sysinit/stable#discrete
```

The [discrete template](templates/discrete) consumes this flake and keeps host settings
in a separate repository. Its `sysinit.lib.mkHostLib inputs` call supplies host
builders with the consuming flake's input overrides.

On Apple Silicon, install Determinate Nix first. Set the username and hostname in
`hosts/default.nix`, create a lock file with `nix flake lock`, and commit the
generated configuration and lock file together. The template leaves Homebrew
disabled and preserves the macOS defaults for sudo and download quarantine.
Enable Homebrew explicitly after installing it if the host should manage a
Brewfile.

## Bootstrap cloud tools

On x86-64 Linux with Git and curl, run as root or with sudo access. Pass the
commit currently published to `stable`:

```sh
revision=$(git ls-remote --exit-code https://github.com/roshbhatia/sysinit.git refs/heads/stable | cut -f1)
bash hack/cloud-setup.sh "$revision"
```

For environment setup hooks, set `SYSINIT_REVISION` to the same full SHA. The
bootstrap checks the revision against `stable` before installing anything,
verifies the pinned installer checksum, and builds the tools from the exact SHA.
