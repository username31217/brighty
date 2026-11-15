import importlib.util
import io
from pathlib import Path
import unittest
from unittest.mock import Mock, patch
from contextlib import nullcontext, redirect_stdout

import brightness

PLUGIN = Path(__file__).resolve().parent / 'swiftbar' / 'brighty.5s.py'
spec = importlib.util.spec_from_file_location('swiftbar_plugin', PLUGIN)
plugin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(plugin)

BUILTIN = dict(id='internal', system_id=1, builtin=True, external=False)
LG = dict(id='lg', system_id=3, builtin=False, external=True)


class SwiftBarTests(unittest.TestCase):
    def render(self, level=None, error=None):
        side_effect = error or (lambda: ('MacBook', level))
        with patch('brightness.main_level', side_effect=side_effect), patch.dict('os.environ', {}, clear=False), \
             redirect_stdout(io.StringIO()) as out, patch.object(plugin.sys, 'argv', [str(PLUGIN)]):
            plugin.main()
        return out.getvalue().strip()

    def test_title_shows_percentage_and_sun(self):
        line = self.render(0.5)
        self.assertTrue(line.startswith('50% | sfimage=sun.min '))
        self.assertIn('sfimage=sun.max.fill', self.render(1.0))

    def test_click_runs_the_plugin_toggle_in_background(self):
        line = self.render(1.0)
        self.assertIn('param0=toggle terminal=false refresh=true', line)
        self.assertIn(f'bash="{PLUGIN}"', line)

    def test_failure_still_renders_a_clickable_item(self):
        line = self.render(error=RuntimeError('DDC | "busy"'))
        self.assertTrue(line.startswith('– | '))
        self.assertIn("Brightness unavailable: DDC / 'busy'", line)
        self.assertIn('param0=toggle', line)

    def test_toggle_execs_the_shortcut_command(self):
        with patch.object(plugin.sys, 'argv', [str(PLUGIN), 'toggle']), patch('os.execv') as execv:
            with redirect_stdout(io.StringIO()) as out:
                plugin.main()
        self.assertEqual(out.getvalue(), '')
        args = execv.call_args.args[1]
        self.assertEqual(args[1:], [str(plugin.ROOT / 'brightness.py'), 'toggle'])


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
