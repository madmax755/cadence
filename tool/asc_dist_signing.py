#!/usr/bin/env python3
# Adapted from Daybreak (MIT). See LICENSE.
"""Cadence TestFlight signing.

Use a supplied distribution identity and App Store profiles when available.
Otherwise create temporary credentials through App Store Connect. Cleanup only
removes files and Apple resources recorded by setup for this runner job.
"""

import argparse
import base64
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BUNDLE = "com.maxkendall.cadence"
WIDGET = "com.maxkendall.cadence.widgets"
APP_GROUP = "group.com.maxkendall.cadence"
APP_ID = "6853724562"
API_BASE = "https://api.appstoreconnect.apple.com"
TOKEN_LIFETIME = 600
RETRIES = 3


class Failure(Exception):
    """A message safe to show in the workflow log."""


class ApiFailure(Failure):
    def __init__(self, message, status):
        super().__init__(message)
        self.status = status


def log(message):
    print(message, flush=True)


def warn(message):
    log(f"::warning::{message}")


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _der_read(data, pos, tag):
    """Reads one DER element with the given tag at pos; returns (value, next)."""
    if pos >= len(data) or data[pos] != tag:
        raise ValueError(f"DER: expected tag 0x{tag:02x} at {pos}")
    pos += 1
    if pos >= len(data):
        raise ValueError("DER: truncated length")
    length = data[pos]
    pos += 1
    if length & 0x80:
        n = length & 0x7F
        if n == 0 or n > 4 or pos + n > len(data):
            raise ValueError("DER: bad long-form length")
        length = int.from_bytes(data[pos : pos + n], "big")
        pos += n
    if pos + length > len(data):
        raise ValueError("DER: element runs past the end")
    return data[pos : pos + length], pos + length


def der_to_raw_ecdsa(der, size=32):
    """ECDSA-Sig-Value ::= SEQUENCE { r INTEGER, s INTEGER } -> r || s."""
    seq, end = _der_read(der, 0, 0x30)
    if end != len(der):
        raise ValueError("DER: trailing bytes after the signature")
    r, pos = _der_read(seq, 0, 0x02)
    s, pos = _der_read(seq, pos, 0x02)
    if pos != len(seq):
        raise ValueError("DER: trailing bytes in the signature sequence")
    out = b""
    for part in (r, s):
        part = part.lstrip(b"\x00")
        if len(part) > size:
            raise ValueError("DER: integer longer than the curve size")
        out += part.rjust(size, b"\x00")
    return out


def make_jwt(key_id, issuer_id, key_path, openssl="openssl", now=None):
    now = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + TOKEN_LIFETIME,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode())
    )
    proc = subprocess.run(
        [openssl, "dgst", "-sha256", "-sign", key_path],
        input=signing_input.encode(),
        capture_output=True,
    )
    if proc.returncode != 0:
        raise Failure(
            "openssl could not sign the API token with the .p8 key "
            f"(exit {proc.returncode}). Is it an EC P-256 private key?"
        )
    raw = der_to_raw_ecdsa(proc.stdout)
    return signing_input + "." + b64url(raw)


# ------------------------------------------------------------ REST API client


class Api:
    def __init__(self, key_id, issuer_id, key_path, openssl):
        self.key_id, self.issuer_id, self.key_path = key_id, issuer_id, key_path
        self.openssl = openssl
        self._token, self._token_time = None, 0.0

    def _auth(self):
        if self._token is None or time.time() - self._token_time > TOKEN_LIFETIME / 2:
            self._token = make_jwt(
                self.key_id, self.issuer_id, self.key_path, self.openssl
            )
            self._token_time = time.time()
        return "Bearer " + self._token

    def request(self, method, path, query=None, body=None):
        url = path if path.startswith("http") else API_BASE + path
        if not url.startswith(API_BASE + "/v1/"):
            raise Failure("Unexpected App Store Connect URL.")
        if query:
            url += "?" + urllib.parse.urlencode(query)
        data = json.dumps(body).encode() if body is not None else None
        what = f"{method} {urllib.parse.urlsplit(url).path}"
        for attempt in range(1, RETRIES + 1):
            req = urllib.request.Request(url, data=data, method=method)
            req.add_unredirected_header("Authorization", self._auth())
            req.add_header("Accept", "application/json")
            if data is not None:
                req.add_header("Content-Type", "application/json")
            retry_reason = None
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    raw = resp.read()
                    return json.loads(raw) if raw.strip() else {}
            except urllib.error.HTTPError as e:
                status = e.code
                if method == "DELETE" and status == 404:
                    return {}
                try:
                    payload = json.loads(e.read() or b"{}")
                except (ValueError, OSError):
                    payload = {}
                errors = describe_errors(payload)
                if (
                    method != "POST"
                    and (status >= 500 or status == 429)
                    and attempt < RETRIES
                ):
                    retry_reason = f"HTTP {status}{errors}"
                else:
                    raise ApiFailure(f"{what} failed: HTTP {status}{errors}", status)
            except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
                reason = getattr(e, "reason", e)
                if method != "POST" and attempt < RETRIES:
                    retry_reason = f"network error: {reason}"
                else:
                    raise Failure(f"{what} failed: network error: {reason}")
            delay = 5 * 2 ** (attempt - 1)
            log(
                f"{what}: {retry_reason}; retrying in {delay}s ({attempt}/{RETRIES - 1})"
            )
            time.sleep(delay)
        raise AssertionError("unreachable")

    def get_all(self, path, query):
        items, url, q = [], path, dict(query, limit=200)
        while url:
            page = self.request("GET", url, q)
            items.extend(page.get("data") or [])
            url, q = (page.get("links") or {}).get("next"), None
        return items


