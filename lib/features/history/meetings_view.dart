import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/providers.dart';
import '../languages/language_preferences.dart';
import '../productivity/productivity_gateway.dart';
import '../workflows/workflow_store.dart';
import 'history_view.dart';
import 'import_call_button.dart';

class MeetingsView extends ConsumerStatefulWidget {
  const MeetingsView({super.key});

  @override
  ConsumerState<MeetingsView> createState() => _MeetingsViewState();
}

class _MeetingsViewState extends ConsumerState<MeetingsView> {
  bool loadingCalendar = false;
  String? problem;

  Future<void> calendar() async {
    setState(() {
      loadingCalendar = true;
      problem = null;
    });
    try {
      final connections = await ref.read(workflowApiProvider).integrations();
      if (!mounted) return;
      if (connections[ActionProvider.calendar] != true) {
        setState(
          () => problem =
              'Connect Google Calendar in Workflows to see upcoming meeting links.',
        );
        return;
      }
      final response = await ref
          .read(productivityGatewayProvider('meetings'))
          .post({});
      if (!mounted) return;
      final result = response as Map;
      final meetings = (result['meetings'] as List).whereType<Map>().toList();
      final link = await showDialog<Uri>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('Upcoming calendar meetings'),
          children: [
            if (meetings.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'There are no meeting links in the next seven days.',
                ),
              ),
            for (final item in meetings)
              if (Uri.tryParse(item['link'] as String) case final uri?)
                if (uri.scheme == 'https' &&
                    uri.host.isNotEmpty &&
                    uri.userInfo.isEmpty)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, uri),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item['name'] as String),
                      subtitle: Text(
                        '${DateTime.tryParse(item['starts'] as String)?.toLocal().toString().split('.').first ?? ''}\n${uri.host}',
                      ),
                      trailing: const Icon(Icons.open_in_new),
                    ),
                  ),
          ],
        ),
      );
      if (link != null &&
          !await launchUrl(link, mode: LaunchMode.externalApplication) &&
          mounted) {
        setState(() => problem = 'Could not open the meeting link.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => problem =
              'Could not load the calendar. Check the Google Calendar connection in Workflows.',
        );
      }
    } finally {
      if (mounted) setState(() => loadingCalendar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final calls = ref.watch(callsProvider);
    final cloud = ref.watch(multilingualGatewayProvider).available;
    final connected =
        ref.watch(productivityGatewayProvider('meetings')).available &&
        ref.watch(workflowApiProvider).available;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => context.push('/record-meeting'),
              icon: const Icon(Icons.mic_none),
              label: const Text('Record meeting'),
            ),
            const ImportCallButton(meeting: true),
            if (cloud)
              TextButton(
                onPressed: () => context.push('/languages'),
                child: const Text('Speech quality'),
              ),
            if (connected)
              OutlinedButton.icon(
                onPressed: loadingCalendar ? null : calendar,
                icon: const Icon(Icons.event_outlined),
                label: const Text('Join a calendar meeting'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          cloud
              ? 'Use the device microphone with participants’ permission. Cloud recording sends audio for transcription when you pause or stop.'
              : 'Record with the device speech recognizer or import a text transcript. Audio file transcription requires a configured online speech provider.',
        ),
        if (loadingCalendar) const LinearProgressIndicator(),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        const SizedBox(height: 20),
        ...calls.when(
          loading: () => [const LinearProgressIndicator()],
          error: (_, _) => [
            TextButton(
              onPressed: () => ref.invalidate(callsProvider),
              child: const Text('Retry loading meetings'),
            ),
          ],
          data: (items) {
            final meetings = items.where((item) => item.meeting).toList();
            return meetings.isEmpty
                ? [const Text('Saved meeting transcripts will appear here.')]
                : meetings.map((call) => TranscriptRow(call: call)).toList();
          },
        ),
      ],
    );
  }
}
