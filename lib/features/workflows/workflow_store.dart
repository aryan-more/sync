import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import '../../core/local_store.dart';
import '../offline/privacy_store.dart';

enum ActionKind {
  task('Task'),
  reminder('Reminder'),
  event('Calendar event'),
  email('Email draft'),
  message('Message'),
  note('Note'),
  agenda('Meeting agenda');

  const ActionKind(this.label);
  final String label;
}

enum ActionProvider {
  local('This device'),
  calendar('Google Calendar'),
  tasks('Google Tasks'),
  gmail('Gmail'),
  notion('Notion'),
  slack('Slack');

  const ActionProvider(this.label);
  final String label;

  bool supports(ActionKind kind) => switch (this) {
    local => true,
    calendar => kind == ActionKind.event,
    tasks => kind == ActionKind.task,
    gmail => kind == ActionKind.email,
    notion => kind == ActionKind.note || kind == ActionKind.agenda,
    slack => kind == ActionKind.message,
  };
}

class WorkflowAction {
  const WorkflowAction(
    this.id,
    this.kind,
    this.title, {
    this.body = '',
    this.start = '',
    this.end = '',
    this.destination = '',
    this.provider = ActionProvider.local,
  });
  final String id, title, body, start, end, destination;
  final ActionKind kind;
  final ActionProvider provider;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'body': body,
    'start': start,
    'end': end,
    'destination': destination,
  };

  factory WorkflowAction.parse(
    Object? value, {
    ActionProvider provider = ActionProvider.local,
  }) {
    if (value is! Map) throw const FormatException('Invalid workflow action.');
    return WorkflowAction(
      value['id'] as String? ?? LocalStore.ids.v4(),
      ActionKind.values.byName(value['kind'] as String),
      value['title'] as String,
      body: value['body'] as String? ?? '',
      start: value['start'] as String? ?? '',
      end: value['end'] as String? ?? '',
      destination: value['destination'] as String? ?? '',
      provider: provider,
    );
  }

  WorkflowAction validated(DateTime now) {
    if (title.trim().isEmpty ||
        title.length > 120 ||
        body.length > 4000 ||
        destination.length > 200 ||
        !provider.supports(kind)) {
      throw const FormatException(
        'Review the title, content and destination of every action.',
      );
    }
    final begins = date(start);
    final ends = date(end);
    if (kind == ActionKind.reminder &&
        (begins == null || !begins.isAfter(now))) {
      throw const FormatException('A reminder needs a future date and time.');
    }
    if (kind == ActionKind.event &&
        (begins == null || ends == null || !ends.isAfter(begins))) {
      throw const FormatException(
        'A calendar event needs a start and a later end.',
      );
    }
    if ((provider == ActionProvider.slack ||
            provider == ActionProvider.notion) &&
        destination.trim().isEmpty) {
      throw FormatException('Enter the destination for ${provider.label}.');
    }
    return WorkflowAction(
      id,
      kind,
      title.trim(),
      body: body.trim(),
      start: begins?.toUtc().toIso8601String() ?? '',
      end: ends?.toUtc().toIso8601String() ?? '',
      destination: destination.trim(),
      provider: provider,
    );
  }

  static DateTime? date(String value) {
    final input = value.trim();
    if (input.isEmpty) return null;
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})?$',
    ).firstMatch(input);
    final result = DateTime.tryParse(input);
    if (match != null && result != null) {
      final year = int.parse(match[1]!);
      final month = int.parse(match[2]!);
      final day = int.parse(match[3]!);
      if (month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= DateTime(year, month + 1, 0).day &&
          int.parse(match[4]!) < 24 &&
          int.parse(match[5]!) < 60) {
        return result;
      }
    }
    throw const FormatException(
      'Use a date and time such as 2030-07-01 10:00.',
    );
  }
}

List<WorkflowAction> offlinePlan(String speech, DateTime now) {
  final parts = speech.trim().split(
    RegExp(
      r'\n+|\s+(?:and then|then)\s+(?=(?:remind me|create|add|task|note|agenda)\b)',
      caseSensitive: false,
    ),
  );
  if (parts.length > 6) {
    throw const FormatException('A workflow can contain up to six steps.');
  }
  final plan = <WorkflowAction>[];
  for (final part in parts) {
    final step = _offlineStep(part, now);
    if (step.isEmpty) return [];
    plan.addAll(step);
  }
  return plan;
}

