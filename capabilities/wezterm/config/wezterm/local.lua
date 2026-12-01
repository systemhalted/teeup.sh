-- ~/.config/wezterm/local.lua - machine-specific WezTerm settings.
-- Return a table. Everything is optional. This file is yours; teeup ships it
-- once with every entry commented out and never touches it again.
-- Uncomment this line if you use home in the workspace paths below.
-- local home = os.getenv("HOME")
return {
  -- Font size for this machine. The family itself comes from
  -- `teeup install font <name>`, so it is not set here.
  -- font_size = 13.0,

  -- Quick-switch workspaces: the leader key (CTRL+Space) plus the single
  -- letter in `key` jumps straight there, and leader then `s` lists them in
  -- a fuzzy picker, with every other open workspace after them. If a
  -- workspace is not open yet, WezTerm creates it in `cwd`.
  -- workspaces = {
  --   { key = "e", name = "work", cwd = home .. "/Work" },
  --   { key = "p", name = "personal", cwd = home .. "/Personal" },
  -- },

  -- Extra Cmd+Click patterns, appended to WezTerm's defaults and teeup's
  -- GitHub shorthand rule. Issue-tracker rules belong here, not in the repo.
  -- hyperlink_rules = {
  --   { regex = [[\b(PROJ-\d+)\b]], format = "https://example.atlassian.net/browse/$1" },
  -- },

  -- Anything else: raw WezTerm config keys, set directly on the config
  -- object after everything above, so they win over every teeup default.
  -- Use this for a setting with no dedicated override of its own -- see
  -- https://wezfurlong.org/wezterm/config/lua/config/ for the full list.
  -- config = {
  --   check_for_updates = false,
  -- },
}
