#!/usr/bin/env python3
"""Validate AvatarPicker dependency isolation and resolved precompilation inputs."""
import copy
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PATCH = ROOT / 'android/patches/android-15.0.0_r36/0094-avatarpicker-isolate-test-dependencies.patch'
FIXTURE = ROOT / 'android/tests/fixtures/avatarpicker/Android.bp'
TEST_LIBS = {'androidx.test.ext.junit', 'androidx.test.ext.truth',
             'androidx.test.rules', 'androidx.test.runner'}
WINDOW_LIBS = ['androidx.window.extensions', 'androidx.window.sidecar']
ANDROID = '{http://schemas.android.com/apk/res/android}'


def check_source(source):
    # The pinned Blueprint file uses unindented module boundaries. Nested
    # properties remain inside each module, including the app's optimise block.
    modules = {}
    for kind, body in re.findall(r'(?ms)^(android_library|android_app|android_test)\s*\{\n(.*?)^}', source):
        name = re.search(r'\bname:\s*"([^"]+)"', body).group(1)
        assert name not in modules, 'duplicate module'
        modules[name] = (kind, body)

    def libraries(name, property_name='static_libs'):
        body = modules[name][1]
        match = re.search(r'\b' + property_name + r':\s*\[(.*?)\]', body, re.S)
        assert match, 'missing dependency property'
        return re.findall(r'"([^"]+)"', match[1])

    assert modules['AvatarProviderLib'][0] == 'android_library'
    production = libraries('AvatarProviderLib')
    assert not any(v.startswith('androidx.test.') for v in production), 'test library in production'
    assert {'androidx.core_core-ktx', 'com.google.android.material_material', 'androidx.annotation_annotation'} <= set(production)
    assert 'AvatarProviderLib' in libraries('AvatarPicker')
    assert libraries('AvatarPicker', 'optional_uses_libs') == WINDOW_LIBS
    for name in ['AvatarPickerUnitTests', 'AvatarPickerUITests']:
        assert modules[name][0] == 'android_test'
        assert TEST_LIBS | {'AvatarProviderLib'} <= set(libraries(name)), 'test dependencies lost'


def check_annotation(source):
    assert 'import androidx.annotation.VisibleForTesting' in source, 'missing declared annotation'
    assert 'com.google.common.annotations.VisibleForTesting' not in source, 'transitive Guava annotation'
    assert source.count('@VisibleForTesting') == 2, 'test visibility markers lost'


def check(global_config, module, manifest, status):
    for key in ['DisablePreopt', 'DisablePreoptBootImages', 'RelaxUsesLibraryCheck']:
        assert global_config[key] is False, key
    assert 'AvatarPicker' not in global_config['DisablePreoptModules']
    assert global_config['PreoptFlags'] == [], 'global compiler override'
    assert module['PreoptFlags'] in (None, []), 'module compiler override'
    assert module['Name'] == 'AvatarPicker'
    assert module['DexLocation'] == '/system/priv-app/AvatarPicker/AvatarPicker.apk'
    assert module['EnforceUsesLibraries'] is True
    assert module['Archs'] == ['x86_64']
    contexts = module['ClassLoaderContexts']['any']
    assert [v['Name'] for v in contexts] == WINDOW_LIBS, 'unexpected production library context'
    for v in contexts:
        assert v['Optional'] is True and v['Subcontexts'] == []
        assert v['Device'] == '/system_ext/framework/' + v['Name'] + '.jar'
    # Compatibility contexts remain available for older target SDKs. They are
    # filtered normally for this SDK35 app, without disabling verification.
    assert 'android.test.base' in [v['Name'] for v in module['ClassLoaderContexts']['30']]
    tree = ET.fromstring(manifest)
    assert tree.get('package') == 'com.android.avatarpicker'
    assert tree.find('uses-sdk').get(ANDROID + 'targetSdkVersion') == '35'
    uses = list(tree.iter('uses-library'))
    assert [v.get(ANDROID + 'name') for v in uses] == WINDOW_LIBS
    assert all(v.get(ANDROID + 'required') == 'false' for v in uses)
    assert not status.strip(), 'manifest verification failed'


def rejected(function, *args):
    try:
        function(*args)
    except (AssertionError, KeyError):
        return
    raise AssertionError('invalid inputs accepted')


