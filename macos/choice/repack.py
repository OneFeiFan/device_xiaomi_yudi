#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Add the choice of macOS, Android or OrangeFox to a built recovery image.

usage: repack.py RECOVERY.img OUTPUT.img AVB

AVB is external/avb of the OrangeFox tree. Three text files in the ramdisk are
changed: twres/pages/main.xml, twres/pages/reboot.xml and
system/bin/yudi-recovery.sh. No program is rebuilt, every other file keeps its
content and place. The kernel knows the recovery by its ramdisk, so it has to
be built for the new image: patches/rec-exclusive/build.sh OUT 12608 OUTPUT.img
"""
from hashlib import sha256
from pathlib import Path
import os
import shutil
import struct
import subprocess as sp
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

KNOWN = '47e839093de659b9e2403761fc5ac9b20f38c9493be103ea71863107d83fa98b'
PARTITION = 104857600
# As in tools/reproduce/fox/pack.py of the integration repository.
SALT = 'e9c94d79da8a313f027d5862163a7645929c04dbd2b6d7d91c9147aed15e6be8'
PROPS = ('com.android.build.recovery.fingerprint:Xiaomi/twrp_yudi/yudi:16/BP2A.250605.031.A2/eng.test:eng/test-keys',
         'com.android.build.boot.os_version:16', 'com.android.build.boot.security_patch:2026-08-01')

# Runs after the page has gone to the file manager, so it has the last word.
# Without the password the names below /data/media/0 are scrambled, which tells
# that the data is unlocked. Scripts and sideloads set tw_yudi_automated.
OFFER = '''
			<!-- macOS is installed: choose first -->
			<action>
				<condition var1="first_start" op="!=" var2="1"/>
				<condition var1="fox_use_pass" op="%s" var2="1"/>
%s				<condition var1="tw_yudi_seen" op="!=" var2="1"/>
				<condition var1="tw_yudi_automated" op="!=" var2="1"/>
				<condition var1="fileexists" var2="/data/media/0/Android"/>
				<condition var1="fileexists" var2="/data/adb/yudi-native/active.conf"/>
				<action function="overlay"/>
				<action function="page">yudi_native</action>
			</action>
'''
OPENED = '				<condition var1="pass_open" var2="1"/>\n'

# The program starts macOS from the page of this name only.
PAGE = '''<page name="yudi_native">
			<template name="base_ex"/>
			<text style="text_ab_title">
				<placement x="%col1_x%" y="%row1_2_y%" placement="2"/>
				<text>选择系统</text>
			</text>
			<text style="text_ab_subtitle">
				<placement x="%col1_x%" y="%row2_1a_y%"/>
				<text>安卓数据已解锁</text>
			</text>
			<listbox style="group_list_flat">
				<placement x="0" y="%row3_1_y%" w="%screen_w%" h="%bl_h6%"/>
				<listitem name="macOS">
					<icon res="developer_board"/>
					<action function="yudiHost">start</action>
				</listitem>
				<listitem name="安卓（重启）">
					<icon res="android"/>
					<action function="reboot">system</action>
				</listitem>
				<listitem name="橙狐">
					<icon res="android"/>
					<action function="set">tw_yudi_seen=1</action>
					<action function="page">main</action>
				</listitem>
			</listbox>
			<template name="gestures"/>
			<action>
				<touch key="home"/>
				<action function="set">tw_yudi_seen=1</action>
				<action function="page">main</action>
			</action>
			<action>
				<touch key="back"/>
				<action function="set">tw_yudi_seen=1</action>
				<action function="page">main</action>
			</action>
		</page>'''

DISPATCH = '''# A native kit brings its own controller, which checks the selection again.
# Its rec/activate.sh is then not needed after each start of the tablet.
kit=/data/adb/yudi-native
if [ -e "$kit/active.conf" ] || [ -L "$kit/active.conf" ]; then
    rev=
    if [ -f "$kit/active.conf" ] && [ ! -L "$kit/active.conf" ]; then
        rev=$(sed -n 's/^revision=//p' "$kit/active.conf")
    fi
    case "$rev" in
        kit-*[!0-9a-f]*|kit-) ;;
        kit-*) entry=$kit/releases/$rev/rec/menu.sh
            if [ "$(readlink -f "$entry")" = "$entry" ] && [ -f "$entry" ]; then exec sh "$entry" "$@"; fi ;;
    esac
    echo 'YUDI_RECOVERY_FAILED step=selection reason=native-entry' >&2
    exit 1
fi
'''


def need(ok, why):
    if not ok:
        raise ValueError(why)


def page(text, name):
    start = f'<page name="{name}">'
    need(text.count(start) == 1, 'page '+name)
    a = text.index(start)
    return a, text.index('</page>', a)


def main_xml(text):
    need('tw_yudi_seen' not in text, 'the choice is already there')
    _, end = page(text, 'main')
    end = text.rindex('\n', 0, end)
    text = text[:end]+OFFER % ('!=', '')+OFFER % ('=', OPENED)+text[end:]
    ElementTree.fromstring(text)
    return text


def reboot_xml(text):
    a, b = page(text, 'yudi_native')
    need('<action function="yudiHost">start</action>' in text[a:b], 'how macOS is started')
    text = text[:a]+PAGE+text[b+len('</page>'):]
    ElementTree.fromstring(text)
    return text


def controller(text):
    head = 'set -eu\numask 077\n'
    need(text.count(head) == 1 and '/data/adb/yudi-native' not in text, 'yudi-recovery.sh')
    return text.replace(head, head+DISPATCH)


EDITS = {'twres/pages/main.xml': main_xml, 'twres/pages/reboot.xml': reboot_xml, 'system/bin/yudi-recovery.sh': controller}


def edit(archive):
    """The cpio archive with the three files changed, all else byte for byte."""
    out, at, done = [], 0, set()
    pad = lambda n: -n % 4
    while True:
        head = archive[at:at+110]
        need(head[:6] == b'070701', 'cpio header')
        size, length = int(head[54:62], 16), int(head[94:102], 16)
        name = archive[at+110:at+110+length-1].decode()
        body = at+110+length+pad(110+length)
        end = body+size+pad(size)
        need(end <= len(archive), 'truncated archive')
        if name == 'TRAILER!!!':
            out.append(archive[at:])
            break
        key = name.removeprefix('./')
        if key in EDITS:
            need(key not in done and int(head[14:22], 16) & 0o170000 == 0o100000, 'file '+key)
            data = EDITS[key](archive[body:body+size].decode()).encode()
            out += [head[:54], b'%08x' % len(data), archive[at+62:body], data, bytes(pad(len(data)))]
            done.add(key)
        else:
            out.append(archive[at:end])
        at = end
    need(done == set(EDITS), 'missing '+', '.join(sorted(set(EDITS)-done)))
    return b''.join(out)


def lz4(data, *options):
    return sp.run(['lz4', '-q', *options], input=data, stdout=sp.PIPE, check=True).stdout


def ramdisk(image):
    kernel, size = struct.unpack_from('<2I', image, 8)
    need(image[:8] == b'ANDROID!' and struct.unpack_from('<I', image, 40)[0] == 4 and not kernel, 'a recovery image of version 4 without a kernel')
    data = image[4096:4096+size]
    need(len(data) == size and data[:4] == bytes.fromhex('02214c18'), 'the legacy LZ4 ramdisk')
    return data


def repack(image):
    data = lz4(edit(lz4(ramdisk(image), '-dc')), '-l', '-12', '--favor-decSpeed', '-c')
    head = bytearray(image[:4096])
    struct.pack_into('<I', head, 12, len(data))
    out = bytes(head)+data
    return out+bytes(-len(out) % 4096), data


def main(source, target, avb):
    old = source.read_bytes()
    if sha256(old).hexdigest() != KNOWN:
        print('note: not the image 47e83909. The three files are still checked before they are changed.')
    new, data = repack(old)
    need(not target.exists() and not target.is_symlink(), 'the output exists')
    with TemporaryDirectory(dir=target.absolute().parent) as folder:
        part = Path(folder)/'recovery.img'  # avbtool goes by the name
        part.write_bytes(new)
        tool = [sys.executable, '-B', avb/'avbtool.py']
        key = ['--key', avb/'test/data/testkey_rsa4096.pem']
        sp.run([*tool, 'add_hash_footer', '--image', part, *key, '--partition_size', str(PARTITION), '--partition_name', 'recovery',
                '--algorithm', 'SHA256_RSA4096', '--salt', SALT, *(x for p in PROPS for x in ('--prop', p)), '--rollback_index', '1'], check=True)
        sp.run([*tool, 'verify_image', '--image', part, *key], check=True, stdout=sp.DEVNULL)
        need(part.stat().st_size == PARTITION and ramdisk(part.read_bytes()) == data, 'the finished image')
        os.rename(part, target)
    print(f'YUDI_CHOICE_READY {target}\nrecovery {sha256(target.read_bytes()).hexdigest()}\nramdisk {len(data)} {sha256(data).hexdigest()}')
    print(f'next: bash patches/rec-exclusive/build.sh NEW_OUTPUT 12608 {target}')


if __name__ == '__main__':
    if len(sys.argv) != 4 or not shutil.which('lz4'):
        sys.exit(__doc__+('' if shutil.which('lz4') else '\nlz4 is not installed'))
    main(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]))
