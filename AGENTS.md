# AGENTS.md - Guidelines for NixOS Configuration

## Hard rule: never use T3's built-in browser for authentication

Erik (2026-11-10): "never ever ever use the built in browser for anything auth related ... that is why we have setup real computer use and browser use ... the t3code browser never has any logins".

For login, OAuth/SSO, account linking, consent, MFA/passkeys, password managers,
or pages requiring existing account sessions, load **browser-use** and
**computer-use**, and use the real agent Chromium/browser MCP. **Never probe
T3 `preview_*` first for authentication.** Its isolated profile being logged
out does not mean Erik is logged out. Do not send Erik to sign into that empty
profile. The agent Chromium has its own logins (never copies of Erik's
sessions); log in there with 1Password per the browser-use skill. Use configured computer-use tools for native dialogs. This applies
to both harnesses and subagents, on every machine. Public/unauthenticated UI
previews may still use T3 preview. Full maintained rule: the browser-use skill
(`modules/home-manager/computer-use/skill/browser-use/SKILL.md`); the global
instructions (`modules/home-manager/company-brain.nix`) carry it as one line.

## Hard rule: no communication with people without Erik's approval

Erik (2026-10-23): "Agents should not be doing communications in human channels. Ever. If they don't get my express approval."

Agents (any harness, local or cloud) never post, comment, review, message, react, invite, share, connect or otherwise communicate in a human channel unless Erik approved that exact message in the current conversation. Human channels include GitHub issues, PRs, PR and issue comments and reviews, Discord, Teams, Slack, email, SMS, X, LinkedIn, shared docs and invite links. This applies to every repo, tool and account, and nothing in this repo's other instructions overrides it. Drafts for Erik to send himself are fine, and so are notifications to Erik himself. Committing and pushing code to Erik's own repos is not communication.

## Hard rule: never open or keep Erik's own apps or profiles on the agent seat

Erik (2026-10-26, after Thunderbird hid on `agent-park` again): "It's my app. Stop having my apps on your screen."

Erik's apps (Firefox, Zen, Thunderbird, Spotify, WebCord/Discord, Obsidian, Helium, T3 Code, and any other app on his profile) always open on his monitors. Agents never launch them and never move their windows to `agent`/`agent-park`. Agents get their own instance and profile or headless access. A background copy of one of his apps (`thunderbird.service`) hides on his side (`special:mail`) and every way he opens it (launcher, command line, `mailto:`) brings it to his current workspace. The agent-desktop watcher (`modules/home-manager/computer-use/desktop.py`, `ERIK_APPS`) moves any of his windows off the agent seat; add new apps of his to that list.

## Hard rule: agent windows never reach Erik's monitors, and this is enforced

Erik (2026-10-31): "need better ways to know they don't spawn on my screen". The compositor enforces it: `packages/agent-windows`, a Hyprland plugin, classifies every client when it connects by its cgroup (`app-t3code-agents.slice`, `app-t3code-jobs.slice`, `cua-driver.service`, `agent-computer-use*`), its process chain and `T3CODE_THREAD_ID`. A window of an agent client is tagged `agent-window` before it maps and opens on workspace `agent` with its first frame. An `exec` from an agent over the Hyprland socket (`hyprctl dispatch`, `hyprctl eval`, raw socket) is rewritten to run in the agent's slice.

**So the one way to open a window is to just run the program.** No `[workspace ...]` rule, `HYPRLAND_AGENT_SEAT`, wrapper or `hyprctl` is needed for placement (the seat variable is only for agent-seat input, see the computer-use skill). URLs: `agent-open URL`, or `xdg-open`, which from an agent session goes to the agent's Chromium. Erik's kitty, launcher and keybinds, the T3 app and T3's terminal panel are outside those cgroups and keep opening on his monitors; sessions he runs by hand from kitty count as his.

`window-origin` answers who opened a window (`window-origin ADDRESS`, `--class REGEX`, `--erik`, `--agents`, `--escapes`; log in `~/.local/state/window-origin/`, never with titles). An agent window that still ends up on his monitors is sent back and he gets a notification naming the thread (`window-origin alert --test --dry-run` exercises it without sending). `health-watch` reports the plugin missing as `local/agent-windows-plugin`. Known gaps: an agent calling a systemd-run or other launcher by its store path to get out of the shadowed names, starting an existing user service, or asking a D-Bus service or portal to launch something: those run outside the agent's tree and cannot be told from Erik's launches.

## Hard rule: agents never restart T3 Code (Erik, 2026-11-09)

