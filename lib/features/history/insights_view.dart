import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';

class InsightsView extends ConsumerStatefulWidget {
  const InsightsView({super.key});

  @override
  ConsumerState<InsightsView> createState() => _InsightsViewState();
}

class _InsightsViewState extends ConsumerState<InsightsView> {
  int days = 7;

  @override
  Widget build(BuildContext context) => ref
      .watch(callsProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.invalidate(callsProvider),
            child: const Text('Retry loading insights'),
          ),
        ),
        data: (calls) {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final series = List.generate(
            days,
            (i) => DateTime(now.year, now.month, now.day - days + 1 + i),
          );
          final recent = calls
              .where(
                (call) =>
                    !call.date.isBefore(series.first) &&
                    call.date.isBefore(
                      DateTime(now.year, now.month, now.day + 1),
                    ),
              )
              .toList();
          final recordings = recent.where(
            (call) => call.duration > Duration.zero,
          );
          final spoken = recordings.fold(
            Duration.zero,
            (total, call) => total + call.duration,
          );
          final words = recordings.fold(
            0,
            (total, call) =>
                total + RegExp(r'\S+').allMatches(call.text).length,
          );
          final saved = (words / 40 - spoken.inSeconds / 60).clamp(
            0,
            double.infinity,
          );
          final counts = {for (final day in series) day: 0};
          for (final call in recent) {
            final date = call.date;
            final day = DateTime(date.year, date.month, date.day);
            counts[day] = (counts[day] ?? 0) + 1;
          }
          final maxCount = counts.values.fold(
            1,
            (max, count) => count > max ? count : max,
          );
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final window in [7, 30])
                    ChoiceChip(
                      label: Text('Last $window days'),
                      selected: days == window,
                      onSelected: (_) => setState(() => days = window),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _Metric('${recent.length}', 'Saved transcripts'),
                  _Metric(
                    '${recent.where((call) => call.meeting).length}',
                    'Meetings',
                  ),
                  _Metric(
                    '${spoken.inSeconds ~/ 60}m ${spoken.inSeconds % 60}s',
                    'Recorded voice',
                  ),
                  _Metric(
                    '${saved.toStringAsFixed(1)} min',
                    'Estimated time saved',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Transcripts per day',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              if (recent.isEmpty)
                const Text('Save a transcript to see activity here.'),
              for (final day in series.reversed.where(
                (day) => day == today || counts[day]! > 0,
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    MaterialLocalizations.of(context).formatShortDate(day),
                  ),
                  subtitle: LinearProgressIndicator(
                    value: counts[day]! / maxCount,
                    semanticsLabel: 'Transcripts',
                    semanticsValue: '${counts[day]}',
                  ),
                  trailing: Text('${counts[day]}'),
                ),
              const SizedBox(height: 16),
              Text(
                'Time saved compares recorded voice time with typing the saved text at 40 words per minute.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      );
}

class _Metric extends StatelessWidget {
  const _Metric(this.value, this.label);
  final String value, label;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 152),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(label),
      ],
    ),
  );
}
