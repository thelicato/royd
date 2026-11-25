#!/usr/bin/env python3
"""Build the Android 15 buffer-barrier probe outside product outputs."""
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'runtime/tests/surface-barrier/probe.cpp'
TARGET = ('out/soong/.intermediates/frameworks/native/libs/gui/libgui/'
          'android_x86_64_shared/obj/frameworks/native/libs/gui/BLASTBufferQueue.o')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    assert len(sys.argv) == 2, 'usage: surface-barrier-build.py NEW_OUTPUT_DIR'
    tree = Path(os.environ.get('ROYD_ANDROID_TEST_TREE', ROOT / '.work/android-src-15')).resolve()
    output = Path(sys.argv[1]).resolve()
    assert tree.is_dir() and not output.exists()
    ninja = tree / 'prebuilts/build-tools/linux-x86/bin/ninja'
    original = tree / TARGET
    assert ninja.is_file() and original.is_file()
    original_hash = digest(original)
    query = subprocess.run([str(ninja), '-f', 'out/combined-royd_x86_64.ninja',
                            '-t', 'commands', TARGET], cwd=tree, capture_output=True, text=True,
                           check=True)
    lines = [shlex.split(line) for line in query.stdout.splitlines()]
    lines = [line for line in lines if 'frameworks/native/libs/gui/BLASTBufferQueue.cpp' in line]
    assert len(lines) == 1, f'expected one libgui recipe, found {len(lines)}'
    argv = lines[0]
    assert argv[0] == 'PWD=/proc/self/cwd' and argv[2] == '-c'
    compiler = tree / argv[1]
    assert compiler.is_file()
    args = argv[2:]
    removed = [item for item in args if item.startswith('-fprofile-sample') or
               item in ('-flto=thin', '-fsplit-lto-unit')]
    args = [item for item in args if item not in removed]
    assert args[args.index('-o') + 1] == TARGET
    assert args[-1] == 'frameworks/native/libs/gui/BLASTBufferQueue.cpp'
    output.mkdir()
    args[args.index('-o') + 1] = str(output / 'probe.o')
    args[args.index('-MF') + 1] = str(output / 'probe.d')
    args[-1] = str(SOURCE)
    commands = []

    def invoke(label, command):
        with (output / (label + '.log')).open('xb') as log:
            result = subprocess.run(command, cwd=tree, stdout=log, stderr=subprocess.STDOUT)
        commands.append({'stage': label, 'argv': command, 'exit_code': result.returncode})
        if result.returncode:
            raise RuntimeError(f'{label} failed; inspect {output / (label + ".log")}')

    try:
        invoke('compile', [str(compiler), *args])
        product = tree / 'out/target/product/royd_x86_64'
        crt = tree / 'out/soong/.intermediates/bionic/libc'
        begin = crt / 'crtbegin_dynamic/android_x86_64/crtbegin_dynamic.o'
        end = crt / 'crtend_android/android_x86_64/crtend_android.o'
        assert begin.is_file() and end.is_file()
        link = [str(compiler), '--target=x86_64-linux-android35', '-fuse-ld=lld',
                '-nostdlib', '-fPIE', '-pie',
                '-Wl,-dynamic-linker,/system/bin/linker64', '-Wl,--build-id=sha1',
                '-Wl,-z,defs', str(begin), str(output / 'probe.o'),
                '-L' + str(product / 'system/lib64'),
                '-L' + str(product / 'system/lib64/bootstrap'),
                '-lgui', '-lui', '-lbinder', '-lutils', '-lbase', '-lnativewindow',
                '-llog', '-lc++', '-lc', '-ldl', '-lm', str(end), '-o', str(output / 'probe')]
        invoke('link', link)
        assert digest(original) == original_hash, 'product object changed during probe build'
        status = 'pass'
    except BaseException:
        status = 'fail'
        raise
    finally:
        receipt = {'status': status, 'tree': str(tree), 'target': TARGET,
                   'source_sha256': digest(SOURCE),
                   'product_object_sha256_before': original_hash,
                   'product_object_sha256_after': digest(original),
                   'probe_sha256': digest(output / 'probe') if (output / 'probe').exists() else None,
                   'removed_library_specific_flags': removed, 'commands': commands}
        (output / 'build.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'Android 15 buffer-barrier probe built: {output / "probe"}')


if __name__ == '__main__':
    main()
