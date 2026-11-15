#!/opt/homebrew/bin/python3
# <xbar.title>Brighty displays</xbar.title>
# <xbar.desc>One monitor, or a stack of two while the external display is on; click toggles it.</xbar.desc>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
"""SwiftBar plugin: whether the external display is on; a click runs brighty.py toggle.

Refreshing only runs displayplacer discovery; it never changes displays.
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import menubar  # noqa: E402

def render():
    try:
        from brighty import read_screens
        active = [s for s in read_screens() if s['enabled']]
        external = any(s['external'] for s in active)
        count = len(active)
        tooltip = (f'{count} active display{"s" if count != 1 else ""}. Click to turn the external display '
                   + ('off.' if external else 'on.'))
        image = f'templateImage={menubar.display_icon(external)}'
    except Exception as error:  # Any failure must still render a clickable item.
        image, tooltip = 'sfimage=display.trianglebadge.exclamationmark', f'Displays unavailable: {error}'
    return menubar.header(__file__, image, tooltip)

if __name__ == '__main__':
    menubar.run(__file__, 'brighty.py', render)
