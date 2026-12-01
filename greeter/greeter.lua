-- omarchy-multiuser's login screen (greeter/greeter): Omarchy's greeter.lua,
-- running our greeter.qml instead of Omarchy's, with the power keys F1 to F4,
-- which the greeter takes through Quickshell's IPC (Power.js says which is which).

local qml = os.getenv("OMU_GREETER_QML") or "/usr/share/omarchy/default/splash/ui/greeter.qml"

hl.config({
  input = {
    kb_layout = os.getenv("OMARCHY_SPLASH_XKBLAYOUT") or "us",
    kb_variant = os.getenv("OMARCHY_SPLASH_XKBVARIANT") or "",
    kb_options = "",
  },

  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    background_color = "rgb(000000)",
    force_default_wallpaper = 0,
    disable_watchdog_warning = true,
  },

  animations = {
    enabled = false,
  },

  cursor = {
    invisible = true,
    inactive_timeout = 3,
    hide_on_key_press = true,
  },

  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
})

if hl.get_config("misc.startup_hold_layer") ~= nil then
  hl.config({ misc = { startup_hold_layer = "overlay:omarchy-splash" } })
end

-- An administrator's additions, after the settings above: a monitor rule
-- pinning the scale, say (Hyprland otherwise picks one from the panel's DPI).
-- greeter/greeter names the directory, /etc/omarchy-multiuser/greeter.d;
-- without the file nothing happens.
local extra = (os.getenv("OMU_GREETER_OVERRIDES") or "/etc/omarchy-multiuser/greeter.d") .. "/hyprland.lua"
local ok, err = pcall(dofile, extra)
if not ok and not tostring(err):find("No such file", 1, true) then
  print("omarchy-multiuser greeter: " .. tostring(err))
end

for key = 1, 4 do
  hl.bind("F" .. key, hl.dsp.exec_cmd("quickshell ipc --path '" .. qml .. "' call greeter power " .. key))
end

hl.on("hyprland.start", function()
  hl.exec_cmd("quickshell --path '" .. qml .. "'; hyprctl dispatch 'hl.dsp.exit()'")
end)
