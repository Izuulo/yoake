-- Keyboard, mouse and touchpad (tsukiyo's: Caelestia's input.lua plus hypr-user.lua's flat mouse)
hl.config({
    input = {
        kb_layout          = "us",
        kb_options         = "caps:escape",
        numlock_by_default = false,
        repeat_delay       = 250,
        repeat_rate        = 35,
        focus_on_close     = 1,
        accel_profile      = "flat",
        sensitivity        = 0,
        touchpad = {
            natural_scroll       = true,
            disable_while_typing = true,
            scroll_factor        = 0.3,
        },
    },
    binds  = { scroll_event_delay = 0 },
    cursor = { hotspot_padding = 1 },
    gestures = {
        workspace_swipe_distance                 = 700,
        workspace_swipe_cancel_ratio             = 0.15,
        workspace_swipe_min_speed_to_force       = 5,
        workspace_swipe_direction_lock           = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new               = true,
    },
})

hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = 3, direction = "up", action = "special", workspace_name = "special" })
