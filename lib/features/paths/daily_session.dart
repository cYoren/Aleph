/// "Today's 5 minutes": due reviews first, then the next words of the active
/// path. Finishing it extends a streak; walking away mid-session does not.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/usage_events.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../providers/database_provider.dart';
import '../vocabulary/vocabulary_item_tile.dart';
import '../vocabulary/vocabulary_provider.dart';
import 'book_path.dart';

const _maxDue = 10;
const _maxNew = 3;
const _streakRecordKey = 'streakRecord';
// Read for upgrades from v1.0.9 and earlier, which stored the two values in
// separate keys and could lose one of them on a crash between the writes.
const _legacyStreakDayKey = 'streakLastDay';
const _legacyStreakCountKey = 'streakCount';

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Streak after completing a session on [today], given the last completed day.
///
/// A last day after [today] means the clock moved backwards. That is not a
/// missed day, so a live streak is kept instead of reset to one.
int nextStreak({
  required String? lastDay,
  required int count,
  required DateTime today,
}) {
  final todayKey = _day(today);
  if (lastDay == todayKey) return count;
  final parsed = lastDay == null ? null : DateTime.tryParse(lastDay);
  final todayDate = DateTime(today.year, today.month, today.day);
  if (parsed != null && parsed.isAfter(todayDate)) return count;
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  return lastDay == _day(yesterday) ? count + 1 : 1;
}

/// One stored streak record. The count and its day travel in one preference
/// write, so a crash cannot leave a new count paired with an old day.
({int count, String? day}) readStreak(SharedPreferences prefs) {
  final raw = prefs.getString(_streakRecordKey);
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['count'] is int && decoded['day'] is String) {
        return (count: decoded['count'] as int, day: decoded['day'] as String);
      }
    } catch (_) {}
  }
  return (
    count: prefs.getInt(_legacyStreakCountKey) ?? 0,
    day: prefs.getString(_legacyStreakDayKey),
  );
}

/// Current streak, or 0 when the last session was before yesterday.
final streakProvider = StateNotifierProvider<StreakNotifier, int>(
  (ref) => StreakNotifier(),
);

class StreakNotifier extends StateNotifier<int> {
  StreakNotifier() : super(0) {
    SharedPreferences.getInstance().then((prefs) {
      final record = readStreak(prefs);
      final today = DateTime.now();
      final last = record.day;
      final alive =
          last == _day(today) ||
          last == _day(DateTime(today.year, today.month, today.day - 1)) ||
          (last != null &&
              DateTime.tryParse(last)?.isAfter(
                    DateTime(today.year, today.month, today.day),
                  ) ==
                  true);
      if (mounted) state = alive ? record.count : 0;
    });
  }

  Future<bool> completeToday() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final record = readStreak(prefs);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final next = nextStreak(
        lastDay: record.day,
        count: record.count,
        today: now,
      );
      final storedDay =
          record.day != null &&
              (DateTime.tryParse(record.day!)?.isAfter(today) ?? false)
          ? record.day!
          : _day(now);
      final saved = await prefs.setString(
        _streakRecordKey,
        jsonEncode({'count': next, 'day': storedDay}),
      );
      if (!saved) return false;
      state = next;
      return true;
    } catch (_) {
      return false;
    }
  }
}

List<VocabularyDeckItem> dailyQueue(
  List<VocabularyDeckItem> due,
  Iterable<VocabularyDeckItem> next,
) {
  final reviews = due.take(_maxDue).toList();
  final seen = due.map((item) => item.lexiconKey).toSet();
  return [
    ...reviews,
    ...next.where((item) => seen.add(item.lexiconKey)).take(_maxNew),
  ];
}

/// Null means interrupted. An empty session earns no streak.
Future<int?> runDailySession(BuildContext context, WidgetRef ref) async {
  final srs = ref.read(srsDaoProvider);
  final due = await ref.refresh(dueVocabularyProvider.future);
  if (!context.mounted) return null;
  final active = ref.read(activePathProvider);
  final path = active == null
      ? null
      : await ref.read(bookPathProvider(active).future);

  final queue = dailyQueue(due, path?.nextWords ?? const []);
  if (queue.isEmpty) return 0;

  for (final item in queue) {
    if (!context.mounted) return null;
    final before = await srs.getProgress(item.lexiconKey);
    if (!context.mounted) return null;
    await reviewDeckItem(context, item);
    final after = await srs.getProgress(item.lexiconKey);
    // Closing the sheet without answering leaves the record untouched.
    if (after == null || after.lastReviewedAt == before?.lastReviewedAt) {
      return null;
    }
    if (!context.mounted) return null;
    ref.invalidate(dueVocabularyProvider);
    if (active != null) ref.invalidate(bookPathProvider(active));
  }

  final streakSaved = await ref.read(streakProvider.notifier).completeToday();
  if (!streakSaved && context.mounted) {
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.settingsSaveFailed),
        action: SnackBarAction(
          label: l10n.tryAgain,
          onPressed: () => ref.read(streakProvider.notifier).completeToday(),
        ),
      ),
    );
  }
  UsageEvents.record(UsageEvent.dailySessionDone);
  return queue.length;
}
