#!/opt/homebrew/bin/python3
# <xbar.title>Brighty brightness</xbar.title>
# <xbar.desc>Main-display brightness as a sun with the percentage; click toggles 50% / 100%.</xbar.desc>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
"""SwiftBar plugin: square sun icon with the main display's brightness.

Install by symlinking this file into a dedicated SwiftBar plugin folder; the
checkout is found through the resolved symlink. Refreshing only reads
brightness: with the MacBook as main display it never sends DDC requests.
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import menubar  # noqa: E402


def render():
    try:
        from brightness import main_level
        name, level = main_level()
        tooltip = f'{name} brightness {level:.0%}. Click to toggle 50% / 100%.'
    except Exception as error:  # Any failure must still render a clickable item.
        level, tooltip = None, f'Brightness unavailable: {error}'
    return menubar.header(__file__, f'templateImage={menubar.brightness_icon(level)}', tooltip)


if __name__ == '__main__':
    menubar.run(__file__, 'brightness.py', render)
