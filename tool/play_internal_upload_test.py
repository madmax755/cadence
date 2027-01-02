import io
import unittest
from unittest.mock import Mock, call

from googleapiclient.errors import HttpError
from googleapiclient.http import MediaIoBaseUpload
from httplib2 import Response

from play_internal_upload import (
    PACKAGE,
    UploadError,
    play_credentials,
    upload_internal,
)


class PlayUploadTest(unittest.TestCase):
    def setUp(self):
        self.edits = Mock()
        self.app_edit = {"packageName": PACKAGE, "editId": "edit-id"}
        self.edits.insert.return_value.execute.return_value = {"id": "edit-id"}
        self.bundles = self.edits.bundles.return_value
        self.apks = self.edits.apks.return_value
        self.tracks = self.edits.tracks.return_value
        self.bundles.list.return_value.execute.return_value = {"bundles": []}
        self.apks.list.return_value.execute.return_value = {"apks": []}
        self.tracks.list.return_value.execute.return_value = {
            "tracks": [{"track": "alpha", "releases": [{"versionCodes": ["4"]}]}]
        }
        self.bundles.upload.return_value.execute.return_value = {"versionCode": 5}
        self.media = MediaIoBaseUpload(
            io.BytesIO(b"mock AAB"), "application/octet-stream"
        )

    def upload(self):
        upload_internal(self.edits, self.media, "1.4.0", 5)

    def test_publishes_completed_internal_release(self):
        self.upload()
        self.edits.insert.assert_called_once_with(packageName=PACKAGE, body={})
        self.bundles.upload.assert_called_once_with(
            **self.app_edit, media_body=self.media
        )
        self.tracks.update.assert_called_once_with(
            **self.app_edit,
            track="internal",
            body={
                "track": "internal",
                "releases": [
                    {"name": "1.4.0", "status": "completed", "versionCodes": ["5"]}
                ],
            },
        )
        self.edits.assert_has_calls(
            [
                call.tracks().update().execute(),
                call.commit(
                    **self.app_edit, changesInReviewBehavior="ERROR_IF_IN_REVIEW"
                ),
                call.commit().execute(),
            ]
        )
        self.edits.delete.assert_not_called()

    def test_rejects_version_code_on_another_track_before_upload(self):
        self.tracks.list.return_value.execute.return_value = {
            "tracks": [{"track": "alpha", "releases": [{"versionCodes": ["5"]}]}]
        }
        with self.assertRaisesRegex(UploadError, "versionCode 5 already exists"):
            self.upload()
        self.bundles.upload.assert_not_called()
        self.edits.commit.assert_not_called()
        self.edits.delete.assert_called_once_with(**self.app_edit)

    def test_rejects_duplicate_bundle_unassigned_to_a_track(self):
        self.bundles.list.return_value.execute.return_value = {
            "bundles": [{"versionCode": 5}]
        }
        with self.assertRaisesRegex(UploadError, "versionCode 5 already exists"):
            self.upload()
        self.bundles.upload.assert_not_called()

    def test_rejects_code_below_existing_apk(self):
        self.apks.list.return_value.execute.return_value = {
            "apks": [{"versionCode": 6}]
        }
        with self.assertRaisesRegex(
            UploadError, "higher than Google Play's versionCode 6"
        ):
            self.upload()
        self.bundles.upload.assert_not_called()

    def test_reports_duplicate_from_upload_endpoint(self):
        self.bundles.upload.return_value.execute.side_effect = HttpError(
            Response({"status": "403"}),
            b'{"error":{"message":"Version code 5 has already been used."}}',
        )
        with self.assertRaisesRegex(UploadError, "versionCode 5 already exists"):
            self.upload()
        self.tracks.update.assert_not_called()
        self.edits.commit.assert_not_called()
        self.edits.delete.assert_called_once_with(**self.app_edit)

    def test_mismatched_uploaded_version_is_not_published(self):
        self.bundles.upload.return_value.execute.return_value = {"versionCode": 6}
        with self.assertRaisesRegex(UploadError, "expected bundle versionCode 5"):
            self.upload()
        self.tracks.update.assert_not_called()
        self.edits.commit.assert_not_called()
        self.edits.delete.assert_called_once_with(**self.app_edit)

    def test_upload_error_does_not_expose_api_body(self):
        self.bundles.upload.return_value.execute.side_effect = HttpError(
            Response({"status": "403"}), b'{"error":{"message":"private response"}}'
        )
        with self.assertRaises(UploadError) as caught:
            self.upload()
        self.assertEqual(
            str(caught.exception), "Upload signed bundle failed (HTTP 403)."
        )
        self.tracks.update.assert_not_called()
        self.edits.commit.assert_not_called()
        self.edits.delete.assert_called_once_with(**self.app_edit)

    def test_failed_commit_discards_edit(self):
        self.edits.commit.return_value.execute.side_effect = HttpError(
            Response({"status": "409"}), b"{}"
        )
        with self.assertRaisesRegex(UploadError, "Commit Play internal release failed"):
            self.upload()
        self.edits.delete.assert_called_once_with(**self.app_edit)

    def test_missing_credentials(self):
        with self.assertRaisesRegex(UploadError, "Set the PLAY_SERVICE_ACCOUNT_JSON"):
            play_credentials(" ")

    def test_malformed_credentials(self):
        with self.assertRaisesRegex(UploadError, "valid Google service account key"):
            play_credentials("{")
