# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2022-2025 Brian McGillion
# XDG Base Directory specification compliance
#
# Enforces XDG Base Directory specification to keep $HOME clean and organized.
# Sets environment variables to encourage XDG-compliant applications.
#
# XDG directories:
# - XDG_CONFIG_HOME: ~/.config (application configuration)
# - XDG_DATA_HOME: ~/.local/share (application data)
# - XDG_STATE_HOME: ~/.local/state (application state: logs, history)
# - XDG_CACHE_HOME: ~/.cache (application caches)
# - XDG_BIN_HOME: ~/.local/bin (user executables, non-standard but useful)
#
# Configured applications:
# - aspell: Configuration and dictionaries
# - claude: Config directory (CLAUDE_CONFIG_DIR, upstream ignores XDG)
# - less: History file
# - wget: Configuration file
# - bash: History file
# - readline: Input configuration
#
# Usage:
#   features.system.xdg.enable = true;
#
# Enabled by default in: profile-common (applies to all systems)
#
# Benefits:
# - Cleaner home directory
# - Easier backup (know what to include/exclude)
# - Better separation of config, data, and cache
# - Consistent application behavior
#
# Note: Not all applications respect XDG variables.
# Additional configuration may be needed per-application.
{
  config,
  lib,
  ...
}:
let
  cfg = config.features.system.xdg;
in
{
  options.features.system.xdg = {
    enable = lib.mkEnableOption "XDG base directory compliance";
  };

  config = lib.mkIf cfg.enable {
    # NOTE: /etc/set-environment exports these alphabetically, so a variable
    # must never reference another ${XDG_*} variable — the reference would
    # expand to an empty string for names sorting before "X" (an empty PATH
    # element even puts $PWD on the search path). Use $HOME literals only.
    environment = {
      sessionVariables = {
        XDG_CACHE_HOME = "$HOME/.cache";
        XDG_CONFIG_HOME = "$HOME/.config";
        XDG_DATA_HOME = "$HOME/.local/share";
        XDG_STATE_HOME = "$HOME/.local/state";
        XDG_BIN_HOME = "$HOME/.local/bin";
        CLAUDE_CONFIG_DIR = "$HOME/.config/claude";
        # Keeps /plugin off SSH, which would prompt for the YubiKey.
        CLAUDE_CODE_PLUGIN_PREFER_HTTPS = "1";
        PATH = [ "$HOME/.local/bin" ];
      };
      variables = {
        # One line: aspell separates entries on ";" only, so the multi-line form
        # made the second key parse as "\npersonal" and aborted the whole file.
        # dict-dir is required by enchant's aspell provider (used by jinx in
        # Emacs), which otherwise looks inside plain pkgs.aspell -- no dicts.
        ASPELL_CONF = "dict-dir /run/current-system/sw/lib/aspell;per-conf $HOME/.config/aspell/aspell.conf;personal $HOME/.config/aspell/aspell.en.pws;repl $HOME/.config/aspell/en.prepl";
        LESSHISTFILE = "$HOME/.local/state/less/history";
        WGETRC = "$HOME/.config/wgetrc";
        HISTFILE = "$HOME/.local/state/bash/history";
        INPUTRC = "$HOME/.config/inputrc";
      };
    };
  };
}
