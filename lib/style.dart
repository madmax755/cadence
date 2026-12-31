import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode, showCupertinoModalPopup;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'model.dart';

export 'package:material_ui/material_ui.dart';
export 'package:lucide_icons_flutter/lucide_icons.dart';
export 'package:intl/intl.dart' show DateFormat;

export 'model.dart';

const bg = Color(0xff0e0e13),
    panel = Color(0xff19191f),
    border = Color(0xff2c2c35),
    faint = Color(0xff92929f),
    muted = Color(0xffb5b4c4),
    accent = Color(0xffb69aff),
    light = Color(0xfff7f6fb),
    dark = Color(0xff1b122e),
    inset = Color(0xff24242e);
const glyphs = [
  LucideIcons.footprints,
  LucideIcons.bookOpen,
  LucideIcons.droplets,
  LucideIcons.dumbbell,
  LucideIcons.flower2,
  LucideIcons.notebookPen,
  LucideIcons.leaf,
  LucideIcons.moon,
  LucideIcons.heart,
  LucideIcons.music,
  LucideIcons.bike,
  LucideIcons.apple,
  LucideIcons.brain,
  LucideIcons.coffee,
  LucideIcons.sun,
  LucideIcons.languages,
  LucideIcons.target,
  LucideIcons.timer,
  LucideIcons.sprout,
  LucideIcons.flame,
  LucideIcons.bed,
  LucideIcons.pill,
  LucideIcons.bone,
  LucideIcons.brush,
  LucideIcons.activity,
  LucideIcons.wallet,
  LucideIcons.laptop,
  LucideIcons.utensils,
  LucideIcons.chartColumn,
  LucideIcons.bird,
];

extension HabitUi on Habit {
  Color get tint => Color(palette[color]);
  IconData get glyph => glyphs[icon];
}

TextStyle type(
  double size, {
  Color color = light,
  FontWeight weight = FontWeight.w500,
  double? space,
  double? height,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  color: color,
  fontWeight: weight,
  letterSpacing: space ?? (size > 19 ? -.035 * size : -.012 * size),
  height: height,
);
const bold = FontWeight.w700, semi = FontWeight.w600;
BoxDecoration box({Color color = panel, double r = 18, Color? line = border}) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(r),
      border: line == null ? null : Border.all(color: line),
    );
Widget gap(double n) => SizedBox(width: n, height: n);

Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initialTime) {
  return Journal.ios
      ? showCupertinoModalPopup<TimeOfDay>(
          context: context,
          builder: (context) {
            var selection = initialTime;
            return ColoredBox(
              color: panel,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, selection),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: 216,
                      child: CupertinoDatePicker(
                        mode: CupertinoDatePickerMode.time,
                        initialDateTime: DateTime(
                          2000,
                          1,
                          1,
                          selection.hour,
                          selection.minute,
                        ),
                        use24hFormat: MediaQuery.alwaysUse24HourFormatOf(
                          context,
                        ),
                        onDateTimeChanged: (date) =>
                            selection = TimeOfDay.fromDateTime(date),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        )
      : showTimePicker(context: context, initialTime: initialTime);
}

class Tap extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;
  final double radius;
  final String? tip;
  const Tap({
    super.key,
    required this.onTap,
    required this.child,
    this.radius = 12,
    this.tip,
  });
  @override
  Widget build(BuildContext context) {
    Widget result = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        hoverColor: Colors.white.withValues(alpha: .055),
        child: child,
      ),
    );
    if (tip != null) result = Tooltip(message: tip!, child: result);
    return result;
  }
}

Widget actionIcon(
  IconData icon,
  String tip,
  VoidCallback? tap, {
  Color color = muted,
  double size = 19,
  double side = 38,
}) => Tap(
  onTap: tap,
  tip: tip,
  child: SizedBox.square(
    dimension: side,
    child: Icon(
      icon,
      color: tap == null ? faint.withValues(alpha: .35) : color,
      size: size,
    ),
  ),
);
Widget button(
  String label,
  VoidCallback? tap, {
  IconData? icon,
  bool primary = true,
  Color? color,
  double height = 44,
}) {
  final ink = primary ? dark : light;
  return FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: Size(0, height),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 17),
      backgroundColor: color ?? (primary ? accent : inset),
      foregroundColor: ink,
    ),
    onPressed: tap,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), gap(8)],
        Text(
          label,
          style: type(14, weight: semi, color: tap == null ? faint : ink),
        ),
      ],
    ),
  );
}

Widget habitBadge(Habit h, {double size = 44}) => Container(
  width: size,
  height: size,
  decoration: box(
    r: size * .3,
    color: h.tint.withValues(alpha: .135),
    line: null,
  ),
  child: Icon(h.glyph, color: h.tint, size: size * .54),
);

class Sheet extends StatelessWidget {
  final String title;
  final Widget child;
  final double width;
  final Widget? leading;
  final bool canClose;
  const Sheet(
    this.title,
    this.child, {
    this.leading,
    this.canClose = true,
    super.key,
    this.width = 460,
  });
  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: border),
        borderRadius: BorderRadius.circular(23),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (leading != null) ...[leading!, gap(12)],
                  Expanded(
                    child: Text(title, style: type(22, weight: bold)),
                  ),
                  if (canClose)
                    actionIcon(
                      LucideIcons.x,
                      'Close',
                      () => Navigator.pop(context),
                    ),
                ],
              ),
              gap(20),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> modal<T>(BuildContext context, Widget child) => showDialog<T>(
  context: context,
  barrierColor: Colors.black.withValues(alpha: .65),
  builder: (_) => child,
);
void toast(BuildContext c, String message) {
  ScaffoldMessenger.of(c)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message, style: type(14)),
        backgroundColor: inset,
        behavior: SnackBarBehavior.floating,
        width: MediaQuery.sizeOf(c).width > 440 ? 400 : null,
        duration: const Duration(seconds: 3),
      ),
    );
}

Future<bool> confirm(
  BuildContext c,
  String title,
  String text,
  String ok,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => Sheet(
        title,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(text, style: type(15, color: muted, height: 1.5)),
            gap(24),
            button(
              ok,
              () => Navigator.pop(ctx, true),
              color: const Color(0xffff868c),
            ),
            gap(10),
            button('Cancel', () => Navigator.pop(ctx), primary: false),
          ],
        ),
      ),
    ) ??
    false;
