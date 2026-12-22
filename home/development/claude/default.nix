# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2025 Brian McGillion
#
# Claude Code CLI configuration
#
# Deployed as a mix of read-only nix-store symlinks (statusline script,
# user-level CLAUDE.md) and a nix-seeded *writable* settings.json.
# To update: edit these files, run `nix fmt && sudo nixos-rebuild switch`.
#
# Plugin/skill management (nix is the source of truth for what is *available*):
# - `thirdPartyMarketplaces` are registered by the claude-plugin-sync user
#   service (NOT on activation — it needs the network, and blocking activation
#   on it delayed the login screen by ~75s every boot).
# - `availablePlugins` are all installed and updated by that service, so every
#   skill collection is on disk — a disabled plugin costs ZERO context.
# - Every available plugin is seeded ON except the few listed in
#   `disabledByDefault` (heavy or rarely-relevant outliers, enabled on-demand
#   via `/plugin`).
# - settings.json is seeded/merged (not symlinked) so `claude plugin enable
#   --scope user` (the `/plugin` UI) can flip skills on globally at runtime and
#   have it persist. Nix owns the static keys and the install list; the user
#   owns runtime enablement (their toggles survive rebuilds).
{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Marketplace-id helpers (right-hand side is the marketplace's *internal* name
  # from its .claude-plugin/marketplace.json, which plugin ids reference).
  official = name: "${name}@claude-plugins-official";
  tob = name: "${name}@trailofbits";

  # Third-party plugin marketplaces (GitHub repos).
  # Official marketplace (anthropics/claude-plugins-official) is built-in.
  thirdPartyMarketplaces = [
    "poemswe/co-researcher" # -> co-researcher-marketplace
    "trailofbits/skills" # -> trailofbits
    "multica-ai/andrej-karpathy-skills" # -> karpathy-skills
    "anthropics/skills" # -> anthropic-agent-skills
    "mattpocock/skills" # -> mattpocock
    "sjungling/claude-plugins" # -> sjungling-plugins
    "xenodium/emacs-skills" # -> xenodium-emacs-skills
    "cursor/plugins" # -> cursor-plugins
  ];

  # Plugins are ENABLED by default now — a well-written skill costs only its
  # ~40-180 tok description in the listing (the body loads on-invoke), so a broad
  # default is cheap on the 1M context and avoids the enable-and-reload friction.
  # Keep OFF only the heavy or rarely-relevant outliers (enable on-demand via
  # `/plugin`). `github` stays off because its Copilot MCP needs auth and the
  # `gh` CLI is used instead.
  disabledByDefault = [
    (official "plugin-dev") # only when authoring plugins/skills
    (official "pr-review-toolkit") # redundant with code-review/coderabbit
    (official "github") # Copilot MCP needs auth; gh CLI used
    # Superseded by the OAuth `context7` server in ../mcp-servers.nix.
    (official "context7")
    "building-secure-contracts@trailofbits" # blockchain — irrelevant here
    # 11-agent pipeline; also registers a 2nd serena MCP server per session.
    "zeroize-audit@trailofbits"
    "co-researcher@co-researcher-marketplace" # heavy; enable on-demand for research
  ];

  # Official-marketplace plugins to keep available (installed and, unless in
  # disabledByDefault, enabled).
  officialAvailable = map official [
    "context7"
    "serena"
    "github"
    "superpowers"
    "code-review"
    "code-simplifier"
    "feature-dev"
    "pr-review-toolkit"
    "claude-md-management"
    "agent-sdk-dev"
    "plugin-dev"
    "claude-code-setup"
    "security-guidance"
    "claude-security"
    "coderabbit"
    "skill-creator"
  ];

  # 36 Trail of Bits plugins (available-but-off; zero context while disabled).
  trailofbitsPlugins = map tob [
    "agentic-actions-auditor"
    "audit-context-building"
    "building-secure-contracts"
    "burpsuite-project-parser"
    "chrome-mcp-troubleshooting"
    "code-improver"
    "constant-time-analysis"
    "c-review"
    "culture-index"
    "devcontainer-setup"
    "differential-review"
    "dimensional-analysis"
    "dwarf-expert"
    "entry-point-analyzer"
    "firebase-apk-scanner"
    "fp-check"
    "gh-cli"
    "git-cleanup"
    "insecure-defaults"
    "let-fate-decide"
    "modern-python"
    "mutation-testing"
    "property-based-testing"
    "rust-review"
    "second-opinion"
    "semgrep-rule-creator"
    "semgrep-rule-variant-creator"
    "sharp-edges"
    "spec-to-code-compliance"
    "static-analysis"
    "supply-chain-risk-auditor"
    "testing-handbook-skills"
    "trailmark"
    "variant-analysis"
    "yara-authoring"
    "zeroize-audit"
  ];

  # Everything installed on activation (available on disk for instant
  # on-demand enable).
  availablePlugins =
    officialAvailable
    ++ [
      "co-researcher@co-researcher-marketplace"
      "andrej-karpathy-skills@karpathy-skills"
      "document-skills@anthropic-agent-skills" # bundles xlsx/docx/pptx/pdf
      "mattpocock-skills@mattpocock" # bundles handoff + more
      "technical-writer@sjungling-plugins"
      # Drives the running Emacs from the agent over emacsclient: /open, /dired,
      # /select, /highlight, /describe. Skills `load' their own elisp helpers at
      # call time, so no config.org change is needed. Bundles 5 macOS-only Xcode
      # skills that are inert on Linux.
      "emacs-skills@xenodium-emacs-skills"
      "pstack@cursor-plugins" # backnotprop/pstack has no Claude marketplace manifest
    ]
    ++ trailofbitsPlugins;

  # enabledPlugins seed: every available plugin listed, enabled unless it is in
  # disabledByDefault. Self-documenting — the settings file shows all available
  # plugins and their on/off state.
  enabledPluginsSeed = builtins.listToAttrs (
    map (id: {
      name = id;
      value = !(builtins.elem id disabledByDefault);
    }) availablePlugins
  );

  # Static settings keys owned by nix (nix always wins on rebuild).
  staticSettings = {
    statusLine = {
      type = "command";
      command = "bash ~/.config/claude/statusline-command.sh";
    };
    skillListingBudgetFraction = 0.03;
  };

  staticSettingsFile = pkgs.writeText "claude-settings-static.json" (builtins.toJSON staticSettings);
  enabledSeedFile = pkgs.writeText "claude-enabled-seed.json" (builtins.toJSON enabledPluginsSeed);

  # User-scope MCP servers managed by nix, from the shared catalog
  # (../mcp-servers.nix) so Claude Code and Copilot CLI cannot drift.
  mcpServers = lib.filterAttrs (_: server: server.claude or true) (
    import ../mcp-servers.nix { inherit (config.home) homeDirectory; }
  );

  # Registration test for one server. Reads the on-disk registry rather than
  # asking `claude mcp list`: that boots every MCP server to report status,
  # costing ~7s and one stray serena process per call — ~70s a sync across
  # these servers, to re-learn what .claude.json already states.
  mcpMissing =
    name:
    ''! jq -e --arg n ${lib.escapeShellArg name} '(.mcpServers // {}) | has($n)' "$CLAUDE_CONFIG_DIR/.claude.json" >/dev/null 2>&1'';

  # Build `claude mcp add` commands from the mcpServers attrset.
  mcpAddCommands = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: cfg:
      if cfg ? transport && cfg.transport == "http" then
        ''
          if ${mcpMissing name}; then
            claude mcp add --scope user --transport http ${lib.escapeShellArg name} ${lib.escapeShellArg cfg.url} 2>/dev/null || true
          fi
        ''
      else
        let
          args = lib.concatStringsSep " " (map lib.escapeShellArg cfg.args);
        in
        ''
          if ${mcpMissing name}; then
            claude mcp add --scope user ${lib.escapeShellArg name} -- ${lib.escapeShellArg cfg.command} ${args} 2>/dev/null || true
          fi
        ''
    ) mcpServers
  );

  # Servers registered by hand that nix should leave alone. Anything in user
  # scope that is neither declared in ../mcp-servers.nix nor listed here is
  # removed on rebuild.
  mcpUnmanaged = [ ];

  # `claude mcp add` is one-way: dropping a server from the catalog used to
  # leave its registration in ~/.config/claude/.claude.json forever. That is
  # worse than untidy — a stale stdio wrapper answers the MCP handshake and
  # advertises its full tool list without ever reaching the thing it fronts,
  # so it reports "connected" while every tool call fails at use time.
  mcpPruneCommand =
    let
      keep = lib.concatStringsSep "\n" (lib.attrNames mcpServers ++ mcpUnmanaged);
    in
    ''
      mcp_keep=${lib.escapeShellArg keep}
      mcp_config="$CLAUDE_CONFIG_DIR/.claude.json"
      if [ -f "$mcp_config" ] && jq empty "$mcp_config" 2>/dev/null; then
        while IFS= read -r mcp_name; do
          [ -n "$mcp_name" ] || continue
          if ! printf '%s\n' "$mcp_keep" | grep -qxF "$mcp_name"; then
            echo "claude-plugin-sync: removing undeclared MCP server $mcp_name"
            claude mcp remove "$mcp_name" --scope user 2>/dev/null || true
          fi
        done < <(jq -r '.mcpServers // {} | keys[]' "$mcp_config")
      fi
    '';

  pluginSyncScript = pkgs.writeShellApplication {
    name = "claude-plugin-sync";
    runtimeInputs = [
      pkgs.claude-code
      pkgs.jq
      pkgs.git
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      # systemd runs this without login-shell sessionVariables, so pin the
      # config dir explicitly — otherwise the claude CLI operates on
      # ~/.claude/ while this script writes ~/.config/claude/ (split-brain).
      export CLAUDE_CONFIG_DIR="$HOME/.config/claude"

      # Claude probes GitHub over SSH first, which pops a FIDO PIN dialog per marketplace.
      export CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1

      # A user unit cannot order after the system's network-online.target, so
      # wait for it here: every marketplace refresh fails silently when the
      # network is not up yet, leaving newly published plugins uninstallable.
      for _ in $(seq 60); do
        if systemctl is-active --quiet network-online.target; then break; fi
        sleep 1
      done

      target="$CLAUDE_CONFIG_DIR/settings.json"
      marker="$CLAUDE_CONFIG_DIR/.nix-plugins-seeded"
      mkdir -p "$(dirname "$target")"

      # Replace the legacy read-only nix symlink with a writable file.
      if [ -L "$target" ]; then
        rm -f "$target"
      fi

      # Snapshot the user's prior enable choices BEFORE installing. `claude
      # plugin install` auto-enables what it installs, so we must capture the
      # real intent here and re-assert it in the authoritative write below.
      prev='{}'
      if [ -f "$target" ] && jq empty "$target" 2>/dev/null; then
        prev="$(jq -c '.enabledPlugins // {}' "$target")"
      fi

      # Register marketplaces and install every available plugin (needs claude).
      # Installing puts each on disk so it is ready to enable on-demand; its
      # enable-state is fixed authoritatively afterwards, not by install.
      if command -v claude &>/dev/null; then
        for repo in ${lib.concatStringsSep " " thirdPartyMarketplaces}; do
          claude plugin marketplace add "$repo" 2>/dev/null || true
        done
        # `marketplace add` is a no-op once a marketplace is on disk — it does
        # NOT refresh the catalog. Without this pull, a plugin newly published
        # to an already-registered marketplace (including the built-in official
        # one) stays invisible and `plugin install` fails forever.
        claude plugin marketplace update 2>/dev/null || true
        for plugin in ${lib.concatStringsSep " " availablePlugins}; do
          if ! claude plugin list 2>/dev/null | grep -q "$plugin"; then
            claude plugin install "$plugin" 2>/dev/null || true
          fi
          claude plugin update "$plugin" --scope user 2>/dev/null || true
        done
        # Ensure nix-managed MCP servers are registered.
        ${mcpAddCommands}
        # Then drop any user-scope server nix no longer declares.
        ${mcpPruneCommand}
      else
        echo "claude-plugin-sync: claude not found, seeding settings only"
      fi

      # Authoritative settings write.
      #  - nix always owns the static keys (statusLine, skillListingBudgetFraction).
      #  - enabledPlugins:
      #      * first run / migration (no marker): the nix seed wins, giving the
      #        lean baseline and discarding install's auto-enable.
      #      * thereafter: seed provides defaults but the user's prior /plugin
      #        toggles (prev, snapshotted before install) win — so runtime
      #        enables persist across rebuilds, and newly-added plugins default
      #        to their seed value (off unless in enabledBaseline).
      base='{}'
      if [ -f "$target" ] && jq empty "$target" 2>/dev/null; then
        base="$(cat "$target")"
      fi
      # Preserve user toggles only once past the first-seed/migration run.
      usePrev=false
      if [ -f "$marker" ]; then
        usePrev=true
      fi
      jq -n \
        --argjson base "$base" \
        --argjson prev "$prev" \
        --argjson usePrev "$usePrev" \
        --slurpfile static ${staticSettingsFile} \
        --slurpfile seed ${enabledSeedFile} \
        '$base
         | .statusLine = $static[0].statusLine
         | .skillListingBudgetFraction = $static[0].skillListingBudgetFraction
         | .enabledPlugins = (if $usePrev then ($seed[0] + $prev) else $seed[0] end)' \
        > "$target.tmp"
      install -m 0644 "$target.tmp" "$target"
      rm -f "$target.tmp"
      touch "$marker"
    '';
  };
in
{
  home.file = {
    ".config/claude/statusline-command.sh" = {
      source = ./statusline-command.sh;
      executable = true;
    };

    # User-level memory: loaded in every session of every project (a project's
    # own CLAUDE.md wins on conflict). Read-only, so `/memory` and `#` cannot
    # edit it — change ./user-memory.md and rebuild.
    ".config/claude/CLAUDE.md".source = ./user-memory.md;
  };

  systemd.user = {
    services = {
      # Seed settings.json, register marketplaces, install available plugins,
      # register MCP servers. Deliberately NOT a home.activation entry: it
      # needs the network, and home-manager-brian.service is ordered before
      # systemd-user-sessions.service, so running it there held the login
      # screen back ~75s every boot while its marketplace refresh timed out.
      #
      # Timer-activated rather than WantedBy=default.target: this run takes
      # >2min, and home-manager starts *and waits on* every enabled user
      # service, so a directly-wanted unit fails activation on sd-switch's
      # post-reload timeout. A rebuild therefore does not re-sync — run
      # `systemctl --user start claude-plugin-sync` to pick up list changes now.
      claude-plugin-sync = {
        Unit.Description = "Sync nix-declared Claude Code marketplaces and plugins";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe pluginSyncScript;
        };
      };

      # Clean up ~/.claude.json.backup.* files Claude Code hardcodes to $HOME.
      # Upstream bug: https://github.com/anthropics/claude-code/issues/1455
      claude-backup-cleanup = {
        Unit.Description = "Clean up Claude Code backup file pollution in $HOME";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.findutils}/bin/find %h -maxdepth 1 -name '.claude.json.backup.*' -delete";
        };
      };
    };

    timers = {
      claude-plugin-sync = {
        Unit.Description = "Run the Claude Code plugin sync after login";
        Timer.OnStartupSec = "2min";
        Install.WantedBy = [ "timers.target" ];
      };

      claude-backup-cleanup = {
        Unit.Description = "Daily cleanup of Claude Code backup files";
        Timer = {
          OnCalendar = "daily";
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
