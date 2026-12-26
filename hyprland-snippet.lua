-- Low-memory Wayland / QtQuick tuning
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QUICK_CONTROLS_STYLE", "Basic")

-- Autostart Quickshell (spawns the single persistent qs-shell-daemon automatically)
hl.on("hyprland.start", function()
    hl.exec_cmd("quickshell")
end)

-- Disable compositor blur & animation overhead on the transparent overlay layer
hl.layer_rule({
    name = "quickshell-island",
    match = { namespace = "^quickshell$" },
    no_anim = true,
    blur = false,
})

-- IPC Keybinds (matches shell.qml IpcHandler target = "island")
hl.bind("SUPER + space", hl.dsp.exec_cmd("qs ipc call island toggleApps"))
hl.bind("SUPER + M", hl.dsp.exec_cmd("qs ipc call island toggleMusic"))
hl.bind("SUPER + L", hl.dsp.exec_cmd("qs ipc call island toggleLyrics"))
hl.bind("SUPER + W", hl.dsp.exec_cmd("qs ipc call island toggleWallpaper"))
hl.bind("SUPER + C", hl.dsp.exec_cmd("qs ipc call island toggleCalendar"))
hl.bind("SUPER + N", hl.dsp.exec_cmd("qs ipc call island toggleStatus"))
hl.bind("SUPER + H", hl.dsp.exec_cmd("qs ipc call island toggleHide"))
hl.bind("SUPER + Tab", hl.dsp.exec_cmd("qs ipc call island toggleCycle"))

-- Hardware volume & brightness keys routed through the island HUD
hl.bind(
    "XF86AudioRaiseVolume",
    hl.dsp.exec_cmd("qs ipc call island adjustVolume +5"),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86AudioLowerVolume",
    hl.dsp.exec_cmd("qs ipc call island adjustVolume -5"),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86AudioMute",
    hl.dsp.exec_cmd("qs ipc call island toggleMute"),
    { locked = true }
)
hl.bind(
    "XF86MonBrightnessUp",
    hl.dsp.exec_cmd("qs ipc call island adjustBrightness +5"),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86MonBrightnessDown",
    hl.dsp.exec_cmd("qs ipc call island adjustBrightness -5"),
    { locked = true, repeating = true }
)