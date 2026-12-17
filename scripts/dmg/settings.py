# dmgbuild settings for MangoFlicks.dmg. make-dmg.sh passes app, guide and background with -D.
import os
app = defines["app"]
files = [app, defines["guide"]]
symlinks = {"Applications": "/Applications"}
volume_name = "MangoFlicks"
format = "UDZO"
background = defines["background"]
window_rect = ((200, 140), (900, 560))
icon_size = 96
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
icon_locations = {
    os.path.basename(app): (570, 240),
    "Applications": (770, 240),
    os.path.basename(defines["guide"]): (670, 420),
}
