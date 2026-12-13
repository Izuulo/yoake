-- Finn's look from tsukiyo (Caelestia's general/decoration/animations/misc/group with hypr-vars.lua's overrides):
-- see-through blurred windows, a 2px border on the focused one. Caelestia took the colours from the wallpaper
-- scheme; Noctalia writes no compositor colours here (its templates are off), so they are fixed: the monochrome
-- scheme tsukiyo uses by default.
local c = {
    primary          = "c6c6c6",
    onSurfaceVariant = "ababab",
    inversePrimary   = "5f5f5f",
    surfaceContainer = "1a1a1a",
    onPrimary        = "404040",
    outline          = "757575",
    secondary        = "c6c6c6",
}
local active   = "rgba(" .. c.primary .. "ff)"
local inactive = "rgba(" .. c.onSurfaceVariant .. "11)"

hl.config({
    general = {
        layout          = "dwindle",
        allow_tearing   = false,
        gaps_workspaces = 20,
        gaps_in         = 5,
        gaps_out        = 10,
        border_size     = 2,
        col             = { active_border = active, inactive_border = inactive },
    },
    dwindle = {
        preserve_split = true,
        smart_split    = false,
        smart_resizing = true,
    },
    decoration = {
        rounding       = 15,
        rounding_power = 2,
        blur = {
            enabled           = true,
            xray              = false,
            special           = false,
            ignore_opacity    = true,
            new_optimizations = true,
            popups            = true,
            input_methods     = true,
            size              = 6,
            passes            = 2,
        },
        shadow = {
            enabled      = true,
            range        = 15,
            render_power = 4,
            color        = "rgba(" .. c.inversePrimary .. "10)",
        },
    },
    animations = { enabled = true },
    misc = {
        animate_manual_resizes       = false,
        animate_mouse_windowdragging = false,
        disable_hyprland_logo        = true,
        force_default_wallpaper      = 0,
        on_focus_under_fullscreen    = 2,
        allow_session_lock_restore   = true,
        middle_click_paste           = false,
        focus_on_activate            = true,
        session_lock_xray            = true,
        mouse_move_enables_dpms      = true,
        key_press_enables_dpms       = true,
        background_color             = "rgb(" .. c.surfaceContainer .. ")",
    },
    group = {
        col = {
            border_active          = active,
            border_inactive        = inactive,
            border_locked_active   = active,
            border_locked_inactive = inactive,
        },
        groupbar = {
            font_family       = "JetBrains Mono NF",
            font_size         = 15,
            gradients         = true,
            gradient_rounding = 5,
            height            = 25,
            indicator_height  = 0,
            gaps_in           = 3,
            gaps_out          = 3,
            text_color        = "rgb(" .. c.onPrimary .. ")",
            col = {
                active          = "rgba(" .. c.primary .. "d4)",
                inactive        = "rgba(" .. c.outline .. "d4)",
                locked_active   = "rgba(" .. c.primary .. "d4)",
                locked_inactive = "rgba(" .. c.secondary .. "d4)",
            },
        },
    },
    debug = { error_position = 1 },
})

-- Animation curves and speeds (Caelestia's)
hl.curve("specialWorkSwitch", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("emphasizedAccel", { type = "bezier", points = { { 0.3, 0 }, { 0.8, 0.15 } } })
hl.curve("emphasizedDecel", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("standard", { type = "bezier", points = { { 0.2, 0 }, { 0, 1 } } })

hl.animation({ leaf = "layersIn", enabled = true, speed = 5, bezier = "emphasizedDecel", style = "slide" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 4, bezier = "emphasizedAccel", style = "slide" })
hl.animation({ leaf = "fadeLayers", enabled = true, speed = 5, bezier = "standard" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 5, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "emphasizedAccel" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "standard" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4, bezier = "specialWorkSwitch", style = "slidefadevert 15%" })
hl.animation({ leaf = "fade", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "border", enabled = true, speed = 6, bezier = "standard" })
