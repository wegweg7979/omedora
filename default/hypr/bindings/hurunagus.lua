-- Hurunagus additions to the keymap: read-aloud and the two retro boards.
--
-- Kept in the fork's own file rather than edited into the upstream binding
-- modules, so an Omarchy update never collides with them; default/hypr/omarchy.lua
-- picks this module up with a single require_optional line.
--
-- The boards are Quickshell panels from the Hurunagus payload (dan.weatherboard,
-- huru.fleet). They are full-screen overlays, summoned by plugin id.

-- R for read: whatever URL or text is in the clipboard, spoken. A plain command
-- string on purpose: the table form { omarchy = … } means `omarchy-launch-<x>`,
-- not the `omarchy <x>` route.
o.bind("SUPER + SHIFT + R", "Read aloud (clipboard)", "omarchy read --clipboard")

-- W for weather, L for the LAN. Both sit on SUPER+ALT+SHIFT because every
-- plain SUPER+SHIFT letter is already taken (C is the calendar, M is Music, W is
-- Omawrite) and the conflict test enforces uniqueness across the whole set.
o.bind("SUPER + ALT + SHIFT + W", "Weather board", { panel = "dan.weatherboard" })
o.bind("SUPER + ALT + SHIFT + L", "Fleet board", { panel = "huru.fleet" })
