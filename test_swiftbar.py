import base64
from contextlib import nullcontext, redirect_stdout
import importlib.util
import io
from pathlib import Path
import struct
import sys
import unittest
from unittest.mock import Mock, patch

import brightness

FOLDER = Path(__file__).resolve().parent / 'swiftbar'
sys.path.insert(0, str(FOLDER))
import menubar  # noqa: E402


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace('.', '_'), FOLDER / name)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


BRIGHTNESS = load('brightness.5s.py')
DISPLAYS = load('displays.5s.py')

BUILTIN = dict(id='internal', system_id=1, builtin=True, external=False, enabled=True)
LG = dict(id='lg', system_id=3, builtin=False, external=True, enabled=True)


def output(plugin, argv=()):
    with patch.object(sys, 'argv', [plugin.__file__, *argv]), patch.dict('os.environ'), \
         redirect_stdout(io.StringIO()) as out:
        menubar.run(plugin.__file__, 'script.py', plugin.render)
    return out.getvalue().strip()


class IconTests(unittest.TestCase):
    def decode(self, level):
        return base64.b64decode(menubar.brightness_icon(level))

    def test_icon_is_a_square_retina_png(self):
        data = self.decode(0.5)
        self.assertEqual(data[:8], b'\x89PNG\r\n\x1a\n')
        width, height = struct.unpack('>II', data[16:24])
        self.assertEqual((width, height), (36, 36))
        self.assertIn(struct.pack('>IIB', 5669, 5669, 1), data)

    def test_half_sun_sits_above_the_digits(self):
        sun = menubar.sun_alpha('')
        self.assertTrue(any(map(any, sun[:17])))
        self.assertFalse(any(map(any, sun[17:])))
        for text in ('100', '50', '7', '-'):
            lower = menubar.sun_alpha(text)[20:]
            self.assertTrue(any(map(any, lower)), text)
        self.assertNotEqual(menubar.sun_alpha('50'), menubar.sun_alpha('60'))

    def test_two_monitors_are_drawn_as_a_stack(self):
        one, two = menubar.display_alpha(False), menubar.display_alpha(True)
        self.assertEqual(one[4][10], 0)    # above the single monitor
        self.assertGreater(two[4][10], 0)  # top edge of the back monitor
        self.assertEqual(two[15][25], 0)   # back monitor's right edge, hidden behind the front one
        self.assertEqual(two[19][22], 0)   # front screen stays empty
        self.assertGreater(two[11][22], 0)  # top edge of the front monitor
        for icon in (one, two):
            self.assertEqual(len(icon), len(icon[0]))
            self.assertTrue(any(map(any, icon[28:34])))  # stand foot

    def test_level_is_rounded_and_clamped(self):
        self.assertEqual(self.decode(0.996), self.decode(1.0))
        self.assertEqual(self.decode(1.4), self.decode(1.0))
        self.assertNotEqual(self.decode(None), self.decode(0.0))


class PluginTests(unittest.TestCase):
    def test_brightness_header_is_an_icon_with_a_click_action(self):
        with patch('brightness.main_level', return_value=('MacBook', 0.5)):
            line = output(BRIGHTNESS)
        self.assertTrue(line.startswith('| templateImage='))
        self.assertIn(f'templateImage={menubar.brightness_icon(0.5)} ', line)
        self.assertIn('tooltip="MacBook brightness 50%. Click to toggle 50% / 100%."', line)
        self.assertIn(f'bash="{Path(BRIGHTNESS.__file__).resolve()}" param0=toggle terminal=false refresh=true', line)

    def test_brightness_failure_still_renders_a_clickable_item(self):
        with patch('brightness.main_level', side_effect=RuntimeError('DDC | "busy"')):
            line = output(BRIGHTNESS)
        self.assertIn(f'templateImage={menubar.brightness_icon(None)} ', line)
        self.assertIn("Brightness unavailable: DDC / 'busy'", line)
        self.assertIn('param0=toggle', line)

    def test_displays_icon_follows_external_state(self):
        cases = [([BUILTIN, LG], True, '2 active displays', 'off.'),
                 ([BUILTIN, dict(LG, enabled=False)], False, '1 active display.', 'on.'),
                 ([BUILTIN], False, '1 active display.', 'on.')]
        for screens, external_on, count, verb in cases:
            with patch('brighty.read_screens', return_value=screens):
                line = output(DISPLAYS)
            self.assertTrue(line.startswith(f'| templateImage={menubar.display_icon(external_on)} '), line)
            self.assertIn(count, line)
            self.assertIn(f'turn the external display {verb}', line)
            self.assertIn(f'bash="{Path(DISPLAYS.__file__).resolve()}" param0=toggle', line)

    def test_displays_failure_still_renders_a_clickable_item(self):
        with patch('brighty.read_screens', side_effect=RuntimeError('displayplacer missing')):
            line = output(DISPLAYS)
        self.assertIn('sfimage=display.trianglebadge.exclamationmark', line)
        self.assertIn('Displays unavailable: displayplacer missing', line)

    def test_click_execs_the_same_command_as_the_shortcut(self):
        for plugin, script in ((BRIGHTNESS, 'brightness.py'), (DISPLAYS, 'brighty.py')):
            with patch.object(sys, 'argv', [plugin.__file__, 'toggle']), patch('os.execv') as execv, \
                 patch.dict('os.environ'), redirect_stdout(io.StringIO()) as out:
                menubar.run(plugin.__file__, script, plugin.render)
            self.assertEqual(out.getvalue(), '')
            self.assertEqual(execv.call_args.args[1][1:], [str(menubar.ROOT / script), 'toggle'])


class MainLevelTests(unittest.TestCase):
    def test_macbook_main_never_opens_ddc(self):
        with patch('brightness.available_screens', return_value=[BUILTIN, LG]), \
             patch('brightness.main_screen', return_value=BUILTIN), \
             patch('brightness.Builtin') as builtin, patch('brightness.External') as external:
            builtin.return_value.get.return_value = 0.5
            self.assertEqual(brightness.main_level(), ('MacBook', 0.5))
        external.assert_not_called()

    def test_external_main_reads_lg_under_lock(self):
        lg = Mock()
        lg.get.return_value = 1.0
        with patch('brightness.available_screens', return_value=[BUILTIN, LG]), \
             patch('brightness.main_screen', return_value=LG), \
             patch('brightness.brightness_lock', return_value=nullcontext()) as lock, \
             patch('brightness.connect', return_value=({'LG': lg}, 'LG')):
            self.assertEqual(brightness.main_level(), ('LG', 1.0))
        lock.assert_called_once_with()


if __name__ == '__main__':
    unittest.main()