def describe_errors(payload):
    errors = payload.get("errors") if isinstance(payload, dict) else None
    if not errors:
        return ""
    parts = []
    for err in errors:
        bits = [str(err.get(k)) for k in ("code", "title", "detail") if err.get(k)]
        parts.append(" / ".join(bits))
    return ": " + "; ".join(parts)


def command(*argv):
    # Never include tool arguments or stderr containing credentials in the log.
    result = subprocess.run(argv, capture_output=True)
    if result.returncode:
        raise Failure(f"{argv[0]} {argv[1]} failed (exit {result.returncode}).")
    return result.stdout


def connect():
    return Api(
        os.environ["APP_STORE_CONNECT_KEY_ID"].strip(),
        os.environ["APP_STORE_CONNECT_ISSUER_ID"].strip(),
        os.environ["KEY_PATH"],
        "openssl",
    )


def run_dir():
    run = os.environ["GITHUB_RUN_ID"]
    attempt = os.environ["GITHUB_RUN_ATTEMPT"]
    if not run.isdigit() or not attempt.isdigit():
        raise Failure("Expected a GitHub Actions run and attempt number.")
    return (
        Path(os.environ["RUNNER_TEMP"]).resolve() / f"cadence-signing-{run}-{attempt}"
    )


def register(work, key, value):
    # Persist each resource immediately so cleanup can handle partial setup.
    (work / key).write_text(value, encoding="utf-8")


def decode(value):
    return base64.b64decode("".join(value.split()), validate=True)


def issue_pair(work):
    api = connect()
    key = work / "distribution.pem"
    csr = command(
        "openssl",
        "req",
        "-new",
        "-newkey",
        "rsa:2048",
        "-nodes",
        "-keyout",
        key,
        "-subj",
        "/CN=Cadence CI",
    ).decode()
    cert = api.request(
        "POST",
        "/v1/certificates",
        body={
            "data": {
                "type": "certificates",
                "attributes": {
                    "certificateType": "IOS_DISTRIBUTION",
                    "csrContent": csr,
                },
            }
        },
    )["data"]
    register(work, "cert-id", cert["id"])

    def issue_profile(identifier, suffix):
        bundles = api.get_all("/v1/bundleIds", {"filter[identifier]": identifier})
        bundle = next(
            (
                b
                for b in bundles
                if b["attributes"]["identifier"] == identifier
                and b["attributes"]["platform"] in ("IOS", "UNIVERSAL")
            ),
            None,
        )
        if not bundle:
            raise Failure(
                f"Register {identifier} and assign App Group {APP_GROUP} before signing."
            )
        request = {
            "data": {
                "type": "profiles",
                "attributes": {
                    "name": work.name + suffix,
                    "profileType": "IOS_APP_STORE",
                },
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
                    "certificates": {
                        "data": [{"type": "certificates", "id": cert["id"]}]
                    },
                },
            }
        }
        try:
            profile = api.request("POST", "/v1/profiles", body=request)["data"]
        except ApiFailure as error:
            if error.status in (400, 409, 422):
                raise Failure(
                    f"Could not create an App Store profile for {identifier}. Verify App Group "
                    f"{APP_GROUP} is assigned to it in the Apple Developer portal. {error}"
                ) from error
            raise
        register(work, "profile-id" + suffix, profile["id"])
        return decode(profile["attributes"]["profileContent"])

    der = work / "certificate.cer"
    der.write_bytes(decode(cert["attributes"]["certificateContent"]))
    command("openssl", "x509", "-inform", "DER", "-in", der, "-out", work / "cert.pem")
    password = secrets.token_urlsafe(32)
    register(work, "password", password)
    command(
        "openssl",
        "pkcs12",
        "-export",
        # Use the PKCS#12 format supported by macOS security import.
        "-keypbe",
        "PBE-SHA1-3DES",
        "-certpbe",
        "PBE-SHA1-3DES",
        "-macalg",
        "sha1",
        "-inkey",
        key,
        "-in",
        work / "cert.pem",
        "-out",
        work / "signing.p12",
        "-passout",
        f"file:{work / 'password'}",
    )
    return password, issue_profile(BUNDLE, ""), issue_profile(WIDGET, "-widget")