List<WorkflowAction> _offlineStep(String speech, DateTime now) {
  final text = speech.trim();
  final reminder = RegExp(
    r'^remind me to (.+?) (today|tomorrow) at (\d{1,2})(?::(\d{2}))?\s*(am|pm)?[.!?]?$',
    caseSensitive: false,
  ).firstMatch(text);
  if (reminder != null) {
    var hour = int.parse(reminder[3]!);
    final minute = int.tryParse(reminder[4] ?? '') ?? 0;
    final meridiem = reminder[5]?.toLowerCase();
    if (minute >= 60 ||
        hour >= 24 ||
        (meridiem != null && (hour < 1 || hour > 12))) {
      throw const FormatException('Check the time in this reminder.');
    }
    if (meridiem != null) hour = hour % 12 + (meridiem == 'pm' ? 12 : 0);
    final day = now.day + (reminder[2]!.toLowerCase() == 'tomorrow' ? 1 : 0);
    final due = DateTime(now.year, now.month, day, hour, minute);
    return [
      WorkflowAction(
        LocalStore.ids.v4(),
        ActionKind.reminder,
        reminder[1]!,
        start: due.toIso8601String(),
      ),
    ];
  }
  final direct = RegExp(
    r'^(?:create |add )?(task|note|agenda)\s*[:\-]?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (direct != null) {
    final target = direct[2]!;
    return [
      WorkflowAction(
        LocalStore.ids.v4(),
        ActionKind.values.byName(direct[1]!.toLowerCase()),
        String.fromCharCodes(target.runes.take(120)),
        body: target,
      ),
    ];
  }
  return [];
}

String localTimestamp(DateTime value) {
  if (value.isUtc) return value.toIso8601String();
  final offset = value.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  return '${value.toIso8601String()}$sign${offset.inHours.abs().toString().padLeft(2, '0')}:${(offset.inMinutes.abs() % 60).toString().padLeft(2, '0')}';
}

final workflowStoreProvider = FutureProvider<WorkflowStore?>((ref) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return null;
  return WorkflowStore((await ref.watch(storageProvider.future)).db, owner);
});

final workflowApiProvider = Provider<WorkflowApi>((ref) {
  final token = ref.watch(cloudAccessTokenProvider);
  return WorkflowApi(
    gatewayEndpoint(const String.fromEnvironment('SYPHA_WORKFLOW_URL'), '/'),
    token,
  );
});

class WorkflowApi {
  const WorkflowApi(this.base, this.token);
  final Uri? base;
  final String? token;

  DraftGateway endpoint(String path) =>
      DraftGateway(base?.resolve(path), token, label: 'workflow service');
  bool get available => endpoint('/v1/workflows/plan').available;

  Future<List<WorkflowAction>> plan(String source, DateTime now) async {
    final result = await endpoint(
      '/v1/workflows/plan',
    ).post({'text': source, 'now': localTimestamp(now)});
    if (result is! Map || result['actions'] is! List) {
      throw const FormatException('The model returned an invalid plan.');
    }
    final rows = result['actions'] as List;
    if (rows.isEmpty || rows.length > 6) {
      throw const FormatException('No supported workflow could be planned.');
    }
    return rows.map((item) => WorkflowAction.parse(item)).toList();
  }

  Future<Map<ActionProvider, bool>> integrations() async {
    final result = await endpoint(
      '/v1/integrations',
    ).post({'operation': 'list'});
    if (result is! Map || result['providers'] is! List) {
      throw const FormatException('Could not read connected services.');
    }
    return {
      for (final item in result['providers'] as List)
        ActionProvider.values.byName(item['provider'] as String):
            item['connected'] == true,
    };
  }

  Future<Uri> connect(ActionProvider provider) async {
    final result = await endpoint(
      '/v1/integrations',
    ).post({'operation': 'connect', 'provider': provider.name});
    final uri = result is Map && result['url'] is String
        ? Uri.tryParse(result['url'] as String)
        : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        !{
          'accounts.google.com',
          'api.notion.com',
          'slack.com',
        }.contains(uri.host)) {
      throw const FormatException('Invalid provider sign-in link.');
    }
    return uri;
  }

  Future<void> disconnect(ActionProvider provider) async {
    await endpoint(
      '/v1/integrations',
    ).post({'operation': 'disconnect', 'provider': provider.name});
  }

  Future<({String status, String? receipt})> execute(
    WorkflowAction action,
  ) async {
    final data = await endpoint('/v1/workflows/execute').post({
      'confirmed': true,
      'provider': action.provider.name,
      'action': action.toJson(),
    });
    if (data is! Map ||
        !{'pending', 'failed', 'completed'}.contains(data['status'])) {
      throw const FormatException('Could not verify the provider result.');
    }
    return (
      status: data['status'] as String,
      receipt: data['receipt'] as String?,
    );
  }
}

