# SPDX-License-Identifier: AGPL-3.0-only
# Copyright 2026-present the Unsloth AI Inc. team. All rights reserved. See /studio/LICENSE.AGPL-3.0

"""Release packaging must not ship a bundled install.ps1 with HashMismatch (#19908)."""

from __future__ import annotations

import subprocess
from pathlib import Path

import yaml


REPO = Path(__file__).resolve().parents[2]
WORKFLOW = REPO / ".github" / "workflows" / "release-desktop.yml"
SIGN_SCRIPT = REPO / "studio/src-tauri/windows/sign-install-script-before-bundle.ps1"
VERIFY_SCRIPT = REPO / ".github/scripts/verify-windows-installer-install-ps1.ps1"


def _workflow():
    return yaml.safe_load(WORKFLOW.read_text(encoding = "utf-8"))


def _build_step(name: str) -> str:
    for step in _workflow()["jobs"]["build"]["steps"]:
        if step.get("name") == name:
            return step.get("run", "")
    raise AssertionError(f"build job has no step named {name!r}")


def test_release_no_longer_signs_install_ps1_before_tauri_build() -> None:
    names = [step.get("name", "") for step in _workflow()["jobs"]["build"]["steps"]]
    assert "Sign the bundled install script" not in names, (
        "install.ps1 must be signed in beforeBundleCommand, not in a pre-build release step"
    )


def test_release_verifies_install_ps1_inside_the_windows_installer() -> None:
    names = [step.get("name") for step in _workflow()["jobs"]["build"]["steps"]]
    assert "Verify bundled install.ps1 inside Windows installers" in names
    verify = _build_step("Verify bundled install.ps1 inside Windows installers")
    assert "verify-windows-installer-install-ps1.ps1" in verify
    assert "HashMismatch" not in verify, "verification belongs in the dedicated script"
    build_ix = names.index("Build Windows app")
    verify_ix = names.index("Verify bundled install.ps1 inside Windows installers")
    assert verify_ix > build_ix


def test_sign_before_bundle_script_rejects_crlf_and_requires_trailing_lf() -> None:
    body = SIGN_SCRIPT.read_text(encoding = "utf-8")
    assert "git checkout HEAD -- install.ps1" in body
    assert "contains 13" in body
    assert "ends with a single LF" in body or "0x0A" in body


def test_verify_script_fails_closed_on_hash_mismatch() -> None:
    body = VERIFY_SCRIPT.read_text(encoding = "utf-8")
    assert "HashMismatch" in body
    assert "Get-AuthenticodeSignature" in body
    assert "install.ps1" in body


def test_index_install_ps1_stays_lf_only() -> None:
    shipped = subprocess.run(
        ["git", "show", "HEAD:install.ps1"],
        cwd = REPO,
        check = True,
        capture_output = True,
    ).stdout
    assert b"\r\n" not in shipped, "install.ps1 must stay LF-only for Authenticode signing"
    assert shipped.endswith(b"\n"), "install.ps1 must end with LF before signing"