def credentials(work):
    p12 = os.getenv("IOS_DISTRIBUTION_P12_BASE64")
    password = os.getenv("IOS_DISTRIBUTION_P12_PASSWORD")
    profile = os.getenv("IOS_PROVISIONING_PROFILE_BASE64")
    widget = os.getenv("IOS_WIDGET_PROFILE_BASE64")
    if not (p12 or password or profile or widget):
        if os.getenv("UPLOAD") != "true":
            raise Failure(
                "A signed IPA with upload=false requires IOS_DISTRIBUTION_P12_BASE64, "
                "IOS_DISTRIBUTION_P12_PASSWORD, IOS_PROVISIONING_PROFILE_BASE64 "
                "and IOS_WIDGET_PROFILE_BASE64."
            )
        log("Creating a temporary distribution identity and two App Store profiles.")
        return issue_pair(work)
    if not (p12 and password and profile and widget):
        raise Failure(
            "Supply the P12, its password and both provisioning profiles together."
        )
    log("Using the supplied distribution identity and App Store profiles.")
    (work / "signing.p12").write_bytes(decode(p12))
    return password, decode(profile), decode(widget)


def install_identity(work, password, app_profile, widget_profile):
    keychain = work / "signing.keychain-db"
    secret = secrets.token_urlsafe(32)
    existing = [
        line.strip().strip('"')
        for line in command("security", "list-keychains", "-d", "user")
        .decode()
        .splitlines()
    ]
    command("security", "create-keychain", "-p", secret, keychain)
    command("security", "set-keychain-settings", "-lut", "3600", keychain)
    command("security", "unlock-keychain", "-p", secret, keychain)
    command("security", "list-keychains", "-d", "user", "-s", keychain, *existing)
    command(
        "security",
        "import",
        work / "signing.p12",
        "-k",
        keychain,
        "-f",
        "pkcs12",
        "-P",
        password,
        "-T",
        "/usr/bin/codesign",
        "-T",
        "/usr/bin/security",
    )
    command(
        "security",
        "set-key-partition-list",
        "-S",
        "apple-tool:,apple:",
        "-s",
        "-k",
        secret,
        keychain,
    )

    # Xcode identifies signing identities by the certificate's SHA-1 fingerprint.
    certificates = set(app_profile["DeveloperCertificates"]) & set(
        widget_profile["DeveloperCertificates"]
    )
    permitted = {hashlib.sha1(cert).hexdigest().upper() for cert in certificates}
    listing = command("security", "find-identity", "-v", "-p", "codesigning", keychain)
    for fingerprint, name in re.findall(
        r'([0-9A-F]{40}) "([^"\r\n]+)"', listing.decode()
    ):
        if fingerprint in permitted:
            return fingerprint, name
    raise Failure(
        "Both provisioning profiles must match a valid distribution identity in the P12."
    )


def install_profile(work, content, identifier, suffix, team):
    source = work / f"profile{suffix}.mobileprovision"
    source.write_bytes(content)
    profile = plistlib.loads(command("security", "cms", "-D", "-i", source))
    entitlements = profile["Entitlements"]
    if (
        entitlements.get("application-identifier") != f"{team}.{identifier}"
        or entitlements.get("com.apple.developer.team-identifier") != team
        or entitlements.get("get-task-allow")
        or profile.get("ProvisionedDevices")
        or profile.get("ProvisionsAllDevices")
    ):
        raise Failure(
            f"Expected an App Store profile for {identifier} and the configured Apple team."
        )
    if APP_GROUP not in entitlements.get("com.apple.security.application-groups", []):
        raise Failure(
            f"The App Store profile for {identifier} is missing App Group {APP_GROUP}. "
            "Assign the group to this bundle ID in the Apple Developer portal and regenerate the profile."
        )
    if profile["ExpirationDate"] <= datetime.now(timezone.utc).replace(tzinfo=None):
        raise Failure(f"The App Store profile for {identifier} has expired.")
    uuid = profile["UUID"]
    if not re.fullmatch(r"[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}", uuid):
        raise Failure(f"Invalid provisioning profile UUID for {identifier}.")
    destination = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    destination.mkdir(parents=True, exist_ok=True)
    target = destination / f"{uuid}.mobileprovision"
    if not target.exists():
        with target.open("xb") as f:
            f.write(content)
        register(work, f"installed-uuid{suffix}", uuid)
    elif target.read_bytes() != content:
        raise Failure(f"A different provisioning profile already exists at {target}.")

    return profile


