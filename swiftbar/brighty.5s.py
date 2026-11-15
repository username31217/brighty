#!/opt/homebrew/bin/python3
# <xbar.title>Brighty</xbar.title>
# <xbar.desc>Main-display brightness; click toggles 50% / 100% like the brightness shortcut.</xbar.desc>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
"""SwiftBar plugin: show main-display brightness, toggle it on click.

Install by symlinking this file into the SwiftBar plugin folder; the checkout
is found through the resolved symlink. Refreshing only reads brightness: with
the MacBook as main display it never sends DDC requests to the external one.
"""
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
PATH = '/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin'


def title(name, level):
    icon = 'sun.max.fill' if level >= 0.75 else 'sun.min'
    return f'{level:.0%} | sfimage={icon} tooltip="{name} brightness {level:.0%}. Click to toggle 50% / 100%."'


def menu(line):
    # A bash action on the header makes a click run it instead of opening a menu.
    action = f'bash="{Path(__file__).resolve()}" param0=toggle terminal=false refresh=true'
    return f'{line} {action}'


def main():
    os.environ['PATH'] = PATH
    if sys.argv[1:] == ['toggle']:
        # Same command as the keyboard shortcut: notification, log, lock, verification.
        os.execv(sys.executable, [sys.executable, str(ROOT / 'brightness.py'), 'toggle'])
        return
    sys.path.insert(0, str(ROOT))
    try:
        from brightness import main_level
        print(menu(title(*main_level())))
    except Exception as error:  # Any failure must still render an item.
        detail = ' '.join(str(error).split()).replace('|', '/').replace('"', "'")
        print(menu(f'– | sfimage=sun.max tooltip="Brightness unavailable: {detail}"'))


if __name__ == '__main__':
    main()
