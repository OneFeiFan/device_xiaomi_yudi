#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""The choice page: which page the menu ends on, and what changes in the image."""
from pathlib import Path
import runpy
import shutil
import struct
import subprocess as sp
import unittest
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
TOOL = runpy.run_path(str(HERE/'repack.py'))
MAIN = (HERE.parents[1]/'recovery/root/twres/pages/main.xml').read_text()
REBOOT = '''<recovery><pages><page name="reboot"/><page name="yudi_native"><slider style="slider_action">
<action function="yudiHost">start</action></slider></page></pages></recovery>'''
CONTROLLER = (HERE.parent/'ramdisk/system/bin/yudi-recovery.sh').read_text()
INSTALLED, UNLOCKED = '/data/adb/yudi-native/active.conf', '/data/media/0/Android'


def true(c, values, files):
    """GUIObject::isConditionTrue of the recovery, for the operators used."""
    a, b, op = (c.get(k) or '' for k in ('var1', 'var2', 'op'))
    op = op or '='
    yes = not op.startswith('!')
    a, b = values.get(a, a), values.get(b, b)
    if a == 'fileexists':
        b = a if b in files else 'FAILED'
    return yes if '=' in op and a == b else not yes


def ends_on(root, files, **values):
    """Every action of the page runs in order, also after a change of page."""
    values = {'first_start': '0', 'fox_use_pass': '0', 'pass_open': '0', **values}
    page = 'main'
    for action in root.find(".//page[@name='main']").findall('action'):
        if action.find('touch') is None and all(true(c, values, files) for c in action.findall('condition')):
            for step in action.findall('action'):
                if step.get('function') == 'set':
                    k, _, v = step.text.partition('=')
                    values[k] = v
                elif step.get('function') == 'page':
                    page = values['tw_clear_destination'] if step.text == 'clear_vars' else step.text
    return page


class Choice(unittest.TestCase):
    def test_which_page(self):
        root, old = (ElementTree.fromstring(t) for t in (TOOL['main_xml'](MAIN), MAIN))
        both = {INSTALLED, UNLOCKED}
        for files, values, page in (
                (both, {}, 'yudi_native'),
                (both, dict(fox_use_pass='1', pass_open='1'), 'yudi_native'),
                (both, dict(fox_use_pass='1'), 'password_enter'),   # the menu's own password comes first
                (both, dict(first_start='1'), 'welcome'),
                (both, dict(tw_yudi_seen='1'), 'navbar'),           # OrangeFox was chosen
                (both, dict(tw_yudi_automated='1'), 'navbar'),      # a script or a sideload
                ({INSTALLED}, {}, 'navbar'),                        # still locked
                ({UNLOCKED}, {}, 'navbar')):                        # no macOS
            self.assertEqual(ends_on(root, files, **values), page, (files, values))
            if page != 'yudi_native':
                self.assertEqual(ends_on(old, files, **values), page, 'as before')

    def test_page(self):
        page = ElementTree.fromstring(TOOL['reboot_xml'](REBOOT)).find(".//page[@name='yudi_native']")
        items = {i.get('name'): [(a.get('function'), a.text) for a in i.findall('action')] for i in page.iter('listitem')}
        self.assertEqual(items, {'macOS': [('yudiHost', 'start')], '安卓（重启）': [('reboot', 'system')],
                                 '橙狐': [('set', 'tw_yudi_seen=1'), ('page', 'main')]})

    def test_refuses(self):
        for f, text in (('main_xml', TOOL['main_xml'](MAIN)), ('main_xml', '<a/>'), ('reboot_xml', '<a/>'), ('reboot_xml', TOOL['PAGE'].replace('yudiHost', 'x')),
                        ('controller', TOOL['controller'](CONTROLLER)), ('controller', 'set -e\n')):
            with self.assertRaises(ValueError):
                TOOL[f](text)

    @unittest.skipUnless(shutil.which('lz4'), 'needs lz4')
    def test_image(self):
        files = [('a', b'first'), ('system/bin/yudi-recovery.sh', CONTROLLER.encode()), ('twres/pages/main.xml', MAIN.encode()),
                 ('twres/pages/reboot.xml', REBOOT.encode()), ('z', b'last!')]
        def entry(name, data, mode=0o100644):
            n = name.encode()+b'\0'
            h = b'070701'+b''.join(b'%08x' % x for x in (1, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(n), 0))+n
            return h+bytes(-len(h) % 4)+data+bytes(-len(data) % 4)
        cpio = b''.join(entry(*f) for f in files)+entry('TRAILER!!!', b'', 0)+bytes(64)
        rd = sp.run(['lz4', '-q', '-l', '-12', '-c'], input=cpio, stdout=sp.PIPE, check=True).stdout
        head = bytearray(4096)
        head[:8] = b'ANDROID!'
        struct.pack_into('<IIII', head, 8, 0, len(rd), 5, 1584)
        struct.pack_into('<I', head, 40, 4)
        image, data = TOOL['repack'](bytes(head)+rd+bytes(9000))
        self.assertEqual(TOOL['ramdisk'](image), data)
        new = TOOL['lz4'](data, '-dc')
        self.assertTrue(new.startswith(entry('a', b'first')) and new.endswith(entry('z', b'last!')+entry('TRAILER!!!', b'', 0)+bytes(64)))
        self.assertIn(entry('system/bin/yudi-recovery.sh', TOOL['controller'](CONTROLLER).encode()), new)
        for broken in (cpio.replace(b'system/bin/yudi-recovery.sh', b'system/bin/yudi-recoverx.sh'), cpio[:-400], b'x'+cpio):
            with self.assertRaises(ValueError):
                TOOL['edit'](broken)


if __name__ == '__main__':
    unittest.main()
