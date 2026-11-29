[colors-dark]
foreground={{ foreground_strip }}
background={{ background_strip }}
# Blur only applies while the background is see-through, as with Glassy windows,
# and foot reads it only at launch, so it is on from the start.
blur=yes
# foot's own surface alpha (0-1): the see-through background, which a stock
# config should have rather than only a $HOME that set one. Every stock foot.ini
# includes this file, so this replaces the per-user delta. Glass treats a theme
# that sets its own alpha as having chosen it and writes no second one, so 0.8
# stands in every window mode; blur=yes above is what shows through it.
alpha=0.8
selection-foreground={{ selection_foreground_strip }}
selection-background={{ selection_background_strip }}

cursor={{ background_strip }} {{ bright_foreground_strip }}

regular0={{ background_strip }}
regular1={{ red_strip }}
regular2={{ green_strip }}
regular3={{ yellow_strip }}
regular4={{ blue_strip }}
regular5={{ purple_strip }}
regular6={{ cyan_strip }}
regular7={{ foreground_strip }}

bright0={{ muted_strip }}
bright1={{ bright_red_strip }}
bright2={{ bright_green_strip }}
bright3={{ bright_yellow_strip }}
bright4={{ bright_blue_strip }}
bright5={{ bright_magenta_strip }}
bright6={{ bright_cyan_strip }}
bright7={{ bright_foreground_strip }}
