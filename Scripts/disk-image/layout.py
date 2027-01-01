# Settings for dmgbuild. Positions are in points, from the top left corner of background.png.
import os.path

app = defines["app"]
name = os.path.basename(app)

files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
format = "ULFO"

background = os.path.join(defines["folder"], "background.png")
# The picture is 660 by 400. The window's height includes its title bar.
window_rect = ((200, 300), (660, 428))
icon_size = 112
text_size = 13
# Finder writes the names in black or in white, depending on the Mac's appearance, so the picture keeps the band
# under the icons suitable for both.
icon_locations = {name: (130, 160), "Applications": (530, 160)}
