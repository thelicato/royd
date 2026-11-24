#!/usr/bin/env python3
"""Check SDK implementation context forwarding and resolved Browser2 artefacts."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PATCH = ROOT / 'android/patches/android-15.0.0_r36/0095-soong-export-sdk-library-contexts.patch'
ANDROID = '{http://schemas.android.com/apk/res/android}'
RUNNER = 'android.test.runner'
DEPENDENCIES = ['android.test.base', 'android.test.mock']


def check(global_config, app, runner, manifest, status, platform):
    for key in ['DisablePreopt', 'DisablePreoptBootImages', 'RelaxUsesLibraryCheck']:
        assert global_config[key] is False, key
    assert 'Browser2' not in global_config['DisablePreoptModules']
    assert global_config['PreoptFlags'] == []
    assert app['Name'] == 'Browser2'
    assert app['DexLocation'] == '/product/app/Browser2/Browser2.apk'
    assert app['EnforceUsesLibraries'] is True
    assert app['Archs'] == ['x86_64']
    assert app['PreoptFlags'] in (None, [])
    assert runner['Name'] == RUNNER
    roots = app['ClassLoaderContexts']['any']
    assert len(roots) == 1 and roots[0]['Name'] == RUNNER
    assert roots[0]['Optional'] is False
    assert roots[0]['Device'] == '/system/framework/' + RUNNER + '.jar'
    children = roots[0]['Subcontexts']
    assert [v['Name'] for v in children] == DEPENDENCIES, 'SDK runtime subtree missing or reordered'
    assert children == runner['ClassLoaderContexts']['any'], 'app and implementation contexts differ'
    for child in children:
        assert child['Optional'] is False and child['Subcontexts'] == []
        assert child['Device'] == '/system/framework/' + child['Name'] + '.jar'
    assert [v['Name'] for v in app['ClassLoaderContexts']['30']] == DEPENDENCIES
    tree = ET.fromstring(manifest)
    assert tree.get('package') == 'org.chromium.webview_shell'
    assert tree.find('uses-sdk').get(ANDROID + 'targetSdkVersion') == '29'
    libraries = list(tree.iter('uses-library'))
    assert len(libraries) == 1 and libraries[0].get(ANDROID + 'name') == RUNNER
    assert libraries[0].get(ANDROID + 'required', 'true') == 'true'
    assert not status.strip(), 'manifest verification failed'
    entries = [v for v in ET.fromstring(platform).iter('library') if v.get('name') == RUNNER]
    assert len(entries) == 1
    assert entries[0].get('dependency').split(':') == DEPENDENCIES
    assert entries[0].get('file') == roots[0]['Device']


def rejected(function, *args):
    try:
        function(*args)
    except (AssertionError, KeyError):
        return
    raise AssertionError('invalid artefacts accepted')


GO_MODEL = '''package forwarding
import ("reflect"; "testing")
type Context struct { Name string; Optional bool; Host, Device string; Subcontexts []*Context }
type ClassLoaderContextMap map[int][]*Context
// Test double for the implementation library, preserving supplied data.
type Library struct { contexts ClassLoaderContextMap }
func (library *Library) ClassLoaderContexts() ClassLoaderContextMap { return library.contexts }
type SdkLibrary struct { Library; implLibraryModule *Library }
'''
GO_TESTS = '''
func TestCompleteContext(t *testing.T) {
    contexts := ClassLoaderContextMap{
        10000: {
            {Name:"base", Host:"out/base.jar", Device:"/system/framework/base.jar"},
            {Name:"optional", Optional:true, Host:"out/optional.jar", Device:"/system/framework/optional.jar",
                Subcontexts:[]*Context{{Name:"nested", Device:"/system/framework/nested.jar"}}},
        },
        30: {{Name:"compat", Optional:true, Device:"/system/framework/compat.jar"}},
    }
    implementation := &Library{contexts:contexts}
    sdk := &SdkLibrary{implLibraryModule:implementation}
    if got := sdk.ClassLoaderContexts(); !reflect.DeepEqual(got, contexts) {
        t.Fatalf("wrong context: got %#v, want required/optional/nested and compatibility contexts", got)
    }
    replacement := ClassLoaderContextMap{10000: {{Name:"replacement"}}}
    implementation.contexts = replacement
    if got := sdk.ClassLoaderContexts(); !reflect.DeepEqual(got, replacement) { t.Fatal("stale implementation context") }
}
func TestNoImplementation(t *testing.T) {
    sdk := &SdkLibrary{}
    if sdk.ClassLoaderContexts() != nil { t.Fatal("API-only SDK acquired runtime context") }
}
func TestEmptyImplementation(t *testing.T) {
    sdk := &SdkLibrary{Library:Library{contexts:ClassLoaderContextMap{10000:{{Name:"wrapper"}}}}, implLibraryModule:&Library{}}
    if sdk.ClassLoaderContexts() != nil { t.Fatal("empty implementation context replaced by wrapper data") }
}
'''


def self_test():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location('patch_context', ROOT / 'android/tests/fixtures/android15/SettingsSearchPatchFixture.py')
    fixture = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fixture)
    before = fixture.sources(PATCH, prefixes=('build/soong/java/',))
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        for relative, text in before.items():
            target = tmp / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text)
        subprocess.run(['patch', '--batch', '-p1', '-i', str(PATCH)], cwd=tmp,
                       check=True, stdout=subprocess.DEVNULL)
        source = (tmp / 'build/soong/java/sdk_library.go').read_text()
        method = re.search(r'(?ms)^func \(module \*SdkLibrary\) ClassLoaderContexts\(\) dexpreopt.ClassLoaderContextMap \{.*?^}', source)
        assert method, 'SDK forwarding method missing'
        actual = method[0].replace('dexpreopt.ClassLoaderContextMap', 'ClassLoaderContextMap')
        for label, forwarding, expected in [('stock', '', False), ('patched', actual, True)]:
            file = tmp / (label + '_test.go')
            file.write_text(GO_MODEL + forwarding + GO_TESTS)
            env = dict(os.environ, GOWORK='off', GOTOOLCHAIN='local')
            result = subprocess.run(['go', 'test', str(file)], env=env, capture_output=True, text=True)
            assert (result.returncode == 0) == expected, result.stdout + result.stderr
            if not expected:
                assert 'wrong context:' in result.stdout, result.stdout + result.stderr
        bins = tmp / 'bin'
        bins.mkdir()
        docker = bins / 'docker'
        docker.write_text("#!/usr/bin/env python3\nimport os,sys\nif sys.argv[1:]==['exec','owned','pidof','audioserver']:print('199')\nelif sys.argv[1:]==['logs','owned']:print(os.environ['SDK_CONTEXT_HISTORY'])\nelse:raise SystemExit(97)\n")
        docker.chmod(0o755)
        for history, expected in [('', 0),
                ('artd: /product/app/Browser2/oat/x86_64/Browser2.odex is kOatContextOutOfDate with filter verify', 1),
                ('artd: /product/app/Browser2/oat/x86_64/Browser2.odex is kOatUpToDate', 0),
                ('artd: /product/app/Unrelated/oat/x86_64/Unrelated.odex is kOatContextOutOfDate with filter verify', 0)]:
            env = dict(os.environ, PATH=str(bins) + os.pathsep + os.environ['PATH'], SDK_CONTEXT_HISTORY=history)
            result = subprocess.run([str(ROOT / 'runtime/scripts/assert-android15-log-history.sh'),
                                     'owned', 'software', 'graphical'], env=env, capture_output=True)
            assert result.returncode == expected, result.stderr
        test_source = (tmp / 'build/soong/java/sdk_library_test.go').read_text()
        for control in ['TestSdkLibraryClassLoaderContexts', 'required-app', 'optional-app', 'stub-app', 'api-only', 'enforceUsesLibs']:
            assert control in test_source, control

    global_config = dict(DisablePreopt=False, DisablePreoptBootImages=False, RelaxUsesLibraryCheck=False,
                         DisablePreoptModules=[], PreoptFlags=[])
    children = [dict(Name=n, Optional=False, Host='out/' + n + '.jar',
                     Device='/system/framework/' + n + '.jar', Subcontexts=[]) for n in DEPENDENCIES]
    runner = dict(Name=RUNNER, ClassLoaderContexts={'any': children})
    app = dict(Name='Browser2', DexLocation='/product/app/Browser2/Browser2.apk',
               EnforceUsesLibraries=True, Archs=['x86_64'], PreoptFlags=None,
               ClassLoaderContexts={'any': [dict(Name=RUNNER, Optional=False,
                   Device='/system/framework/' + RUNNER + '.jar', Subcontexts=copy.deepcopy(children))],
                   '30': [dict(Name=n, Optional=True) for n in DEPENDENCIES]})
    manifest = ('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                'package="org.chromium.webview_shell"><uses-sdk android:targetSdkVersion="29"/>'
                '<application><uses-library android:name="android.test.runner"/></application></manifest>')
    platform = '<permissions><library name="android.test.runner" file="/system/framework/android.test.runner.jar" dependency="android.test.base:android.test.mock"/></permissions>'
    check(global_config, app, runner, manifest, '', platform)
    for key in ['DisablePreopt', 'DisablePreoptBootImages', 'RelaxUsesLibraryCheck']:
        bad = copy.deepcopy(global_config); bad[key] = True
        rejected(check, bad, app, runner, manifest, '', platform)
    cases = []
    bad = copy.deepcopy(app); bad['ClassLoaderContexts']['any'][0]['Subcontexts'] = []; cases.append(bad)
    bad = copy.deepcopy(app); bad['ClassLoaderContexts']['any'][0]['Subcontexts'].reverse(); cases.append(bad)
    bad = copy.deepcopy(app); bad['ClassLoaderContexts']['any'] += children; cases.append(bad)
    bad = copy.deepcopy(app); bad['EnforceUsesLibraries'] = False; cases.append(bad)
    bad = copy.deepcopy(app); bad['PreoptFlags'] = ['--compiler-filter=verify']; cases.append(bad)
    for bad in cases:
        rejected(check, global_config, bad, runner, manifest, '', platform)
    rejected(check, global_config, app, runner, manifest.replace('runner"/', 'base"/'), '', platform)
    rejected(check, global_config, app, runner, manifest, 'verification failed', platform)
    rejected(check, global_config, app, runner, manifest, '', platform.replace(':android.test.mock', ''))
    print('Actual SDK getter forwarding, stock negative control, native fixture and Browser2 artefact contracts passed')


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    elif len(sys.argv) == 7:
        files = list(map(Path, sys.argv[1:]))
        check(*(json.loads(v.read_text()) for v in files[:3]), *(v.read_text() for v in files[3:]))
        print('Resolved Browser2/SDK/runtime contexts agree; manifest and ART verification retained')
    else:
        sys.exit('usage: android15-sdk-library-context-check.py --self-test | GLOBAL_JSON BROWSER_JSON RUNNER_JSON MANIFEST_XML VERIFICATION_STATUS PLATFORM_XML')
