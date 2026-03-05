# Gruvbox-inspired colorscheme for ranger 1.9.x
# Place this file in ~/.config/ranger/colorschemes/gruvbox.py
# and set `set colorscheme gruvbox` in ~/.config/ranger/rc.conf

from __future__ import (absolute_import, division, print_function)

from ranger.gui.colorscheme import ColorScheme
from ranger.gui.color import (
    red,
    yellow,
    blue,
    green,
    cyan,
    magenta,
    default,
    normal,
    bold,
    reverse,
    dim,
    default_colors,
)


class Gruvbox(ColorScheme):
    # Gruvbox-like accent for progress bars
    progress_bar_color = 142

    def use(self, context):  # pylint: disable=too-many-branches,too-many-statements
        fg, bg, attr = default_colors

        # Gruvbox dark palette (256-color approximations)
        dark0 = 235
        dark1 = 237
        dark2 = 239
        light1 = 223
        light2 = 250
        bright_red = 167
        bright_green = 142
        bright_yellow = 214
        bright_blue = 109
        bright_aqua = 108
        bright_purple = 175

        if context.reset:
            return default_colors

        if context.in_browser:
            fg = light1
            bg = dark0
            attr = normal

            if context.selected:
                attr |= reverse
                bg = dark1

            if context.empty or context.error:
                fg = light1
                bg = bright_red
                attr |= bold

            if context.border:
                fg = dark2

            if context.directory:
                fg = bright_blue
                attr |= bold
            elif context.executable and not any((context.media, context.container, context.fifo, context.socket)):
                fg = bright_green
                attr |= bold

            if context.media:
                fg = bright_purple if not context.image else bright_yellow

            if context.container:
                fg = yellow

            if context.socket:
                fg = bright_purple
                attr |= bold

            if context.fifo:
                fg = bright_yellow

            if context.device:
                fg = bright_yellow
                attr |= bold

            if context.link:
                fg = bright_aqua if context.good else bright_red
                attr |= bold

            if context.tag_marker and not context.selected:
                fg = bright_yellow
                attr |= bold

            if not context.selected and (context.cut or context.copied):
                fg = light2
                attr |= dim

            if context.main_column and context.marked:
                bg = dark1
                attr |= bold

            if context.badinfo:
                fg = bright_red

            if context.inactive_pane:
                fg = light2

        elif context.in_titlebar:
            attr |= bold
            bg = dark0
            if context.hostname:
                fg = bright_green if context.good else bright_red
            elif context.directory:
                fg = bright_blue
            elif context.tab:
                fg = dark0
                bg = bright_yellow if context.good else dark2
            elif context.link:
                fg = bright_aqua
            else:
                fg = light1

        elif context.in_statusbar:
            fg = light1
            bg = dark1
            if context.permissions:
                if context.good:
                    fg = bright_aqua
                elif context.bad:
                    fg = bright_red
            if context.marked:
                fg = dark0
                bg = bright_yellow
                attr |= bold
            if context.frozen:
                fg = dark0
                bg = bright_blue
                attr |= bold
            if context.message and context.bad:
                fg = bright_red
                attr |= bold
            if context.loaded:
                bg = self.progress_bar_color
            if context.vcsinfo:
                fg = bright_blue
                attr &= ~bold
            if context.vcscommit:
                fg = bright_yellow
                attr &= ~bold
            if context.vcsdate:
                fg = bright_aqua
                attr &= ~bold

        if context.text and context.highlight:
            attr |= reverse

        if context.in_taskview:
            if context.title:
                fg = bright_blue
                attr |= bold
            if context.selected:
                attr |= reverse
            if context.loaded:
                if context.selected:
                    fg = self.progress_bar_color
                else:
                    bg = self.progress_bar_color

        if context.vcsfile and not context.selected:
            attr &= ~bold
            if context.vcsconflict:
                fg = bright_red
            elif context.vcsuntracked:
                fg = bright_aqua
            elif context.vcschanged:
                fg = bright_yellow
            elif context.vcsunknown:
                fg = red
            elif context.vcsstaged or context.vcssync:
                fg = bright_green
            elif context.vcsignored:
                fg = dark2

        elif context.vcsremote and not context.selected:
            attr &= ~bold
            if context.vcssync or context.vcsnone:
                fg = bright_green
            elif context.vcsbehind:
                fg = bright_red
            elif context.vcsahead:
                fg = bright_blue
            elif context.vcsdiverged:
                fg = magenta
            elif context.vcsunknown:
                fg = red

        # Keep defaults if something falls through unexpectedly
        if fg is None:
            fg = default

        return fg, bg, attr
