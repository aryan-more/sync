import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import 'import_call_button.dart';
import 'transcript.dart';

class HistoryView extends ConsumerWidget {
  const HistoryView({super.key, required this.query, this.home = false});
  final String query;
  final bool home;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(callsProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.invalidate(callsProvider),
            child: const Text('Retry loading history'),
          ),
        ),
        data: (all) {
          final matches = all.where((call) => matchesTranscript(call, query));
          final list = (home ? matches.take(5) : matches).toList();
          if (all.isEmpty && !home) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const BrandTile(),
                      const SizedBox(height: 24),
                      const Text(
                        'Your first call will show up here',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 30,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Start recording, capture a meeting, or import a call you already have.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => context.push('/record'),
                            icon: const Icon(Icons.mic_none, size: 18),
                            label: const Text('Start recording'),
                          ),
                          const ImportCallButton(),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(24),
            itemCount: list.length + 1,
            itemBuilder: (ctx, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (home) ...[
                      const Text(
                        'Voice typing',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => context.push('/record'),
                            icon: const Icon(Icons.mic_none),
                            label: const Text('Open recorder'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/write'),
                            icon: const Icon(Icons.auto_awesome_outlined),
                            label: const Text('Writing assistant'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/meetings'),
                            icon: const Icon(Icons.groups_outlined),
                            label: const Text('Meetings'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/snippets'),
                            icon: const Icon(Icons.short_text),
                            label: const Text('Snippets'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),
                    ] else
                      const Align(
                        alignment: Alignment.centerRight,
                        child: ImportCallButton(),
                      ),
                    if (!home && query.trim().isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Search by phrase, is:meeting, is:edited, after:YYYY-MM-DD, before:YYYY-MM-DD or -word.',
                        ),
                      ),
                    Text(
                      home
                          ? 'Recent transcripts'
                          : '${list.length} ${list.length == 1 ? 'transcript' : 'transcripts'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    if (list.isEmpty)
                      Text(
                        all.isEmpty
                            ? 'Saved transcripts will appear here.'
                            : 'No calls match your search.',
                      ),
                  ],
                );
              }
              return TranscriptRow(call: list[index - 1]);
            },
          );
        },
      );
}

class TranscriptRow extends StatelessWidget {
  const TranscriptRow({super.key, required this.call});
  final Transcript call;
  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatShortDate(call.updated);
    final time = TimeOfDay.fromDateTime(call.updated).format(context);
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            call.meeting ? Icons.groups_outlined : Icons.notes_rounded,
          ),
          title: Text(call.text, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            call.meeting ? 'Meeting  ·  $date  ·  $time' : '$date  ·  $time',
          ),
          trailing: const Icon(Icons.chevron_right, size: 18),
          onTap: () => context.push('/edit', extra: call),
        ),
        const Divider(),
      ],
    );
  }
}
