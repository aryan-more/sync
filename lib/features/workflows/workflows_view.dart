import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import 'workflow_store.dart';

class WorkflowsView extends ConsumerStatefulWidget {
  const WorkflowsView({super.key, this.initialCommand = ''});
  final String initialCommand;
  @override
  ConsumerState<WorkflowsView> createState() => _WorkflowsState();
}

class _WorkflowsState extends ConsumerState<WorkflowsView> {
  late final source = TextEditingController(text: widget.initialCommand);
  List<WorkflowAction> actions = [];
  List<WorkflowRecord> records = [];
  Map<ActionProvider, bool> connections = {};
  bool busy = false;
  bool loading = true;
  String? status;
  List<({String id, String name, List<WorkflowAction> actions})> templates = [];

  @override
  void initState() {
    super.initState();
    Future.microtask(refresh);
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  Future<WorkflowStore> store() async {
    final value = await ref.read(workflowStoreProvider.future);
    if (value == null) throw StateError('No workflow workspace.');
    return value;
  }

  Future<void> refresh() async {
    if (!mounted) return;
    try {
      final local = await store();
      final current = await local.history();
      final saved = await local.templates();
      if (mounted) {
        setState(() {
          records = current;
          templates = saved;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          status = 'Could not load workflow history.';
        });
      }
    }
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => status = switch (error) {
            FormatException() => error.message,
            GatewayFailure() => error.message,
            _ => 'Could not finish this workflow action.',
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> dictate() async {
    final text = await context.push<String>('/dictate-intent');
    if (text != null && mounted) setState(() => source.text = text);
  }

  Future<void> plan(WorkflowApi api) async {
    FocusScope.of(context).unfocus();
    await perform(() async {
      final input = source.text.trim();
      if (input.runes.length > 4000) {
        throw const FormatException(
          'Use up to 4,000 characters to plan a workflow.',
        );
      }
      final now = DateTime.now();
      List<WorkflowAction> proposed = offlinePlan(input, now);
      if (proposed.isEmpty) {
        if (!api.available) {
          throw const FormatException(
            'Use “Remind me to call Rahul tomorrow at 10 AM” for offline planning, or add an action manually.',
          );
        }
        proposed = await api.plan(input, now);
      }
      if (mounted) setState(() => actions = proposed);
    });
  }

  Future<void> edit([int? index]) async {
    final existing = index == null
        ? WorkflowAction(LocalStore.ids.v4(), ActionKind.task, '')
        : actions[index];
    final updated = await showDialog<WorkflowAction>(
      context: context,
      builder: (_) => _ActionForm(existing, connections),
    );
    if (updated == null || !mounted) return;
    setState(() {
      if (index == null) {
        actions.add(updated);
      } else {
        actions[index] = updated;
      }
    });
  }

  Future<void> saveTemplate() async {
    var name = '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Save workflow template'),
        content: TextFormField(
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Template name'),
          onChanged: (value) => name = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Save template'),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      await perform(() async {
        await (await store()).saveTemplate(name, actions);
        await refresh();
      });
    }
  }

  Future<void> refreshConnections(WorkflowApi api) async {
    await perform(() async {
      final result = await api.integrations();
      if (mounted) setState(() => connections = result);
    });
  }

  Future<void> connect(WorkflowApi api, ActionProvider provider) async {
    await perform(() async {
      final location = await api.connect(provider);
      if (!await launchUrl(location, mode: LaunchMode.externalApplication)) {
        throw const FormatException('Could not open provider sign-in.');
      }
      if (mounted) {
        setState(
          () => status =
              'Finish sign-in in your browser, then refresh integrations.',
        );
      }
    });
  }