A restart of `t3code.service` kills every running agent of every thread,
background subagents included; on 2026-11-09 three hand restarts after fork
deploys killed 10-15 multi-hour subagents each. Agents never stop or restart
it (`systemctl`, `systemd-run ... systemctl`, `t3 service restart`,
`t3 doctor`); the agent `systemctl` guard (`modules/nixos/agent-priority`)
refuses it. A rebuild that changes the server queues
`t3code-restart-when-idle.service` (`hosts/pc/home.nix`), which restarts it
once no T3 run is active, no agent transcript was written for 10 minutes and
the agent slice is idle. Your own turn counts, so a fork change goes live after
you finish: report it as queued (`journalctl --user -u
t3code-restart-when-idle` says why it waits), never as a reason to restart.

## Hard rule: use what exists, don't wrap it (Erik, 2026-11-06)

Erik: "stop overcomplicating ... if someone else has packaged something for
NixOS you probably don't have to wrap it". Agents here keep writing wrappers,
helper scripts, merge scripts and custom tools around things that already
work. Don't.

- **Use the upstream package, module and UI as they are.** If nixpkgs, a
  NixOS/Home Manager module or the project's own flake packages it, use that
  directly. If the tool ships its own login page, dashboard, CLI flag or config
  option for the job, use that, not a script of your own.
- **No wrapper scripts, shims or helper CLIs** unless there is no other way to
  get it working, and say why in a comment. "Nicer UX" is not a reason.
- **The smallest change that works.** One config option beats a module; a
  module beats a script; a script beats a new service. Delete scaffolding you
  turn out not to need.
- Before building anything, check: does upstream already do this? Search
  nixpkgs (`nix search nixpkgs X`), the Home Manager options and the tool's
  docs first.

## Critical: This is a NixOS Configuration

**Everything must be done the Nix way.** This is a declarative NixOS configuration — no imperative steps allowed.

### Nix Best Practices

- **Always use Nix-native approaches** — If you're unsure how to do something in Nix, search online first.
- **LLMs hallucinate about Nix** — Nix has limited training data, so always double-check online.
- **Search before acting** — Use the web to find how Nix users solve problems. There likely already exists a declarative solution.
- **No imperative commands** — Avoid `systemctl enable`, `systemctl start`, `pip install`, etc. Use Nix options instead.
- **When in doubt, search** — If you don't know the Nix option for something, search for it.
- **Never leave Nix `result` symlinks** — Do not run `nix build` in a way that creates `./result`. Use `nix build --no-link ...` or `nix build --dry-run ...` for checks, and delete any accidental `result` symlink before yielding.

### Rebuilds and Applying Changes

- **Agents are allowed to run a real rebuild** when Erik asks to apply, switch, rebuild, or otherwise validate a NixOS/Home Manager change on the machine. This is the correct way to activate the declarative config; it is not the same as ad hoc imperative service/package mutation.
- **Use the `rebuild` command for real rebuilds.** Do not bypass it with raw `nixos-rebuild`, `home-manager switch`, or hand-written `nh os ...` commands unless Erik explicitly asks for that.
- `rebuild` is a real executable on `PATH`, defined in `modules/home-manager/fish.nix` as `rebuildScript`. It is intentionally a Fish script containing Erik's rebuild code. If the behavior matters, read that file instead of guessing what the command does.
- `rebuild` with no arguments defaults to `switch`. Pass arguments through when needed, e.g. `rebuild test`, `rebuild boot`, or `rebuild switch`.
- **On the PC, `rebuild` runs `nixos-remote-switch`**: deploy guards (refuses a checkout behind origin/main or missing the last deploy), evaluation here (one whole-system evaluation at a time under a lock, ~2 minutes), uncached builds on the homelab builder, then activation. `rebuild --remote` evaluates and builds on the homelab instead; `rebuild dry-build` shows what would be built. `rebuild --local` (plain nh, no guards) is Erik's fallback, not for agents.
- After changing this NixOS/Home Manager configuration, always run a real rebuild with `rebuild` before yielding unless Erik explicitly says not to apply the change.
- After updating a shared flake input, build and cache both host closures and run `rebuild` on **both PC and Framework**. Do not stop after updating the lock file or rebuilding only one host.
- Changes to **any of Erik's own software consumed as a flake input** are not finished until deployed to every machine that uses it. Push the software change, update only its relevant flake input(s), build/cache the affected host closures, rebuild each affected machine, and verify activation. Do not perform a full flake update unless requested; do not stop at a source commit or leave deployment for the nightly job.
- Keep `t3code-src` tracking `github:ErikFrankling/t3code/erik/main`. Ship fork changes to the latest `erik/main`, then run `nix flake update t3code-src` and rebuild both hosts. Do not replace the branch URL with a commit pin.

### Hard Rule: Pull From a Binary Cache, Do Not Compile (Erik, 2026-10-08)

