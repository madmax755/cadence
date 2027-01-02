"""Publish Cadence's signed AAB to Google Play internal testing."""

import argparse
import json
import os
import re
import sys
from pathlib import Path

from google.auth.exceptions import GoogleAuthError
from google.oauth2 import service_account
from google_auth_httplib2 import AuthorizedHttp
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
from googleapiclient.http import MediaFileUpload
from httplib2 import Http, HttpLib2Error

PACKAGE = "com.maxkendall.cadence"
TRACK = "internal"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"


class UploadError(Exception):
    """An error safe to print in CI."""


def play_credentials(secret):
    if not secret.strip():
        raise UploadError("Set the PLAY_SERVICE_ACCOUNT_JSON repository secret.")
    try:
        account = json.loads(secret)
        if not isinstance(account, dict) or account.get("type") != "service_account":
            raise ValueError
        return service_account.Credentials.from_service_account_info(
            account, scopes=[SCOPE]
        )
    except (GoogleAuthError, ValueError, TypeError, KeyError, AttributeError):
        raise UploadError(
            "PLAY_SERVICE_ACCOUNT_JSON must contain a valid Google service account key."
        ) from None


def execute(request, operation, *, upload_code=None):
    try:
        return request.execute()
    except HttpError as error:
        # The API can reject a previously used code that is absent from the edit.
        # Inspect the response for that case without exposing the response body.
        if upload_code is not None and re.search(
            rb"version\s*code\b[^.\n]*\balready\b|apkUpgradeVersionConflict",
            error.content,
            re.IGNORECASE,
        ):
            raise UploadError(
                f"versionCode {upload_code} already exists on Google Play."
            ) from None
        raise UploadError(f"{operation} failed (HTTP {error.resp.status}).") from None
    except GoogleAuthError:
        raise UploadError(
            f"{operation} could not authenticate to Google Play."
        ) from None
    except (HttpLib2Error, OSError):
        raise UploadError(f"{operation} failed due to a network error.") from None


def upload_internal(edits, media, version_name, version_code):
    edit = execute(edits.insert(packageName=PACKAGE, body={}), "Create Play edit")
    app_edit = {"packageName": PACKAGE, "editId": edit["id"]}
    committed = False
    try:
        bundles = execute(edits.bundles().list(**app_edit), "List Play bundles")
        apks = execute(edits.apks().list(**app_edit), "List Play APKs")
        tracks = execute(edits.tracks().list(**app_edit), "List Play tracks")
        used_codes = {
            int(bundle["versionCode"]) for bundle in bundles.get("bundles", [])
        }
        used_codes.update(int(apk["versionCode"]) for apk in apks.get("apks", []))
        used_codes.update(
            int(code)
            for track in tracks.get("tracks", [])
            for release in track.get("releases", [])
            for code in release.get("versionCodes", [])
        )
        if version_code in used_codes:
            raise UploadError(
                f"versionCode {version_code} already exists on Google Play."
            )
        highest_code = max(used_codes, default=0)
        if version_code <= highest_code:
            raise UploadError(
                f"versionCode {version_code} must be higher than Google Play's "
                f"versionCode {highest_code}. Increase the build number in pubspec.yaml."
            )

        uploaded = execute(
            edits.bundles().upload(**app_edit, media_body=media),
            "Upload signed bundle",
            upload_code=version_code,
        )
        if uploaded.get("versionCode") != version_code:
            raise UploadError(
                f"Google Play did not confirm the expected bundle versionCode {version_code}."
            )
        execute(
            edits.tracks().update(
                **app_edit,
                track=TRACK,
                body={
                    "track": TRACK,
                    "releases": [
                        {
                            "name": version_name,
                            "status": "completed",
                            "versionCodes": [str(version_code)],
                        }
                    ],
                },
            ),
            "Update Play internal track",
        )
        execute(
            edits.commit(**app_edit, changesInReviewBehavior="ERROR_IF_IN_REVIEW"),
            "Commit Play internal release",
        )
        committed = True
    finally:
        if not committed:
            try:
                execute(edits.delete(**app_edit), "Discard Play edit")
            except UploadError as error:
                print(f"::warning::{error}", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("version_name")
    parser.add_argument("version_code", type=int)
    args = parser.parse_args()
    if args.version_code < 1:
        parser.error("version_code must be positive")
    try:
        credentials = play_credentials(os.environ.pop("PLAY_SERVICE_ACCOUNT_JSON", ""))
        media = MediaFileUpload(
            str(args.bundle), mimetype="application/octet-stream", resumable=True
        )
        http = AuthorizedHttp(credentials, http=Http(timeout=300))
        with build("androidpublisher", "v3", http=http) as service:
            upload_internal(
                service.edits(), media, args.version_name, args.version_code
            )
    except UploadError as error:
        sys.exit(f"::error::Play upload failed. {error}")
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        sys.exit(
            "::error::Play upload failed while reading the bundle or Play response."
        )
    print(
        f"Published Cadence {args.version_name} (versionCode {args.version_code}) "
        "to Google Play internal testing."
    )


if __name__ == "__main__":
    main()
