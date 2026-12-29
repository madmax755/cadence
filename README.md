# Cadence

A Flutter habit journal for Android, iOS and the web. Check in from the dashboard or your phone’s home screen. The calendar, heatmaps, insights and optional AI coach all read the same local history.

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

Cadence tracks a single check-in per habit per day. The calendar shows imported counts above one. Weekly goals appear as Monday-to-date progress alongside daily statistics. Historical schedule changes, notifications, categories and notes are not recreated. Inverse habits are unsupported and will stop the import before any changes are saved. The importer uses local storage only. Archived habits are excluded from widgets and AI requests.

## Tracking

- Tap **+** to check in. Tap the checkmark to undo. Select a card for its monthly calendar, statistics, editing and deletion. Tap a past day to correct your history.
- Choose the date in the landscape banner to review a past day. The return arrow takes you back to today.
- Use the filter to show unfinished, completed or off-schedule habits. The latter includes habits that started after the selected day.
- Each heatmap column runs Monday through Sunday. Brightness increases with consecutive check-ins. The outlined cell marks an open day at the end of the chart. Choose 20, 24 or 30 weeks in Settings.
- The streak counts consecutive scheduled check-ins and skips rest days. An unfinished current day keeps yesterday’s streak until the day ends. An extra check-in on a rest day counts toward the total. Changing weekdays recalculates historical statistics under the new schedule.
- Insights cover rolling 7, 30 and 90 day windows including today. The percentage uses scheduled check-ins as the denominator.

## Home screen widgets

**Habit checklist** has a row for every active habit, including rest days. The checkbox on the right shows whether you checked in today. Tap anywhere on the row to toggle it. The total counts only the selected habits. Android supports vertical scrolling and resizing. The large iOS widget has page arrows when more than six habits are selected.

To customize it, open **Widgets → Habit checklist → Choose habits & order**. Tick the habits to include, drag the handles, then tap **Save checklist**. The widget and preview share the same order across all copies, independent of the dashboard and Today widget. New habits appear at the end. Archived habits stay hidden.

**Today** shows the first three scheduled habits and the total for the day. Tap a habit to toggle it. Change the order from **Widgets → Reorder habits**. This also updates the dashboard order.

**Habit grid** shows 18 weeks of history for one habit. Choose that habit in **Widgets**. All copies use the same selection. Tap the check-in control to update the grid. The in-app previews also make real check-ins.

### Android

Build with `flutter build apk --release`. Open Cadence once, then use **Widgets → Add to home screen**. If your launcher does not support pinning, long-press the home screen and find Cadence in the widget picker. The app and all three providers share private Android preferences. Widget changes are read on resume.

The project uses debug signing for local testing. Configure your own release signing and a unique application ID before publishing.

### iOS

The app targets iOS 15 and later. The interactive WidgetKit extension uses App Intents and requires iOS 17 or later.

1. On a Mac, run `flutter pub get` and open `ios/Runner.xcworkspace` with Xcode.
2. Choose your signing team for Runner and CadenceWidgets. Use unique bundle identifiers with the widget identifier prefixed by the app identifier.
3. Register a shared App Group and enable it for both targets. Replace `group.app.cadence.cadence` consistently in `Runner/Runner.entitlements`, `Runner/AppDelegate.swift` and `CadenceWidgets/CadenceWidgets.swift` under `ios`. Both targets reference the same entitlements file.
4. Build Runner, open it once and add Cadence through the Home Screen widget gallery. Check that a widget tap updates the app and that a change in the app updates all three widgets.

The web build provides interactive previews. Native widgets require the installed mobile app. Operating systems control background refresh timing.

## AI Coach

Without a provider, the three quick reviews use local calculations. **AI Coach → Connect AI** accepts an HTTPS endpoint compatible with OpenAI Chat Completions, a model identifier and a bearer key. Enter the full endpoint including the chat completions path. The form saves a session configuration. The first question makes the first request.

Each request includes the current question, local date, habit names, sample flags, streaks and 28 daily statuses per habit. The client expects plain text in `choices[0].message.content`. It sends no previous conversation and gives the provider no write access. The key stays in memory until you disconnect or close the session. Use a trusted provider. A web provider must permit requests from the site origin. For a shared deployment, use an authenticated gateway and keep service credentials on the server.

## Storage and checks

There is no account or cloud sync. Android uses private preferences, iOS uses shared App Group defaults and web uses browser storage. Clearing app or browser data removes history. Settings and history are stored together as JSON.

```sh
flutter analyze
flutter test
flutter test --update-goldens docs/render.dart
```

The last command regenerates the screenshots using the current date. The tests use a mock AI provider and simulated widget storage. Verify launcher pinning, background refresh and WidgetKit signing on real devices before distribution.

Inter is bundled under the [SIL Open Font License](assets/OFL.txt). The interface uses Lucide icons and a custom pixel-art landscape.