def self_test():
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        target = tmp / 'packages/apps/AvatarPicker/Android.bp'
        target.parent.mkdir(parents=True)
        shutil.copyfile(FIXTURE, target)
        annotation = target.parent / 'src/main/java/com/android/avatarpicker/data/IllustrationsRepository.kt'
        annotation.parent.mkdir(parents=True)
        shutil.copyfile(FIXTURE.with_name('IllustrationsRepository.kt'), annotation)
        rejected(check_annotation, annotation.read_text())
        rejected(check_source, target.read_text())
        subprocess.run(['patch', '--batch', '-p1', '-i', str(PATCH)], cwd=tmp,
                       check=True, stdout=subprocess.DEVNULL)
        patched = target.read_text()
        check_source(patched)
        check_annotation(annotation.read_text())
        rejected(check_source, patched.replace('"androidx.test.ext.truth",', '', 1))
        rejected(check_source, patched.replace('"androidx.core_core-ktx",', '"androidx.test.runner",', 1))
        # Exercise the production complete-history rejection with unrelated and
        # absent-app controls. Other ART diagnostics remain visible in the log.
        bins = tmp / 'bin'
        bins.mkdir()
        docker = bins / 'docker'
        docker.write_text('''#!/usr/bin/env python3
import os,sys
if sys.argv[1:] == ['exec','owned','pidof','audioserver']:print('199')
elif sys.argv[1:] == ['logs','owned']:print(os.environ['AVATAR_TEST_HISTORY'])
else:raise SystemExit(97)
''')
        docker.chmod(0o755)
        for history, expected in [('', 0),
                ('artd: /system/priv-app/AvatarPicker/oat/x86_64/AvatarPicker.odex is kOatContextOutOfDate with filter verify', 1),
                ('artd: /system/priv-app/AvatarPicker/oat/x86_64/AvatarPicker.odex is kOatUpToDate', 0),
                ('artd: /product/app/Unrelated/oat/x86_64/Unrelated.odex is kOatContextOutOfDate with filter verify', 0)]:
            env = dict(os.environ, PATH=str(bins) + os.pathsep + os.environ['PATH'],
                       AVATAR_TEST_HISTORY=history)
            result = subprocess.run([str(ROOT / 'runtime/scripts/assert-android15-log-history.sh'),
                                     'owned', 'software', 'graphical'], env=env, capture_output=True)
            assert result.returncode == expected, result.stderr

    global_config = dict(DisablePreopt=False, DisablePreoptBootImages=False,
                         RelaxUsesLibraryCheck=False, DisablePreoptModules=[], PreoptFlags=[])
    module = dict(Name='AvatarPicker', DexLocation='/system/priv-app/AvatarPicker/AvatarPicker.apk',
                  EnforceUsesLibraries=True, Archs=['x86_64'], PreoptFlags=None,
                  ClassLoaderContexts={'any': [dict(Name=n, Optional=True, Subcontexts=[],
                      Device='/system_ext/framework/' + n + '.jar') for n in WINDOW_LIBS],
                      '30': [dict(Name='android.test.base')]})
    manifest = ('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                'package="com.android.avatarpicker"><uses-sdk android:targetSdkVersion="35"/>'
                '<application>' + ''.join('<uses-library android:name="' + n +
                '" android:required="false"/>' for n in WINDOW_LIBS) + '</application></manifest>')
    check(global_config, module, manifest, '')
    for key in ['DisablePreopt', 'DisablePreoptBootImages', 'RelaxUsesLibraryCheck']:
        bad = copy.deepcopy(global_config); bad[key] = True
        rejected(check, bad, module, manifest, '')
    bad = copy.deepcopy(module)
    bad['ClassLoaderContexts']['any'].append(dict(Name='android.test.base'))
    rejected(check, global_config, bad, manifest, '')
    bad = copy.deepcopy(module); bad['ClassLoaderContexts']['any'].reverse()
    rejected(check, global_config, bad, manifest, '')
    for key, value in [('EnforceUsesLibraries', False), ('Archs', ['x86']),
                       ('PreoptFlags', ['--compiler-filter=verify'])]:
        bad = copy.deepcopy(module); bad[key] = value
        rejected(check, global_config, bad, manifest, '')
    rejected(check, global_config, module, manifest.replace('required="false"', 'required="true"', 1), '')
    rejected(check, global_config, module, manifest, 'manifest mismatch')
    print('AvatarPicker production/test dependencies, resolved ART inputs and precise runtime rejection passed')


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    elif len(sys.argv) == 3 and sys.argv[1] == '--source':
        source = Path(sys.argv[2])
        check_source(source.read_text())
        check_annotation((source.parent / 'src/main/java/com/android/avatarpicker/data/IllustrationsRepository.kt').read_text())
        print('AvatarPicker production and test dependencies are isolated')
    elif len(sys.argv) == 5:
        paths = list(map(Path, sys.argv[1:]))
        check(json.loads(paths[0].read_text()), json.loads(paths[1].read_text()),
              paths[2].read_text(), paths[3].read_text())
        print('Resolved AvatarPicker manifest and ART context agree; verification remains enabled')
    else:
        sys.exit('usage: android15-avatarpicker-check.py --self-test | --source ANDROID_BP | GLOBAL_JSON MODULE_JSON MANIFEST_XML VERIFICATION_STATUS')