  Future<void> disconnect(WorkflowApi api, ActionProvider provider) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Disconnect ${provider.label}?'),
        content: const Text('Sypha Sync will stop using this connection.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await perform(() async {
      await api.disconnect(provider);
      final result = await api.integrations();
      if (mounted) setState(() => connections = result);
    });
  }

  Future<void> execute(WorkflowApi api) async {
    final snapshot = actions;
    List<WorkflowAction> ready;
    try {
      ready = snapshot
          .map((action) => action.validated(DateTime.now()))
          .toList();
    } on FormatException catch (problem) {
      setState(() => status = problem.message);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm workflow'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final step in ready)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${step.kind.label} · ${step.provider.label}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(step.title),
                      if (step.start.isNotEmpty)
                        Text('Starts ${_display(step.start)}'),
                      if (step.end.isNotEmpty)
                        Text('Ends ${_display(step.end)}'),
                      if (step.destination.isNotEmpty) Text(step.destination),
                      if (step.body.isNotEmpty) SelectableText(step.body),
                      if (step.provider == ActionProvider.slack)
                        const Text('This posts a message to Slack.'),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Run confirmed actions'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await perform(() async {
      final local = await store();
      var finished = 0;
      for (final step in ready) {
        final outcome = await local.execute(step, api, confirmed: true);
        if (!mounted) return;
        setState(
          () => actions = actions.where((item) => item.id != step.id).toList(),
        );
        if (outcome != 'completed') {
          setState(
            () => status = outcome == 'failed'
                ? 'Execution stopped at “${step.title}”. Check notification permissions or the connected service.'
                : 'Verify “${step.title}” in the connected service before trying again.',
          );
          await refresh();
          return;
        }
        finished++;
      }
      await refresh();
      if (mounted) {
        setState(
          () => status =
              'Completed $finished ${finished == 1 ? 'action' : 'actions'}.',
        );
      }
    });
  }

  static String _display(String value) =>
      DateTime.tryParse(value)?.toLocal().toString().split('.').first ?? value;

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(workflowApiProvider);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextField(
              controller: source,
              maxLength: 4000,
              minLines: 3,
              maxLines: 6,
              readOnly: busy,
              decoration: const InputDecoration(
                labelText: 'What should happen?',
                alignLabelWithHint: true,
                counterText: '',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : dictate,
                  icon: const Icon(Icons.mic_none),
                  label: const Text('Dictate actions'),
                ),
                FilledButton.icon(
                  onPressed: busy || source.text.trim().isEmpty
                      ? null
                      : () => plan(api),
                  icon: const Icon(Icons.checklist),
                  label: const Text('Plan workflow'),
                ),
                OutlinedButton(
                  onPressed: busy || actions.length >= 6 ? null : () => edit(),
                  child: const Text('Add action'),
                ),
                OutlinedButton(
                  onPressed: busy || actions.length > 4
                      ? null
                      : () => setState(
                          () => actions = [
                            ...actions,
                            WorkflowAction(
                              LocalStore.ids.v4(),
                              ActionKind.note,
                              'Meeting summary',
                              body: 'Decisions and open questions',
                            ),
                            WorkflowAction(
                              LocalStore.ids.v4(),
                              ActionKind.task,
                              'Follow up after the meeting',
                            ),
                          ],
                        ),
                  child: const Text('Meeting follow-up template'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (api.available)
              const Text(
                'Cloud planning may send the instruction to the writing provider. Review every proposed step.',
              ),
            if (busy) const LinearProgressIndicator(),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(liveRegion: true, child: Text(status!)),
              ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 12),
              const Text(
                'Review proposed actions',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
              ),
              for (final (index, step) in actions.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(step.title),
                  onTap: busy ? null : () => edit(index),
                  subtitle: Text('${step.kind.label} · ${step.provider.label}'),
                  trailing: IconButton(
                    onPressed: busy
                        ? null
                        : () => setState(() => actions.removeAt(index)),
                    icon: const Icon(Icons.close),
                    tooltip: 'Remove from workflow',
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: busy ? null : () => execute(api),
                      child: const Text('Review and confirm'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : saveTemplate,
                      child: const Text('Save as template'),
                    ),
                  ],
                ),
              ),
            ],
            if (templates.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                'Saved templates',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              for (final item in templates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name),
                  subtitle: Text('${item.actions.length} steps'),
                  onTap: busy || actions.length + item.actions.length > 6
                      ? null
                      : () => setState(() {
                          actions.addAll([
                            for (final step in item.actions)
                              WorkflowAction.parse({
                                ...step.toJson(),
                                'id': LocalStore.ids.v4(),
                              }, provider: step.provider),
                          ]);
                        }),
                  trailing: IconButton(
                    tooltip: 'Delete workflow template',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy
                        ? null
                        : () async {
                            final approved = await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                title: Text('Delete ${item.name}?'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialog),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, true),
                                    child: const Text('Delete template'),
                                  ),
                                ],
                              ),
                            );
                            if (approved == true && mounted) {
                              await perform(() async {
                                await (await store()).removeTemplate(item.id);
                                await refresh();
                              });
                            }
                          },
                  ),
                ),
            ],
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),
            const Text(
              'Integrations',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
            ),
            if (api.available)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: busy ? null : () => refreshConnections(api),
                  child: const Text('Refresh integrations'),
                ),
              )
            else
              const Text(
                'Connected actions require a configured gateway and an authorized integration.',
              ),
            for (final item in connections.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.key.label),
                subtitle: Text(item.value ? 'Connected' : 'Available'),
                trailing: TextButton(
                  onPressed: busy
                      ? null
                      : () => item.value
                            ? disconnect(api, item.key)
                            : connect(api, item.key),
                  child: Text(item.value ? 'Disconnect' : 'Connect'),
                ),
              ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),
            const Text(
              'Activity',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
            ),
            if (loading) const LinearProgressIndicator(),
            if (!loading && records.isEmpty)
              const Text('Confirmed actions will appear here.'),
            for (final record in records)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(record.action.title),
                subtitle: Text(
                  '${record.action.kind.label} · ${record.status == 'pending' ? 'Needs verification' : record.status}',
                ),
                trailing:
                    record.action.kind == ActionKind.email ||
                        record.action.kind == ActionKind.message
                    ? IconButton(
                        tooltip: 'Copy draft',
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: record.action.body),
                          );
                          if (context.mounted) notice(context, 'Draft copied');
                        },
                      )
                    : null,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text(record.action.title),
                    scrollable: true,
                    content: SelectableText(
                      [
                        record.action.provider.label,
                        if (record.action.start.isNotEmpty)
                          _display(record.action.start),
                        if (record.action.end.isNotEmpty)
                          _display(record.action.end),
                        if (record.action.body.isNotEmpty) record.action.body,
                        if (record.receipt != null)
                          'Reference: ${record.receipt}',
                      ].join('\n\n'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ActionForm extends StatefulWidget {
  const _ActionForm(this.action, this.connections);
  final WorkflowAction action;
  final Map<ActionProvider, bool> connections;
  @override
  State<_ActionForm> createState() => _ActionFormState();
}

class _ActionFormState extends State<_ActionForm> {
  late var kind = widget.action.kind;
  late var provider = widget.action.provider;
  late final fields = <String, String>{
    for (final key in ['title', 'body', 'start', 'end', 'destination'])
      key: widget.action.toJson()[key] as String,
  };
  String? error;

  Widget field(String key, String label, int limit, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextFormField(
      initialValue: fields[key],
      maxLength: limit,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      decoration: InputDecoration(labelText: label, counterText: ''),
      onChanged: (value) => fields[key] = value,
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Edit action'),
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<ActionKind>(
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Action'),
            items: [
              for (final type in ActionKind.values)
                DropdownMenuItem(value: type, child: Text(type.label)),
            ],
            onChanged: (value) => setState(() {
              kind = value!;
              if (!provider.supports(kind)) provider = ActionProvider.local;
            }),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<ActionProvider>(
            key: ValueKey(kind),
            initialValue: provider,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Destination service'),
            items: [
              for (final item in ActionProvider.values)
                if (item.supports(kind) &&
                    (item == ActionProvider.local ||
                        widget.connections[item] == true ||
                        item == provider))
                  DropdownMenuItem(value: item, child: Text(item.label)),
            ],
            onChanged: (value) => setState(() => provider = value!),
          ),
          field('title', 'Title', 120),
          field('body', 'Details or draft text', 4000, lines: 3),
          if (kind == ActionKind.reminder ||
              kind == ActionKind.event ||
              provider == ActionProvider.tasks)
            field('start', 'Start or due (YYYY-MM-DD HH:MM)', 40),
          if (kind == ActionKind.event)
            field('end', 'End (YYYY-MM-DD HH:MM)', 40),
          if (provider == ActionProvider.gmail)
            field('destination', 'Recipient email (optional)', 200),
          if (provider == ActionProvider.notion)
            field('destination', 'Notion parent page ID', 200),
          if (provider == ActionProvider.slack)
            field('destination', 'Slack conversation ID', 200),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (fields['title']!.trim().isEmpty) {
            setState(() => error = 'Enter a title.');
            return;
          }
          Navigator.pop(
            context,
            WorkflowAction.parse({
              ...fields,
              'id': widget.action.id,
              'kind': kind.name,
            }, provider: provider),
          );
        },
        child: const Text('Save action'),
      ),
    ],
  );
}
