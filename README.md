# Cadence

Cadence is a free, open-source habit tracker for Android and iPhone, built with Flutter. Check in with one tap, watch each habit fill in as a heatmap, keep streaks that respect rest days, and see your habits on the home screen with interactive widgets. Moving from HabitKit? Import your HabitKit JSON export and keep your history. No account, no ads and no subscription. Licensed under MIT.

**Website: [cadence.maxkendall.com](https://cadence.maxkendall.com)** · [Android APK on GitHub Releases](https://github.com/madmax755/cadence/releases) · [Import from HabitKit](#import-from-habitkit)

![Cadence dashboard](docs/desktop.png)

## Getting started

This project was built with Flutter 3.50.4, Dart 3.14.4 and Java 17.

```sh
flutter pub get
flutter run
```

For web development, use `flutter run -d chrome`. To generate a static web build with local CanvasKit files, use `flutter build web --release --no-web-resources-cdn`. Serve the contents of `build/web` from the root of a web host.

On first launch Cadence creates six sample habits with fictional check-in histories. **Settings → Remove example habits** clears samples and their check-ins. Habits you create or save through the editor are preserved. Editing an example retains its sample history, so start with a new habit for a clean record.

## Import from HabitKit

1. Open **Settings → Import from HabitKit → Choose JSON file** and select the original HabitKit v2 export.
2. Review the active and archived habit counts. The check-in total counts each habit once for each local date with a positive amount. To keep the example habits and their history, uncheck the removal option.
3. Select **Import habits** to save. Visit **Settings → Archived habits** to view archived calendars or restore individual habits.

The importer uses the time-zone offset on each record, including dates near daylight-saving transitions. It preserves zero and repeated counts, descriptions, current targets and active order. Colors and icons use the closest Cadence equivalents. Re-importing the same export is safe. Habits are matched by source ID. New dates and higher counts merge without duplicating check-ins or overwriting local names, archive choices or corrections to unchanged dates.

Cadence tracks a single check-in per habit per day. The calendar shows imported counts above one. Weekly goals appear as Monday-to-date progress alongside daily statistics. Historical schedule changes, notifications, categories and notes are not recreated. Inverse habits are unsupported and will stop the import before any changes are saved. The importer uses local storage only. Archived habits are excluded from widgets and reviews.

## Tracking

- Tap **+** to check in. Tap the checkmark to undo. Select a card for its monthly calendar, statistics, editing and deletion. Tap a past day to correct your history.
- Habit days start at 4:00 a.m. local time. Change the cutoff in **Settings → Day starts at**. After-midnight check-ins before the cutoff count toward the previous day.
- Choose the date in the landscape banner to review a past day. The return arrow takes you back to today.
- Use the filter to show unfinished, completed or off-schedule habits. The latter includes habits that started after the selected day.
- Each heatmap column runs Monday through Sunday. Brightness increases with consecutive check-ins. The outlined cell marks an open day at the end of the chart. Choose 20, 24 or 30 weeks in Settings.
- The streak counts consecutive scheduled check-ins and skips rest days. An unfinished current day keeps yesterday’s streak until the day ends. An extra check-in on a rest day counts toward the total. Changing weekdays recalculates historical statistics under the new schedule.
- Insights cover rolling 7, 30 and 90 day windows including today. The percentage uses scheduled check-ins as the denominator.

## Habit reminders

On Android and iOS, turn on **Daily reminder** when creating or editing a habit, then tap the time to choose when to be reminded. Cadence asks for notification permission when you turn on the reminder. Reminders run locally on the habit’s selected weekdays, and tapping one opens Cadence. Android may deliver reminders later to save power. Open Cadence after changing time zones to update the schedule.

Archive a habit from its detail sheet to pause its reminder. Restoring the habit reactivates it. On iOS, up to 64 repeats can be queued. An everyday habit uses one repeat, and a habit with selected weekdays uses one repeat per selected day.

## Home screen widgets

**Habit checklist** has a row for every active habit, including rest days. Each compact row starts with the habit icon. The squares show one day each, oldest on the left through yesterday on the right. A colored square means you checked in. The checkbox at the end is for today. Tap anywhere on the row to toggle it. The total counts only the selected habits. On Android, scroll vertically for more habits or widen the widget for more days. The large iOS widget has page arrows when more than eight habits are selected.

To customize it, open **Widgets → Habit checklist → Choose habits & order**. Tick the habits to include, drag the handles, then tap **Save checklist**. The widget and preview share the same order across all copies, independent of the dashboard and Today widget. New habits appear at the end. Archived habits stay hidden.

**Today** shows the first three scheduled habits and the total for the day. Tap a habit to toggle it. Change the order from **Widgets → Reorder habits**. This also updates the dashboard order.

**Habit grid** shows 18 weeks of history for one habit. Choose that habit in **Widgets**. All copies use the same selection. Tap the check-in control to update the grid. The in-app previews also make real check-ins.

### Android

Build with `flutter build apk --release`. Open Cadence once, then use **Widgets → Add to home screen**. If your launcher does not support pinning, long-press the home screen and find Cadence in the widget picker. The app and all three providers share private Android preferences. Widget changes are read on resume.

The Android application ID is `com.maxkendall.cadence`. For local release signing, create `android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Use an absolute keystore path or one relative to `android/app`. Release builds use the debug key when this file is absent.

### iOS

The app targets iOS 15 and later. The interactive WidgetKit extension uses App Intents and requires iOS 17 or later.

1. On a Mac, run `flutter pub get` and open `ios/Runner.xcworkspace` with Xcode.
2. Choose your signing team for Runner (`com.maxkendall.cadence`) and CadenceWidgets (`com.maxkendall.cadence.widgets`).
3. Register `group.com.maxkendall.cadence` and enable it for both targets. Both targets reference `ios/Runner/Runner.entitlements`.
4. Build Runner, open it once and add Cadence through the Home Screen widget gallery. Check that a widget tap updates the app and that a change in the app updates all three widgets.

The web build provides interactive previews. Native widgets require the installed mobile app. Operating systems control background refresh timing.

## Cutting a release

1. Update `pubspec.yaml` to `X.Y.Z+BUILD`. Android uses `X.Y.Z` as the version name and `BUILD` as its version code. Choose a build number higher than every version code already on Google Play. iOS uses `X.Y.Z` with a build number of 2000 plus the GitHub Actions workflow run number.
2. Run the formatting checks, `flutter analyze` and `flutter test`. Verify the signed ARM64 APK, merge the release commit to `main`, then push the matching tag `vX.Y.Z` at that commit. Prerelease tags such as `v1.2.3-rc1` are ignored.
3. Check that **Android release** published the completed release to **Google Play → Internal testing** and that **iOS TestFlight** finished processing the build in TestFlight. The workflows target internal testing and TestFlight only, with no App Store review submission.
4. Download the signed ARM64 APK and `SHA256SUMS` from the Android workflow artifact. Verify the checksum, attach the APK to the matching GitHub release, and verify the published download.

The Android workflow verifies and stores the universal APK, ARM64 APK and AAB before publishing the bundle. Configure `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` for signing. Set `PLAY_SERVICE_ACCOUNT_JSON` to a service account key with permission to release Cadence to testing tracks.

For a manual **Android release** run, clear **Upload the signed bundle to Google Play internal testing** to build signed artifacts only. For a manual **iOS TestFlight** run, optionally select a release tag and enable **Upload to TestFlight** to publish. The iOS upload option defaults to off for manual runs.

## Back up and restore

Open **Settings → Back up and restore → Export backup** to save a JSON file containing your active and archived habits, check-ins, reminders and journal settings. Keep the file somewhere you can access if you switch devices or clear app data.

Choose **Import backup**, select the saved JSON file and confirm **Replace journal** to restore it. Cadence supports backups up to 16 MB and checks the file before asking for confirmation. To bring in another HabitKit export, use **Import from HabitKit** in Settings.

Reminder schedules use the destination device’s local time. If Cadence has yet to request notification permission on that device, turn a reminder off and back on in the habit editor to show the prompt.

## Storage and checks

There is no account or cloud sync. Android uses private preferences, iOS uses shared App Group defaults and web uses browser storage. Clearing app or browser data removes history. Settings and history are stored together as JSON.

```sh
flutter analyze
flutter test
flutter test --update-goldens docs/render.dart
```

The last command regenerates the screenshots using the current date. The tests cover offline reviews, backup and restore, and simulated widget storage. Verify launcher pinning, background refresh and WidgetKit signing on real devices before distribution.

Inter is bundled under the [SIL Open Font License](assets/OFL.txt). The interface uses Lucide icons and a custom pixel-art landscape.
