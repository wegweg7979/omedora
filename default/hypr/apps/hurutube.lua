-- hurutube: the YouTube player baked into the Omedora image, whose video plays in
-- mpv's own window -- so the engine's toplevel is class `mpv`, and whether it
-- floats is entirely the compositor's call.
--
-- Through 4.5 that came free: default/hypr/apps/system.lua listed `imv|mpv` in
-- its floating-window class list. 4.6 dropped both (imv became omaview, and
-- nothing upstream launches a bare mpv any more), so the video window started
-- tiling beside the app instead of opening as a centred float.
--
-- Restored here rather than by re-adding `mpv` to the upstream list. Nothing else
-- in the image runs a visible mpv -- huruwave and radio-atlas drive it with no
-- video output -- so this matches the video window alone.
--
-- Stated out in full instead of tagging `floating-window`: that tag also carries
-- the standard 875x600 float size, which letterboxes 16:9 video, and a size rule
-- of ours could not override it anyway -- this module loads BEFORE system.lua in
-- apps.lua's list, and the later rule wins. 960x540 is 16:9.
o.window("^mpv$", { float = true })
o.window("^mpv$", { center = true })
o.window("^mpv$", { size = { 960, 540 } })
