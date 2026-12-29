# Cadence releases

The owner wants this and future APK updates published automatically after checks pass. For an APK update, increment the version and build number, run local formatting checks, Flutter analysis and tests, and verify the signed ARM64 release APK. Push the verified commit to main and publish a GitHub release tagged v<version> with the APK attached. Verify the published download. Keep personal exports, credentials and signing keys out of Git and release assets.