**If a rebuild is compiling something, that is probably a mistake.** Packages
must come from a binary cache almost always. A rebuild that takes a long time
is a bug to analyze, not something to wait out.

- **Before a real rebuild after any input change, check what would build
  locally:** `rebuild dry-build` (or `nix build --dry-run .#nixosConfigurations.<host>.config.system.build.toplevel`)
  and read the "will be built" list. Ignore trivial entries (wrappers, units,
  fish completions, fhsenv/bwrap shells, repacked upstream binaries). For every
  real compile, find out why it misses the cache and fix that first.
- **Usual causes of a cache miss:** an input with `inputs.nixpkgs.follows`
  whose own cache was built against a different nixpkgs; an override or overlay
  on a cached package; a package taken from `nixpkgs_master` before Hydra built
  it; an unfree package (never cached, but those are binary repacks).
- **Never compile a browser, Electron, a compiler toolchain, or anything of
  that size.** If one shows up in the build list, stop and change the config
  (pin back, drop the override, use the input's own nixpkgs) until it is
  fetched.
- **Local builds are the exception**, acceptable only for:
  - Erik's own forks and projects (t3code fork, erikshell, time, nvim, ...)
  - Coding harnesses Erik wants on the cutting edge, and only when no cache
    has the latest release yet. Check first: if nixos-unstable or a cached
    flake already has the same version, use that instead.
- **A local build must actually succeed.** Build it on its own
  (`nix build --no-link ...`) before the real rebuild, so a failure does not
  cost a full rebuild cycle.
- **Low disk makes everything rebuild.** `min-free` is 10 GiB; below that Nix
  garbage-collects during the build and deletes fresh unrooted outputs, so
  failed attempts start from scratch. Check `df -h /` before a big update and
  tell Erik if it is nearly full.

### Automatic Daily Updates (Erik, 2026-10-14)

The machines update themselves; nothing compiles on them.

- **01:00, PC:** `nix-nightly-prebuild.timer` runs `nix-nightly prebuild`, no
  agent: it updates every input except `t3code-src` and the pinned downloads
  (`packages/*.toml`, next section) in its own clone and builds both closures on the homelab (110 minutes at most), so slow compiles
  are done and failures are known before the session starts. Result in
  `~/.local/state/nix-nightly/prebuild/result`.
- **03:00, PC:** `nix-nightly.timer` starts a T3 Code session in its own clone
  (`~/.local/state/nix-nightly/dotfiles`). It takes the prebuild's lock
  (`nix-nightly update`), builds the `pc` and `framework` closures on the
  homelab build server (`nix-nightly build`), repairs breakage following the
  `nix-update-doctor` skill, and pushes to `main` only when both closures are
  built. **No hard time limit, but a 50-minute checkpoint** (Erik, 2026-10-25):
  at 50 minutes a message tells the session to find out why it takes long
  (a big update that ships, or waste), act on it, and notify Erik with the
  cause. It is never interrupted.
- **04:00, PC:** `t3code-fork.timer` starts a second session (same checkpoint) that
  rebases the T3 Code fork onto the newest upstream nightly, refreshes
  `t3code-src` and its pnpm hash, builds, pushes and publishes the phone
  update. **No human ever attends it** (Erik, 2026-10-27): Erik writes none of
  the fork's code, so every rebase, conflict resolution, test, emulator check
  and release is the agent's, however big. It never stops with "not safe
  unattended" and never asks Erik; a job too big for one session continues in
  a follow-up session it starts itself (nix-update-doctor skill, "T3 Code fork
  job"), with the old build kept live meanwhile. Erik hears only the result.
- **06:00, each machine:** `auto-update.timer` (user unit) pulls `main` and
  fetches the system with `--max-jobs 0`, then activates it in a separate
  system unit (`auto-update-switch-*`). Uncommitted or unpushed work in
  `~/.dotfiles` is first committed and pushed by a headless Claude session
  (`dotfiles-sync` skill). The laptop only runs on mains power on the home LAN.
- **07:00, PC:** `systems-check.timer` starts a second T3 Code session
  (`systems-check` skill, clones in `~/.local/state/systems-check/`). It runs
  `systems-check status`, checks that the pc, the framework (`ssh framework`,
  through the Proxmox Tailscale node) and the homelab (Flux, pods, cache,
  certificate) are in working order, repairs what is not, and sends Erik one
  notification (`systems-check report`). A 10:00 watchdog notifies if no
  report arrived.
- **Always, PC:** `health-watch.timer` reads the Gatus health checks
  (homelab repo, `kubernetes/homelab/config/gatus/config.yaml`; page at
  `http://192.168.50.100:18080`) and the firing alerts in the homelab's
  Alertmanager (homelab repo, `docs/observability.md`) every 2 minutes. A
  check that keeps failing or is flaky, or an alert labelled
  `session="true"`, starts a repair session on Sonnet (systems-check skill,
  "Incident procedure"; T3 Code, or headless `claude` when T3 Code is down).
  At most one an hour and six a day; log in
  `~/.local/state/health-watch/incidents.log`. Erik is notified only when a
  session gives up or the day's sessions are used up while something still
  fails. `health-watch --dry-run` shows what it sees and would do.
- **Logs and metrics:** every pc and framework journald entry, host metrics
  and localhost-only health probes go to the homelab through Grafana Alloy
  (`modules/nixos/observability`); Grafana at
  `https://grafana.erikfrankling.duckdns.org`. Programs that speak OTLP send
  to `http://127.0.0.1:4318` on either machine.
- **Planned outages:** before taking something down on purpose (restarting
  T3 Code, a homelab pod, a reboot), run
  `health-watch maintenance MINUTES "reason" [key-regex]`, e.g.
  `health-watch maintenance 5 "restart t3code for v0.1.1" t3code`. Matching
  Gatus checks (`group/name`), alerts (`alert/<alertname>/<label values>`)
  and monitors (`monitor/gatus`, `monitor/alertmanager`), default all, are
  ignored until the window ends (alerts for 10 more minutes), and Gatus
  failures from inside it never count, so no repair session starts.
  `health-watch maintenance` lists the open windows.
  **This includes every deploy that changes a live route or service**
  (a Flux/homelab push, a cutover, a client/server version swap): open a
  window of at least 15 minutes *before* pushing, e.g.
  `health-watch maintenance 15 "time v2 cutover" time`. The 2026-10-21 time-v2
  cutover skipped it and started a repair session. As a second net, an alert
  must have been firing 10 minutes before health-watch starts a session.
- **The cache** is `https://nix-cache.erikfrankling.duckdns.org`, the build
  server's own store (homelab repo, `docs/nix-builder.md`). `ssh nix-builder`
  reaches it from the PC.
- **The contract:** whatever is on `main` is built and cached. A push to `main`
  that the homelab has not built makes the 06:00 update stop with a
  notification until the next nightly build catches up. That is harmless for
  ordinary config edits; for anything that needs a real compile, run
  `nix-nightly build` from a clean checkout on the PC before pushing.
- Code: `modules/nixos/auto-update.nix` (cache, 06:00 job),
  `modules/home-manager/auto-update/` (nightly job, both skills).
- Logs: `journalctl --user -u auto-update`, `~/.local/state/auto-update/`,
  `~/.local/state/nix-nightly/`, and the nightly thread in T3 Code.

### Every Dependency Updates Daily (Erik, 2026-12-29)

- **Look for a maintained flake first:** llm-agents.nix, then the maker's own
  flake, then nixpkgs. Check that it is the same program, how many days it lags
  behind releases, and who keeps it. A flake input updates every night by itself.
- **No good flake: add it to nvfetcher.** Never write a version and hash by hand.
  1. `packages/NAME.toml` says where the newest version is and what to download
     (copy a neighbour; one file per program, all its platforms in it).
  2. `nix run nixpkgs#nvfetcher -- -c packages/NAME.toml -o packages/_sources/NAME`,
     and commit what it writes. Never edit `packages/_sources`.
  3. `packages/NAME.nix` takes `version` and `src` from there, and `flake.nix`
     lists it under `packages`, so the nightly can build it by itself.
- **Never pin a hash on an address that always serves the newest file**, unless
  it is in a `packages/*.toml`: the pin breaks at the next release.
- **Held back on purpose** (patched source, live service, boot loader, a model):
  a comment at the pin with the reason and when to look again.
- **Check that a new one is covered:** a flake input is in `flake.lock` with no
  tag or commit in its URL. For a `packages/NAME.toml`, put an older version in
  both files of `packages/_sources/NAME`, commit, run `nix-nightly pins` on the PC
  and see `pins: NAME old -> new`; then drop that commit. `FAILED` means it is
  not covered.

---

## Understanding the Config

Nix is very hard for LLMs — patterns and idioms vary widely. When unsure or starting a new task, read existing files in this config to understand how things are structured.

### Good Files to Read First

| File                                        | Why                                               |
| ------------------------------------------- | ------------------------------------------------- |
| `flake.nix`                                 | Shows inputs, outputs, specialArgs, multiple pkgs |
| `hosts/pc/configuration.nix`                | Host config pattern with imports                  |
| `modules/nixos/default.nix`                 | How shared modules are imported                   |
| `modules/home-manager/hyprland/options.nix` | Example of `mkOption` definitions                 |
| `hosts/pc/home.nix`                         | Home-manager module structure                     |

### Common Patterns

#### Module with enable option:

```nix
{ config, pkgs, lib, ... }:

{
  options = {
    myModule.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };

  config = lib.mkIf config.myModule.enable {
    # module contents
  };
}
```

#### Host imports with disabled modules:

```nix
imports = [
  ../../modules/nixos/desktop.nix
  # ../../modules/nixos/ollama.nix    # Was using this before, disabled for now
  # ../../modules/nixos/vm-host.nix   # Tried this, didn't work
];
```

#### Passing special args through layers:

```nix
# In flake.nix
specialArgs = {
  inherit inputs username otherPkgs;
};

# In host config
home-manager = {
  extraSpecialArgs = {
    inherit inputs username otherPkgs;
  };
};
```

#### Using multiple nixpkgs:

```nix
{ otherPkgs, ... }:
{
  environment.systemPackages = [
    otherPkgs.pkgsStable.somePackage
    otherPkgs.pkgsMaster.anotherPackage
  ];
}
```

---

## Git Protocol

**Commit and push your own work without being asked.**

If Erik asked for a change to this config, finishing it includes committing
and pushing. Do not stop and ask for permission to commit — a change sitting
uncommitted is not done, and on a multi-machine setup it cannot reach the
other hosts at all.

- Commit the files your task actually touched, in one focused commit
- Push it
- Do not sweep unrelated modified files into your commit. If the working tree
  has other in-progress work, leave it alone and say so
- Never commit `.claude/worktrees/` or other agent scratch directories
- Still never commit secrets in plaintext; sops-encrypted files are fine
- Pulling and fetching still need to be asked for, since they can clobber
  local work
- Exception: when `rebuild` refuses because `~/.dotfiles` is behind `origin/main`,
  run `git -C ~/.dotfiles pull --rebase --autostash` (it keeps everyone's
  uncommitted work), or deploy a clean worktree of `origin/main` with
  `nixos-remote-switch switch <dir>`. Never deploy a checkout that is behind:
  it rolls back what other sessions already shipped.
- `rebuild` deploys the dotfiles checkout you run it from (a clone or worktree),
  else `~/.dotfiles`. For agents it does not `git add -A`: commit your files
  first. It also refuses a checkout that lacks the commit this machine last
  deployed through `rebuild`, and serializes activations under a lock.
  Overriding is for Erik only (`NIXOS_REMOTE_SWITCH_FORCE=1`).

---

## Temporary Files

- **Create temp files in the working directory** — never in `/tmp`
- **Always delete temp files when the task is done**
- Examples of acceptable temp files:
  - Test scripts
  - Command output files (e.g., `cat somefile > output.txt`)
- Clean up after use

---

## NixOS Configuration Structure

### File Structure Overview

```
.dotfiles/
├── flake.nix                 # Main flake file, defines inputs and outputs
├── hosts/                    # Per-host configurations
│   ├── pc/                   # Desktop machine
│   │   ├── configuration.nix
│   │   ├── home.nix
│   │   └── hardware-configuration.nix
│   ├── framework/            # Laptop
│   ├── vm/                   # VM
│   └── wsl/                  # WSL
└── modules/
    ├── nixos/                # NixOS system modules
    │   ├── default.nix       # Imports all shared modules
    │   ├── secrets.nix       # SOPS age secrets
    │   ├── hyprland.nix
    │   ├── desktop.nix
    │   └── ...
    └── home-manager/         # Home-manager user modules
        ├── hyprland/
        │   ├── default.nix
        │   └── options.nix  # Custom options for host-specific overrides
        └── ...
```

### How It Works

#### 1. Flake Inputs (flake.nix)

The flake defines multiple nixpkgs instances:

- `nixpkgs` (nixos-unstable) — main/default
- `nixpkgs_master` — master branch
- `nixpkgs_stable` — release-25.05

These are passed to hosts via `otherPkgs` special arg.

#### 2. Host Configuration (hosts/\*/configuration.nix)

Each host imports:

- Its own `hardware-configuration.nix` (from `nixos-generate-config`)
- The shared modules directory via `../../modules/nixos`
- Host-specific modules

Modules are imported and **left commented out when not in use**, not deleted. This preserves the history of how something was configured.

#### 3. Shared Modules (modules/nixos/default.nix)

This file imports all shared modules that apply to all hosts. It's the central hub.

#### 4. Per-Host Options

Options are exposed via `options.nix` files in module subdirectories (e.g., `modules/home-manager/hyprland/options.nix`). These define `mkOption` types that hosts can override.

**You don't need to expose options for everything** — only for things that differ between hosts. Many modules just work without options.

#### 5. Secrets Handling

Secrets use **SOPS with post-quantum age** (Erik, 2026-12-03, after the
industry warning on RSA/ECC: "let's switch to post quantum"):

- Recipients are `age1pq1...` (hybrid ML-KEM-768 + X25519, `age-keygen -pq`),
  `&pq` in `.sops.yaml`. Never add a plain X25519 `age1...` recipient to a file:
  sops wraps the data key once per recipient, so one X25519 recipient makes the
  whole file as weak as X25519. Both repos are public; the history before
  2026-12-03 holds X25519 ciphertext, so secrets from then count as exposed.
- Hosts read the identity from `/var/lib/sops-nix/key.txt`
  (`modules/nixos/secrets.nix`); for editing it is in
  `~/.config/sops/age/keys.txt`. A new machine gets a copy of that file.
- Secrets defined in `sops.secrets` attribute set
- Encrypted files live in `hosts/*/secrets/secrets.yaml`

Example from pc/configuration.nix:

```nix
sops.secrets.syncthing-cert = { };
sops.secrets.kth-password = {
  owner = username;
};
```

#### 6. Keeping Old Modules

**Never delete unused modules.** Keep them:

- Commented out in imports
- With options left commented (or with explanatory comments)

This lets you:

- Look back and see how you configured something before
- Re-enable things quickly without searching git history
- Understand the evolution of your setup

Example pattern:

```nix
imports = [
  ../../modules/nixos/desktop.nix
  # ../../modules/nixos/ollama.nix    # Was using this before, disabled for now
  # ../../modules/nixos/vm-host.nix   # Tried this, didn't work with my setup
];
```

#### 7. Multiple nixpkgs Instances

The flake creates three package sets:

- `pkgs` — nixos-unstable (default)
- `pkgsMaster` — master branch
- `pkgsStable` — release-25.05

Access in modules via `otherPkgs.pkgsMaster`, etc.

Example usage in a module:

```nix
{ otherPkgs, ... }:
{
  # Use stable for something specific
  environment.systemPackages = [ otherPkgs.pkgsStable.somePackage ];
}
```

### Module Patterns

#### Basic Module Structure

```nix
{ config, pkgs, lib, ... }:

{
  options = {
    myModule.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };

  config = lib.mkIf config.myModule.enable {
    # module contents
  };
}
```

#### Importing into Host

```nix
# In hosts/pc/configuration.nix
imports = [
  ../../modules/nixos/some-module.nix
];
```

#### Overriding Options

```nix
# In hosts/pc/configuration.nix
myModule.enable = true;
someOption = "custom-value";
```

### Best Practices

1. **Never delete old modules** — comment them out instead
2. **Comment disabled options** — explain why something is disabled
3. **Use SOPS for secrets** — never commit plain secrets
4. **Keep hardware-configuration.nix** — generated by nixos-generate-config
5. **Test with `--dry-run`** before applying

---

### Hyprland is configured in Lua (since 0.57, 2026-11-02)

Hyprland 0.57 has no hyprlang: it reads only `~/.config/hypr/hyprland.lua` and would generate a default config without it. `wayland.windowManager.hyprland.settings` takes `monitor`, `workspace_rule`, `window_rule`, `layer_rule`, `bind` and `config`. `hyprctl dispatch` takes Lua (`hl.dsp.window.move({ workspace = "name:agent", follow = false, window = "address:0x..." })`), `hyprctl keyword` is gone (`hyprctl eval`), `name:` refuses a number (`workspace = "5"`), and every bind needs a `description`, because the shell's keys sheet reads it.

### Test compositors

Start a test Hyprland with `LIBSEAT_BACKEND=none` and your own `-c` config. With a seat it rewrites the systemd user manager's environment and removes `DISPLAY` when it exits. Never run a generated `hyprland.lua` as it is: it starts Erik's apps and its shutdown hook stops `hyprland-session.target`.

## Local LLM System Overview

### CPU Offload Policy (Erik, 2026-09-19)

Do not run large LLMs partially or fully on the CPU on this desktop. They make
the machine lag and retain too much RAM. Large models must fit fully on the GPU
with safe desktop headroom, or be excluded from the local setup and benchmarks.
Small, genuinely lightweight CPU models are acceptable. Do not leave a large
model resident in CPU RAM between requests or experiments. This supersedes the
historical partial-offload examples below; those are measurements, not current
deployment recommendations.

GPU-resident models may remain loaded for longer when safe desktop VRAM
headroom is preserved. There is no requirement to unload after every request.
The concern is persistent system-RAM use competing with browsers and builds,
causing swapping or OOM. Prefer GPU residency; unload RAM-heavy models after
use and measure host RAM separately because GPU offload does not eliminate it.

### The Problem

The local LLM server runs on a desktop shared with Hyprland (the compositor). GPU VRAM is a shared resource — if the LLM uses too much VRAM, it will conflict with Hyprland and crash the entire system.

### Hardware

- **GPU**: AMD RX 7900 XT (20GB VRAM actual)
- **Safe VRAM budget**: ~15-16GB for model weights (leaves ~4-5GB for Hyprland)

---

## VRAM Testing Methodology

### The Approach

1. **Start conservative**: Always begin with 4096 context to verify model loads without crashing
2. **Test with simple request**: Send a minimal request (`hi`) to trigger model initialization
3. **Check VRAM after first request**: Once a model has successfully served a request, VRAM becomes very stable
4. **Increase context gradually**: If VRAM is at ~19.6-19.8GB used with 0.2-0.4GB free, the system is stable - you can try higher contexts
5. **Watch for the crash threshold**: If VRAM hits ~19.9GB with almost no free space, the next context increase will likely crash Hyprland

### The VRAM Script

Use `/home/erikf/.dotfiles/bin/vram-check` for quick VRAM readings in GB:

```bash
/home/erikf/.dotfiles/bin/vram-check
# Output: VRAM: 19.6GB / 20.0GB (0.4GB free)
```

This is easier to read than raw `rocm-smi` output.

### Key Insight

**Once a model serves a request successfully, VRAM usage stabilizes.** The goal is to find the maximum context where:

- VRAM used is ~19.6-19.8GB
- Free space is ~0.2-0.4GB
- System runs for hours without crashing

If you push too far (e.g., 19.9GB used, 0.0GB free), Hyprland will crash on the next model load or request.

### Example: Finding the limit

| Model | Quant  | Size   | 128k VRAM | 192k VRAM | 256k VRAM        |
| ----- | ------ | ------ | --------- | --------- | ---------------- |
| Opus  | IQ4_XS | 14.7GB | 15.1GB    | 19.7GB    | 19.9GB (crashed) |

- 192k context with 19.7GB used (0.3GB free) is stable
- 256k context with 19.9GB used (0.0GB free) crashed Hyprland

---

## Workflow: Adding or Modifying Models

Follow this checklist **every time** to avoid crashing the system:

### Step 1: Choose Model Size

- Check model weights size on HuggingFace
- Target: **~15-16 GB** quantization
- Examples:
  - Qwen3.5-27B IQ4_NL = 14.6GB ✓ (safe)
  - Qwen3.5-27B Q4_K_M = 16.5GB ✓ (safe but tight to fit large ctx)
  - Qwen3.5-35B-A3B UD-IQ4_NL = 17.8GB ✓ (very tight for big ctx moe has no effect on vram useage still a lot of vram)

### Step 2: Prepare System

```bash
# Kill any running llama-servers first
pkill -f llama-server

# Check VRAM is free (should show ~3-4GB used by Hyprland only)
rocm-smi --showmeminfo vram
```

### Step 3: First Run - 4096 Context

- ALWAYS start with `-c 4096` in config
- This uses less VRAM for KV cache
- Do NOT use 128k on first run

### Step 4: Test and Verify

```bash
# Make request
curl -s -X POST http://localhost:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model": "your-model", "messages": [{"role": "user", "content": "Hi"}], "max_tokens": 20}'

# Check VRAM after model loads
rocm-smi --showmeminfo vram
```

### Step 5: Evaluate VRAM Usage

**Key insight**: Once a model has successfully served a request, VRAM usage becomes very stable. The goal is to maximize context while keeping VRAM tight (~19.8GB used, ~0.2GB free) without crashing.

- **Safe**: Used VRAM ≤ 18GB (~3GB+ free for Hyprland)
- **At Risk**: Used VRAM 18-19GB (tight, monitor closely)
- **Target**: Used VRAM ~19.8GB with ~0.2GB free (maximum utilization, stable)
- **Crash Risk**: Used VRAM > 19.9GB (will conflict with Hyprland)

**Testing approach**:

1. Start with 4096 context (uses less VRAM)
2. Test with a simple request (`hi`)
3. Check VRAM after model loads and request completes
4. If stable (~19.8GB used), increase context in steps
5. Goal: stretch context as far as possible without crashing

### Step 6: Only If Safe - Increase Context

If VRAM is safe (~15-16GB used), you can:

1. Update config to use `-c 131072` (128k context)
2. Rebuild and test again
3. Re-check VRAM

---

## Quick Reference

| Context | Approx KV Cache Overhead |
| ------- | ------------------------ |
| 4096    | ~1GB                     |
| 32768   | ~4GB                     |
| 65536   | ~8GB                     |
| 131072  | ~16GB                    |
| 192000  | ~17GB                    |
| 262144  | ~18GB                    |

---

## If System Crashes

1. Wait for GPU to cool down (memory clears on reboot)
2. On next boot, start with 4096 context
3. Check model size - may need smaller quantization
4. If problems persist, the model is too large for this GPU

---

## Hard Rule: Quantization

**Only use 4-bit or higher quantizations.** Never use 2-bit or 3-bit quants (IQ2, IQ3, etc.).

- Allowed: Q4_0, Q4_1, Q4_K_S, Q4_K_M, IQ4_NL, IQ4_XS, etc.
- Forbidden: IQ2_XXS, IQ2_XS, IQ2_S, IQ2_M, IQ3_XXS, IQ3_XS, IQ3_S, IQ3_M, etc.

This ensures quality is preserved. Even "Q4_K_S" or "IQ4_XS" (smaller 4-bit variants) are acceptable.

**Exception (Erik, 2026-08-17): Unsloth UD dynamic 3-bit (UD-Q3_K_XL) is
allowed when 4-bit weights + mmproj cannot fully fit the GPU.** CPU-offloaded
layers halve decode speed; for Qwen3.8-27B with vision the choice was 3-bit
fully on GPU over 4-bit at half speed. Naive 3-bit (plain Q3_K/IQ3) remains
forbidden — the exception is only for Unsloth's dynamic UD variants, and the
quality cost should be measured with a `time reclassify` A/B when it matters.

---

## Current Models (RX 7900 XT - 20GB VRAM)

All tested and working at 192k context:

| Model               | Quant               | Size   | VRAM @ 192k | Notes            |
| ------------------- | ------------------- | ------ | ----------- | ---------------- |
| Qwen3.5-27B         | IQ4_NL (Unsloth)    | 14.6GB | 19.6GB      | Base model       |
| Qwen3.5-27B Opus    | IQ4_XS (imatrix)    | 14.7GB | 19.7GB      | Claude distilled; file deleted, llama-swap serves the heretic-v2 Q4_K_S (15.6GB) |
| Qwen3.5-35B-A3B MoE | UD-IQ4_NL (Unsloth) | 17.8GB | 19.0GB      | 3B active params |
| Qwen3.8-27B vision  | IQ4_XS (Unsloth)    | 15.7GB | see note    | + mmproj-F16 0.9GB; file deleted, llama-swap serves UD-Q3_K_XL (13.4GB) |

**On disk (2026-11-12):** only the model files `modules/nixos/llama-swap.nix`
references are kept in `/mnt/data/ai-models/llama-cpp/models`. Erik had every
model that nothing referenced deleted (GLM-4.7-Flash, Magistry, magnum,
gemma-4-26B, Qwen3-Coder-30B, the spare quants and mmproj files, the Ollama
and vLLM caches, one-off TTS benchmark caches). Keep it that way: a model you
download for a test and do not wire into the config, delete when the test is
done. Download again from Hugging Face when needed; the table above is test
history.

**Qwen3.8-27B (tested 2026-08-15):** weights + mmproj = 16.6GB, which is over
the usual budget, so it runs with **60 of 65 layers on GPU** (5 on CPU) at
`-c 40960`, `-ub 256`, q8_0 KV → 19.5GB used, 0.5GB free, 15.3 tok/s, stable
across batched multi-image vision requests. Full offload (999 layers) hits
19.9GB at 4k context — crash band — so partial offload is the trade that buys
context and vision. Its hybrid attention keeps KV at ~32KB/token (q8_0): 16 of
64 layers hold KV, so context is cheap and the weights are the bottleneck.
Vision adds ~0.3GB after the first image; `-ub 256` keeps the encode buffer
small. Reasoning must be capped (`--reasoning-budget 2048`) or the model can
spend an entire completion budget thinking and return zero content. Serves the
time tracker via aliases `time-vision`/`time-text` (same model on purpose —
distinct models would thrash swaps).

**Context testing results:**

- 192k: ✓ stable for all models
- 256k: works but 19.9GB used (too tight, crashed Hyprland)
- 320k: crashed Hyprland

**VRAM target**: ~19.6-19.8GB used with 0.2-0.4GB free is optimal.

---

## Monitoring Commands

```bash
# Check VRAM usage
rocm-smi --showmeminfo vram

# Watch VRAM in real-time
watch -n 1 rocm-smi --showmeminfo vram

# Check running llama processes
pgrep -a llama
```

---

## Bash Commands

**NEVER run commands that may hang indefinitely.** This includes:

- Commands with backgrounding (`&`) that you need to check with `sleep` after
- Interactive commands or commands waiting for input
- Commands that start background processes you then try to terminate

If you need to run a background process, use `nohup ... &` with proper timeout, or avoid checking the result.
