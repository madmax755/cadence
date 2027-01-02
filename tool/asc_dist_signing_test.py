import base64
import os
import subprocess
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

import asc_dist_signing as signing

P12 = base64.b64encode(b"shared P12").decode()


def profile(bundle_id, cert_id, days, content, state="ACTIVE"):
    return {
        "attributes": {
            "profileType": "IOS_APP_STORE",
            "profileState": state,
            "expirationDate": (
                datetime.now(timezone.utc) + timedelta(days=days)
            ).isoformat(),
            "profileContent": base64.b64encode(content).decode(),
        },
        "relationships": {
            "bundleId": {"data": {"id": bundle_id}},
            "certificates": {"data": [{"id": cert_id}]},
        },
    }


class DistributionSigningTest(unittest.TestCase):
    def setUp(self):
        temp = self.enterContext(TemporaryDirectory())
        self.work = Path(temp)
        self.enterContext(patch.dict(os.environ, clear=True))
        self.connect = self.enterContext(patch.object(signing, "connect"))

    def test_missing_secrets_fail_before_setup(self):
        with self.assertRaisesRegex(signing.Failure, "IOS_DISTRIBUTION_P12_BASE64"):
            signing.setup(self.work)
        os.environ["IOS_DISTRIBUTION_P12_BASE64"] = P12
        with self.assertRaisesRegex(signing.Failure, "IOS_DISTRIBUTION_P12_PASSWORD"):
            signing.setup(self.work)
        self.connect.assert_not_called()
        self.assertEqual(list(self.work.iterdir()), [])

    def test_both_static_profiles_need_no_api(self):
        os.environ["IOS_PROVISIONING_PROFILE_BASE64"] = "YXBw"
        os.environ["IOS_WIDGET_PROFILE_BASE64"] = "d2lkZ2V0"
        self.assertEqual(signing.credentials(self.work, P12), [b"app", b"widget"])
        self.assertEqual((self.work / "signing.p12").read_bytes(), b"shared P12")
        self.connect.assert_not_called()

    def test_each_bundle_reuses_only_an_active_matching_profile(self):
        os.environ["IOS_DISTRIBUTION_CERT_ID"] = "shared"
        api = self.connect.return_value
        api.get_all.side_effect = [
            [
                profile("app", "other", 30, b"wrong cert"),
                profile("widget", "shared", 7, b"near expiry"),
                profile("widget", "shared", 30, b"inactive", state="INVALID"),
                profile("widget", "shared", 30, b"widget"),
                profile("app", "shared", 30, b"app"),
            ],
            [
                {
                    "id": "app",
                    "attributes": {"identifier": signing.BUNDLE, "platform": "IOS"},
                }
            ],
            [
                {
                    "id": "widget",
                    "attributes": {"identifier": signing.WIDGET, "platform": "IOS"},
                }
            ],
        ]
        self.assertEqual(signing.credentials(self.work, P12), [b"app", b"widget"])
        api.request.assert_not_called()

    def test_static_app_profile_and_dynamic_widget_profile(self):
        os.environ["IOS_DISTRIBUTION_CERT_ID"] = "shared"
        os.environ["IOS_PROVISIONING_PROFILE_BASE64"] = "YXBw"
        api = self.connect.return_value
        api.get_all.side_effect = [
            [profile("app", "shared", 30, b"wrong bundle")],
            [
                {
                    "id": "widget",
                    "attributes": {"identifier": signing.WIDGET, "platform": "IOS"},
                }
            ],
        ]
        api.request.return_value = {"data": profile("widget", "shared", 30, b"widget")}
        self.assertEqual(signing.credentials(self.work, P12), [b"app", b"widget"])
        api.request.assert_called_once_with(
            "POST",
            "/v1/profiles",
            body={
                "data": {
                    "type": "profiles",
                    "attributes": {
                        "name": self.work.name + "-widget",
                        "profileType": "IOS_APP_STORE",
                    },
                    "relationships": {
                        "bundleId": {"data": {"type": "bundleIds", "id": "widget"}},
                        "certificates": {
                            "data": [{"type": "certificates", "id": "shared"}]
                        },
                    },
                }
            },
        )

    def test_certificate_id_is_looked_up_by_p12_serial(self):
        api = Mock()
        api.get_all.return_value = [
            {"id": "other", "attributes": {"serialNumber": "88"}},
            {"id": "shared", "attributes": {"serialNumber": "00:ab:cd"}},
        ]
        p12 = self.work / "signing.p12"
        with (
            patch.object(signing, "command", return_value=b"PEM") as extract,
            patch.object(
                signing.subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 0, b"serial=ABCD\n"),
            ) as read_serial,
        ):
            self.assertEqual(signing.distribution_cert_id(api, p12), "shared")
        extract.assert_called_once_with(
            "openssl",
            "pkcs12",
            "-in",
            p12,
            "-clcerts",
            "-nokeys",
            "-passin",
            "env:IOS_DISTRIBUTION_P12_PASSWORD",
        )
        read_serial.assert_called_once_with(
            ["openssl", "x509", "-noout", "-serial"], input=b"PEM", capture_output=True
        )
        api.get_all.assert_called_once_with(
            "/v1/certificates", {"filter[certificateType]": "DISTRIBUTION"}
        )

    def test_cleanup_never_contacts_apple_even_with_old_resource_markers(self):
        signing.register(self.work, "bundle-id", signing.BUNDLE)
        signing.register(self.work, "cert-id", "shared")
        signing.register(self.work, "profile-id", "app")
        signing.register(self.work, "profile-id-widget", "widget")
        signing.cleanup(self.work)
        self.connect.assert_not_called()
        self.assertFalse(self.work.exists())