def setup(work):
    team = os.getenv("APPLE_TEAM_ID", "")
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise Failure("Set APPLE_TEAM_ID to the 10-character Apple Developer team ID.")
    work.mkdir(mode=0o700)
    register(work, "bundle-id", BUNDLE)
    password, content, widget_content = credentials(work)
    app = install_profile(work, content, BUNDLE, "", team)
    widget = install_profile(work, widget_content, WIDGET, "-widget", team)
    fingerprint, name = install_identity(work, password, app, widget)
    outputs = {
        "signing_sha1": fingerprint,
        "signing_identity": name,
        "app_profile": app["UUID"],
        "widget_profile": widget["UUID"],
    }
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
        for key, value in outputs.items():
            print(f"{key}={value}", file=f)


def cleanup(work):
    marker = work / "bundle-id"
    if work.is_symlink() or not marker.is_file() or marker.read_text() != BUNDLE:
        return
    error_count = 0
    for name, resource in [
        ("profile-id-widget", "profiles"),
        ("profile-id", "profiles"),
        ("cert-id", "certificates"),
    ]:
        if (work / name).exists():
            identifier = (work / name).read_text()
            if not re.fullmatch(r"[A-Za-z0-9-]+", identifier):
                warn(f"Skipping unexpected resource ID in {name}.")
                error_count += 1
                continue
            try:
                connect().request("DELETE", f"/v1/{resource}/{identifier}")
            except (Failure, OSError, ValueError, KeyError) as error:
                warn(f"Could not remove temporary {resource}/{identifier}: {error}")
                error_count += 1
    try:
        for suffix in ("", "-widget"):
            installed = work / f"installed-uuid{suffix}"
            if installed.exists():
                uuid = installed.read_text()
                if re.fullmatch(r"[a-fA-F0-9-]{36}", uuid):
                    destination = (
                        Path.home()
                        / "Library/Developer/Xcode/UserData/Provisioning Profiles"
                    )
                    target = destination / f"{uuid}.mobileprovision"
                    source = work / f"profile{suffix}.mobileprovision"
                    if target.exists() and target.read_bytes() == source.read_bytes():
                        target.unlink()
    finally:
        remove_keychain_and_workdir(work)
    if error_count:
        raise Failure(
            "Could not remove all temporary App Store Connect signing resources."
        )


def remove_keychain_and_workdir(work):
    keychain = work / "signing.keychain-db"
    try:
        if keychain.exists():
            command("security", "delete-keychain", keychain)
    finally:
        shutil.rmtree(work)


def build_status(args):
    """Report App Store Connect's processing state of an uploaded build."""
    api = connect()
    deadline = time.monotonic() + args.wait
    while True:
        builds = api.get_all(
            "/v1/builds", {"filter[app]": APP_ID, "filter[version]": args.build_number}
        )
        if builds:
            state = builds[0]["attributes"]["processingState"]
            log(
                f"App Store Connect build {args.build_number} processing state: {state}"
            )
            if state == "VALID":
                return 0
            if state != "PROCESSING":
                raise Failure(
                    f"App Store Connect processing ended with {state} for build {args.build_number}."
                )
        else:
            log(
                f"App Store Connect does not list build {args.build_number} yet (app id {APP_ID})."
            )
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            warn(
                f"Upload finished. App Store Connect is still processing or indexing build {args.build_number}."
            )
            return 0
        time.sleep(min(30, remaining))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["setup", "cleanup", "build-status"])
    parser.add_argument("--build-number", default=os.getenv("BUILD_NUMBER"))
    parser.add_argument("--wait", type=int, default=int(os.getenv("WAIT_SECONDS") or 0))
    args = parser.parse_args()
    os.umask(0o077)
    if args.command == "cleanup":
        cleanup(run_dir())
    elif args.command == "setup":
        setup(run_dir())
    elif args.build_number:
        return build_status(args)
    else:
        raise Failure("Enter a build number to check.")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (Failure, OSError, ValueError, KeyError) as error:
        sys.exit(f"::error::{error}")
