-- This machine's monitors (from tsukiyo's hypr/local.lua). DP-3 is the main screen, DP-1 the side screen (portrait).
-- Anything else: its preferred mode, placed automatically.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
hl.monitor({ output = "DP-3", mode = "2560x1440@359.98", position = "0x984", scale = 1 })
hl.monitor({ output = "DP-1", mode = "2560x1440@240.08", position = "2560x0", scale = 1, transform = 3 })
