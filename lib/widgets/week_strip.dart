import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

final _weekStripDayFormat = DateFormat('EEE');
final _weekStripDayNarrow = DateFormat('EEEEE');

class const WeekDaySummary({
  required final DateTime date,

  /// Null while this week's hours are still loading. A zero would paint
  /// 0:00 for a day that may already have time on it.
  required final int? loggedMinutes,
  required final int expectedMinutes,
  required final bool locked,
}) {
  bool get complete =>
      loggedMinutes != null &&
      expectedMinutes > 0 &&
      loggedMinutes! >= expectedMinutes;

  bool get overtime =>
      loggedMinutes != null &&
      expectedMinutes > 0 &&
      loggedMinutes! > expectedMinutes;

  String? get caption {
    if (locked) return Copy.weekLocked;
    final logged = loggedMinutes;
    if (logged == null) return null;
    if (overtime) return Copy.overtime;
    if (complete) return Copy.weekComplete;
    if (expectedMinutes > 0 && logged < expectedMinutes) {
      return Copy.weekShort;
    }
    if (expectedMinutes == 0) return Copy.weekIdle;
    return null;
  }
}

class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onSelect,
    this.today,
  });

  final List<WeekDaySummary> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  /// Calendar today in the member timezone. When set, that date number wears a ring.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final todayYmd = today == null ? null : formatYmd(today!);
    return Row(
      children: [
        for (final day in days)
          Expanded(
            child: _DayCell(
              key: ValueKey(formatYmd(day.date)),
              day: day,
              selected: formatYmd(day.date) == formatYmd(selected),
              isToday: todayYmd != null && formatYmd(day.date) == todayYmd,
              onTap: () => onSelect(day.date),
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatefulWidget {
  const _DayCell({
    super.key,
    required this.day,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final WeekDaySummary day;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  State<_DayCell> createState() => _DayCellState();
}

class _DayCellState extends State<_DayCell> {
  bool _celebrate = false;

  @override
  void didUpdateWidget(_DayCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameDay = formatYmd(oldWidget.day.date) == formatYmd(widget.day.date);
    if (!sameDay) {
      _celebrate = false;
      return;
    }
    if (!oldWidget.day.complete && widget.day.complete) {
      setState(() => _celebrate = true);
    } else if (oldWidget.day.complete && !widget.day.complete && _celebrate) {
      setState(() => _celebrate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final small = smallLayout(MediaQuery.sizeOf(context));
    final logged = day.loggedMinutes;
    final ratio = logged == null
        ? 0.0
        : day.expectedMinutes == 0
        ? (logged > 0 ? 1.0 : 0.0)
        : (logged / day.expectedMinutes).clamp(0.0, 1.0);
    final barColor = day.complete ? Paper.success : Paper.ochre;
    // Selection is the raised cell. Today is a ring on the date, same line.
    final fill = widget.selected ? Paper.mist : Colors.transparent;
    // The body family has no Bold face, so w700 still
    // paints SemiBold. Selected day uses the Bold face for every label.
    const selectedFamily = 'SourceSans3Bold';
    final bar = AnimatedContainer(
      duration: Motion.page,
      curve: Motion.out,
      height: day.complete ? 3 : 2,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Paper.rule,
        borderRadius: BorderRadius.circular(2),
      ),
      child: FractionallySizedBox(
        alignment: .centerLeft,
        widthFactor: ratio,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: small ? 1 : 2),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: Motion.short,
          curve: Motion.inOut,
          padding: EdgeInsets.fromLTRB(
            small ? 1 : 4,
            small ? 1 : 4,
            small ? 1 : 4,
            small ? 2 : 6,
          ),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(8),
            boxShadow: widget.selected
                ? [
                    BoxShadow(
                      color: Paper.boardShadow.withValues(alpha: 0.28),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: SuccessBurst(
            play: _celebrate,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final weekday = Text(
                      small
                          ? _weekStripDayNarrow.format(day.date)
                          : _weekStripDayFormat.format(day.date),
                      semanticsLabel: small
                          ? _weekStripDayFormat.format(day.date)
                          : null,
                      style: _dayText(
                        Theme.of(context).textTheme.bodySmall,
                        family: selectedFamily,
                      ),
                    );
                    final dateStyle = _dayText(
                      Theme.of(context).textTheme.titleSmall,
                      color: day.complete ? Paper.success : null,
                      family: selectedFamily,
                    );
                    final date = Text(
                      '${day.date.day}',
                      semanticsLabel: widget.isToday
                          ? '${day.date.day}, ${Copy.today}'
                          : null,
                      style: dateStyle,
                    );
                    final dateMark = widget.isToday
                        ? _todayRing(date, dateStyle)
                        : date;
                    final lock = Icon(
                      Icons.lock_outline,
                      size: 11,
                      color: Paper.mute,
                    );
                    // A squeezed desktop cell stacks the weekday. A small
                    // window uses one letter beside the date instead.
                    if (!small && constraints.maxWidth < 48) {
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            weekday,
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [dateMark, if (day.locked) lock],
                            ),
                          ],
                        ),
                      );
                    }
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: .center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          weekday,
                          const SizedBox(width: 4),
                          dateMark,
                          if (day.locked) ...[const SizedBox(width: 2), lock],
                        ],
                      ),
                    );
                  },
                ),
                SizedBox(height: small ? 2 : 4),
                if (day.caption case final caption?)
                  Tooltip(
                    message: caption,
                    child: Semantics(label: caption, child: bar),
                  )
                else
                  bar,
                if (!small) ...[
                  const SizedBox(height: 4),
                  // A blank keeps the line. 0:00 would claim the day is empty.
                  ExcludeSemantics(
                    excluding: logged == null,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        logged == null ? ' ' : formatHoursMinutes(logged),
                        style: _dayText(
                          Theme.of(context).textTheme.bodySmall,
                          color: widget.selected ? Paper.ink : Paper.mute,
                          height: 1,
                          family: selectedFamily,
                        ).copyWith(fontFeatures: CardType.durationFeatures),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A clay ring the height of the date line, so the bars below stay level.
  Widget _todayRing(Widget date, TextStyle style) {
    final fontSize = style.fontSize ?? 14;
    final side = fontSize * (style.height ?? 1);
    return SizedBox(
      width: side,
      height: side,
      child: DecoratedBox(
        key: const ValueKey('today-badge'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Paper.clay,
            width: 1,
            strokeAlign: BorderSide.strokeAlignCenter,
          ),
        ),
        child: Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: date),
        ),
      ),
    );
  }

  /// Bold every run of text in the selected cell.
  TextStyle _dayText(
    TextStyle? base, {
    required String family,
    Color? color,
    double? fontSize,
    double? height,
    double? letterSpacing,
  }) {
    return (base ?? const TextStyle()).copyWith(
      color: color,
      fontSize: fontSize,
      height: height,
      letterSpacing: letterSpacing,
      fontWeight: widget.selected ? FontWeight.w700 : base?.fontWeight,
      fontFamily: widget.selected ? family : base?.fontFamily,
    );
  }
}
