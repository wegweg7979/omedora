-- Game Vibes opens full screen, like a console. It runs either as the Studio
-- local app (/game-vibes) or, in legacy/headless URL launches, from
-- ~/Games/vibes/index.html.
--
-- Omedora/Fedora port: an --app window's class carries the brand of the
-- Chromium browser that opened it (upstream assumes Google Chrome), so match
-- any Chromium-family brand — Brave Origin is a common default browser here.
o.window("^(chrome|chromium|brave|microsoft-edge|vivaldi|opera|helium)-127\\.0\\.0\\.1__game-vibes-Default$", { fullscreen = true })
o.window("^(chrome|chromium|brave|microsoft-edge|vivaldi|opera|helium)-_.*_Games_vibes_index\\.html-Default$", { fullscreen = true })
