#!/usr/bin/env python3
"""Exercise the Android 16 LockSettings fallback branches with mocked inputs."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
patch = root / (
    "android/patches/android-16.0.0_r4/"
    "0031-keystore2-keep-locksettings-working-without-binder-sids.patch"
)
diff = patch.read_text()
added = "\n".join(line[1:] for line in diff.splitlines()
                  if line.startswith("+") and not line.startswith("+++"))
gate = re.search(
    r"fn royd_missing_sid_fallback_enabled\(\) -> bool \{.*?\n\}", added, re.S
).group()
features = re.search(
    r"pub fn lock_settings_binder_features\(.*?\n\}", added, re.S
).group()
checks = re.findall(r"        if calling_sid\.is_none\(\).*?\n        \}", added, re.S)
assert len(checks) == 2, "expected only two missing-SID authorisation branches"
assert "KeystorePerm::Unlock | KeystorePerm::ChangeUser" in checks[0]
assert "AppUid::calling() == AID_SYSTEM" in checks[0]
assert "AppUid::calling() == AID_SYSTEM" in checks[1]
assert "access_vector.is_none()" in checks[1]
assert "key.domain == Domain::SELINUX" in checks[1]
assert "key.nspace == LOCK_SETTINGS_NAMESPACE" in checks[1]
assert "features.set_requesting_sid = false" in features
assert added.count("crate::utils::lock_settings_binder_features") == 5
assert 'std::env::var("ROYD_CONTAINER").as_deref() == Ok("1")' in gate
assert 'e.raw_os_error() == Some(libc::ENOENT)' in gate
assert 'keystore2_selinux::is_selinux_enabled() == 0' in gate
assert "fn check_grant_permission" not in added
assert not any("permission::check_" in line for line in diff.splitlines() if line.startswith("-"))

rustc = os.environ.get("ROYD_TEST_RUSTC") or shutil.which("rustc")
if rustc:
    fixture = r'''
use std::cell::Cell;
use std::io;

thread_local! {
    static MARKER: Cell<Option<&'static str>> = const { Cell::new(None) };
    static ERRNO: Cell<i32> = const { Cell::new(0) };
    static SELINUX: Cell<i32> = const { Cell::new(0) };
    static UID: Cell<i64> = const { Cell::new(1000) };
}
mod mock_env {
    pub fn var(name: &str) -> Result<String, ()> {
        assert_eq!(name, "ROYD_CONTAINER");
        super::MARKER.get().map(str::to_owned).ok_or(())
    }
}
mod mock_fs {
    pub fn metadata(path: &str) -> super::io::Result<()> {
        assert_eq!(path, "/sys/fs/selinux/enforce");
        match super::ERRNO.get() {
            0 => Ok(()),
            errno => Err(super::io::Error::from_raw_os_error(errno)),
        }
    }
}
mod libc { pub const ENOENT: i32 = 2; }
mod keystore2_selinux { pub fn is_selinux_enabled() -> i32 { super::SELINUX.get() } }
#[derive(PartialEq)]
struct AppUid(i64);
impl AppUid { fn calling() -> Self { Self(UID.get()) } }
const AID_SYSTEM: AppUid = AppUid(1000);
struct BinderFeatures { set_requesting_sid: bool, unrelated: bool }
#[derive(Copy, Clone, PartialEq)]
enum Domain { SELINUX, APP, GRANT }
struct KeyDescriptor { domain: Domain, nspace: i64 }
#[derive(Copy, Clone)]
enum KeystorePerm { Unlock, ChangeUser, Lock, Reset, AddAuth }
#[derive(Copy, Clone)]
enum KeyPerm { Delete, GetInfo, Rebind, Update, Use, Grant, ReqForcedOp }
'''
    fixture += gate.replace("std::env", "mock_env").replace("std::fs", "mock_fs") + "\n"
    fixture += features.replace("pub fn ", "fn ") + "\n"
    fixture += re.search(r"const LOCK_SETTINGS_NAMESPACE: i64 = \d+;", added).group() + "\n"
    fixture += "fn keystore(calling_sid: Option<&str>, perm: KeystorePerm) -> Result<(), ()> {\n"
    fixture += checks[0] + "\n    Err(())\n}\n"
    fixture += """
fn key(calling_sid: Option<&str>, perm: KeyPerm, key: KeyDescriptor,
       access_vector: Option<u32>) -> Result<(), ()> {
"""
    fixture += checks[1] + "\n    Err(())\n}\n"
    fixture += r'''
fn main() {
    for marker in [None, Some("0"), Some("true"), Some("1")] {
        MARKER.set(marker);
        for errno in [0, 2, 5, 13, 20] {
            ERRNO.set(errno);
            for selinux in [-1, 0, 1] {
                SELINUX.set(selinux);
                let gated = marker == Some("1") && errno == 2 && selinux == 0;
                for requesting in [false, true] {
                    let features = lock_settings_binder_features(BinderFeatures {
                        set_requesting_sid: requesting, unrelated: true,
                    });
                    assert!(features.unrelated);
                    assert_eq!(features.set_requesting_sid, requesting && !gated);
                }
                for uid in [0, 1000, 2000, 10000, 101000] {
                    UID.set(uid);
                    for sid in [None, Some("present")] {
                        let eligible = gated && uid == 1000 && sid.is_none();
                        use KeystorePerm::*;
                        for (perm, allowed) in [(Unlock, true), (ChangeUser, true), (Lock, false),
                                                 (Reset, false), (AddAuth, false)] {
                            assert_eq!(keystore(sid, perm).is_ok(), eligible && allowed);
                        }
                        use KeyPerm::*;
                        for domain in [Domain::SELINUX, Domain::APP, Domain::GRANT] {
                            for nspace in [0, 102, 103, 104] {
                                for access in [None, Some(1)] {
                                    for (perm, allowed) in [(Delete, true), (GetInfo, true),
                                        (Rebind, true), (Update, true), (Use, true),
                                        (Grant, false), (ReqForcedOp, false)] {
                                        let descriptor = KeyDescriptor { domain, nspace };
                                        assert_eq!(key(sid, perm, descriptor, access).is_ok(),
                                            eligible && allowed && domain == Domain::SELINUX
                                                && nspace == 103 && access.is_none());
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
'''
    with tempfile.TemporaryDirectory() as tmp:
        source, binary = Path(tmp) / "policy.rs", Path(tmp) / "policy"
        source.write_text(fixture)
        subprocess.run([rustc, "--edition=2021", str(source), "-o", str(binary)], check=True)
        subprocess.run([binary], check=True)
    print("Mocked Keystore2 gate, caller, namespace, permission and grant controls passed")

print("Android 16 Keystore2 container contract passed")
