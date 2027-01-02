#!/usr/bin/env python3
# Adapted from Daybreak (MIT). See LICENSE.
"""Cadence TestFlight signing.

Use the shared distribution identity and resolve App Store profiles for both
bundle IDs. Cleanup removes this job’s local signing files.
"""

import argparse
import base64
import hashlib
import json
import os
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
from datetime import datetime, timedelta, timezone
from pathlib import Path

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


def required_secret(name):
    value = os.getenv(name)
    if not value:
        raise Failure(f"Set the required GitHub Actions secret {name}.")
    return value


def normalize_serial(serial):
    return serial.replace(":", "").strip().upper().lstrip("0")


def distribution_cert_id(api, p12):
    configured = os.getenv("IOS_DISTRIBUTION_CERT_ID", "").strip()
    if configured:
        return configured

    # Read the leaf certificate without writing or exporting its private key.
    certificate = command(
        "openssl",
        "pkcs12",
        "-in",
        p12,
        "-clcerts",
        "-nokeys",
        "-passin",
        "env:IOS_DISTRIBUTION_P12_PASSWORD",
    )
    result = subprocess.run(
        ["openssl", "x509", "-noout", "-serial"],
        input=certificate,
        capture_output=True,
    )
    if result.returncode:
        raise Failure(
            "Could not read the distribution certificate serial from the P12."
        )
    serial = normalize_serial(result.stdout.decode().partition("=")[2])
    if not serial:
        raise Failure(
            "The distribution certificate in the P12 has no usable serial number."
        )

    certificates = api.get_all(
        "/v1/certificates", {"filter[certificateType]": "DISTRIBUTION"}
    )
    for cert in certificates:
        if normalize_serial(cert["attributes"].get("serialNumber") or "") == serial:
            return cert["id"]
    raise Failure(
        "No App Store Connect distribution certificate matches the shared P12."
    )


def app_store_profile(api, profiles, identifier, cert_id, name):
    bundles = api.get_all("/v1/bundleIds", {"filter[identifier]": identifier})
    bundle = next(
        (
            item
            for item in bundles
            if item["attributes"]["identifier"] == identifier
            and item["attributes"]["platform"] in ("IOS", "UNIVERSAL")
        ),
        None,
    )
    if not bundle:
        raise Failure(
            f"Register {identifier} and assign App Group {APP_GROUP} before signing."
        )
    bundle_id = bundle["id"]

    cutoff = datetime.now(timezone.utc) + timedelta(days=7)
    for profile in profiles:
        attributes = profile["attributes"]
        relationships = profile["relationships"]
        if (
            attributes["profileType"] == "IOS_APP_STORE"
            and attributes["profileState"] == "ACTIVE"
            and (relationships["bundleId"]["data"] or {}).get("id") == bundle_id
            and any(
                cert["id"] == cert_id for cert in relationships["certificates"]["data"]
            )
            and datetime.fromisoformat(
                attributes["expirationDate"].replace("Z", "+00:00")
            )
            > cutoff
        ):
            log(f"Using an existing App Store profile for {identifier}.")
            return decode(attributes["profileContent"])

    log(f"Creating an App Store profile for {identifier}.")
    request = {
        "data": {
            "type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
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
    return decode(profile["attributes"]["profileContent"])


def credentials(work, p12_base64):
    p12 = work / "signing.p12"
    p12.write_bytes(decode(p12_base64))
    targets = (
        (BUNDLE, os.getenv("IOS_PROVISIONING_PROFILE_BASE64"), ""),
        (WIDGET, os.getenv("IOS_WIDGET_PROFILE_BASE64"), "-widget"),
    )
    if all(static for _, static, _ in targets):
        return [decode(static) for _, static, _ in targets]

    api = connect()
    cert_id = distribution_cert_id(api, p12)
    profiles = api.get_all(
        "/v1/profiles",
        {
            "filter[profileType]": "IOS_APP_STORE",
            "filter[profileState]": "ACTIVE",
            "include": "bundleId,certificates",
        },
    )
    return [
        decode(static)
        if static
        else app_store_profile(api, profiles, identifier, cert_id, work.name + suffix)
        for identifier, static, suffix in targets
    ]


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
    p12 = required_secret("IOS_DISTRIBUTION_P12_BASE64")
    password = required_secret("IOS_DISTRIBUTION_P12_PASSWORD")
    team = os.getenv("APPLE_TEAM_ID", "")
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise Failure("Set APPLE_TEAM_ID to the 10-character Apple Developer team ID.")
    work.mkdir(mode=0o700)
    register(work, "bundle-id", BUNDLE)
    content, widget_content = credentials(work, p12)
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