typedef WorkflowRecord = ({
  WorkflowAction action,
  String status,
  String? receipt,
});

class WorkflowStore {
  const WorkflowStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<List<({String id, String name, List<WorkflowAction> actions})>>
  templates() async {
    final rows = await db.query(
      'workflow_templates',
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at DESC',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          name: row['name'] as String,
          actions: [
            for (final step in jsonDecode(row['steps'] as String) as List)
              WorkflowAction.parse(
                step,
                provider: ActionProvider.values.byName(
                  step['provider'] as String,
                ),
              ),
          ],
        ),
    ];
  }

  Future<void> saveTemplate(String name, List<WorkflowAction> steps) async {
    if (name.trim().isEmpty ||
        name.length > 80 ||
        steps.isEmpty ||
        steps.length > 6 ||
        steps.any(
          (step) =>
              step.title.trim().isEmpty ||
              step.title.length > 120 ||
              step.body.length > 4000 ||
              !step.provider.supports(step.kind),
        )) {
      throw const FormatException(
        'Use a name and one to six valid workflow steps.',
      );
    }
    await db.insert('workflow_templates', {
      'id': LocalStore.ids.v4(),
      'user_id': owner,
      'name': name.trim(),
      'steps': jsonEncode([
        for (final step in steps)
          {...step.toJson(), 'provider': step.provider.name},
      ]),
      'created_at': LocalStore.now,
    });
  }

  Future<void> removeTemplate(String id) => db.delete(
    'workflow_templates',
    where: 'user_id = ? AND id = ?',
    whereArgs: [owner, id],
  );

  Future<List<WorkflowRecord>> history() async {
    final rows = await db.query(
      'workflow_actions',
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at DESC, id',
    );
    return [
      for (final row in rows)
        (
          action: WorkflowAction.parse(
            jsonDecode(row['action'] as String),
            provider: ActionProvider.values.byName(row['provider'] as String),
          ),
          status: row['status'] as String,
          receipt: row['receipt'] as String?,
        ),
    ];
  }

  Future<String> execute(
    WorkflowAction action,
    WorkflowApi api, {
    required bool confirmed,
  }) async {
    if (!confirmed) throw StateError('Explicit confirmation is required.');
    final existing = await db.transaction((txn) async {
      final previous = (await txn.query(
        'workflow_actions',
        where: 'id = ? AND user_id = ?',
        whereArgs: [action.id, owner],
      )).firstOrNull;
      if (previous != null) return previous['status'] as String;
      final now = LocalStore.now;
      await txn.insert('workflow_actions', {
        'id': action.id,
        'user_id': owner,
        'provider': action.provider.name,
        'action': jsonEncode(action.toJson()),
        'status': 'pending',
        'created_at': now,
        'updated_at': now,
      });
      return null;
    });
    if (existing != null) return existing;
    var status = 'pending';
    String? receipt;
    try {
      if (action.provider != ActionProvider.local) {
        final result = await api.execute(action);
        status = result.status;
        receipt = result.receipt;
      } else {
        if (action.kind == ActionKind.reminder) {
          final scheduled = await const MethodChannel('app.syphasync/reminders')
              .invokeMethod<bool>('schedule', {
                'id': action.id,
                'title': action.title,
                'body': action.body,
                'when': DateTime.parse(action.start).millisecondsSinceEpoch,
              });
          status = scheduled == true ? 'completed' : 'failed';
        } else {
          status = 'completed';
        }
      }
    } catch (_) {
      // A lost provider response leaves an unresolved receipt, so it cannot be executed twice.
      if (action.provider == ActionProvider.local) status = 'failed';
    }
    await db.update(
      'workflow_actions',
      {'status': status, 'receipt': receipt, 'updated_at': LocalStore.now},
      where: 'id = ? AND user_id = ?',
      whereArgs: [action.id, owner],
    );
    return status;
  }
}
