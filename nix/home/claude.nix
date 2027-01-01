# Claude Code. ~/.claude stays a real directory for runtime state: credentials,
# sessions, projects, plugins, and caches. Hand-written config is linked from
# the repo; Claude Code writes settings.json through its link, so settings
# changed in Claude Code show up in git. herdr adds its own hook to
# settings.json and generates hooks/herdr-agent-state.sh; neither is tracked.
{ config, ... }:
let
  repo = "${config.home.homeDirectory}/.dotfiles/nix/config/claude";
  sharedSkills = "${config.home.homeDirectory}/.dotfiles/nix/config/agents/skills";
in
{
  home.file = {
    ".claude/CLAUDE.md".source = config.lib.file.mkOutOfStoreSymlink "${repo}/CLAUDE.md";
    ".claude/settings.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/settings.json";
    ".claude/statusline.sh".source = config.lib.file.mkOutOfStoreSymlink "${repo}/statusline.sh";
  }
  # Claude Code doesn't read ~/.agents/skills, so link the shared skills it
  # needs one by one: Elyx's (matching its Claude Code plugin) and Emil
  # Kowalski's design/motion skills (emilkowalski/skills).
  // builtins.listToAttrs (
    map
      (name: {
        name = ".claude/skills/${name}";
        value.source = config.lib.file.mkOutOfStoreSymlink "${sharedSkills}/${name}";
      })
      [
        # Elyx
        "elyx"
        "elyx-code"

        # Emil Kowalski (emilkowalski/skills)
        "animate-expo"
        "animation-vocabulary"
        "apple-design"
        "ask-emil"
        "ask-sonner"
        "break-ui"
        "choreograph"
        "emil-design-eng"
        "find-me-a-prompt"
        "fix-layout-shift"
        "gestures"
        "improve-animations"
        "learn-taste"
        "mobile-native"
        "pick-ui-library"
        "prototype"
        "ui-research"
        "write-swift"
      ]
  );
}
