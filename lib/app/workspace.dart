import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/history/history_view.dart';
import '../features/settings/settings.dart';
import '../features/modes/mode_store.dart';
import '../features/languages/language_preferences.dart';
import '../features/modes/modes_view.dart';
import 'providers.dart';
import 'theme.dart';

const destinations = {
  '/home': ('Home', Icons.home_outlined),
  '/calls': ('All calls', Icons.format_list_bulleted_rounded),
  '/insights': ('Insights', Icons.bar_chart_outlined),
  '/meetings': ('Meetings', Icons.groups_outlined),
  '/modes': ('Modes', Icons.tune_outlined),
  '/knowledge': ('Knowledge base', Icons.menu_book_outlined),
  '/memory': ('AI Memory', Icons.bookmark_outline),
  '/workflows': ('Workflows', Icons.checklist_rounded),
  '/library': ('Template library', Icons.storefront_outlined),
  '/snippets': ('Snippets', Icons.short_text_rounded),
  '/settings': ('Settings', Icons.settings_outlined),
};

class Workspace extends ConsumerStatefulWidget {
  const Workspace({super.key, required this.path, required this.body});
  final String path;
  final Widget body;
  @override
  ConsumerState<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<Workspace> {
  final scaffold = GlobalKey<ScaffoldState>();
  final search = TextEditingController();
  final command = TextEditingController();
  final searchFocus = FocusNode();
  final commandFocus = FocusNode();
  final forward = <String>[];
  bool collapsed = false;
  bool canGoBack = false;
  bool mobileSearch = false;
  String get path => widget.path;
  bool get wide => MediaQuery.sizeOf(context).width >= 860;
  Uri? get dashboard {
    final uri = Uri.tryParse(
      const String.fromEnvironment('SYPHA_DASHBOARD_URL'),
    );
    return uri?.scheme == 'https' && uri!.host.isNotEmpty ? uri : null;
  }

  @override
  void dispose() {
    search.dispose();
    command.dispose();
    searchFocus.dispose();
    commandFocus.dispose();
    super.dispose();
  }

  void navigate(String next) {
    scaffold.currentState?.closeDrawer();
    if (next == path) return;
    forward.clear();
    context.push(next);
  }

  void focusSearch() {
    if (path != '/calls') navigate('/calls');
    setState(() => mobileSearch = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) searchFocus.requestFocus();
    });
  }

  Future<void> submit(String value) async {
    final action = value.trim().toLowerCase().replaceFirst(
      RegExp(r'[.?!]+$'),
      '',
    );
    if (action.isEmpty) return;
    final modes = ref.read(modesProvider).valueOrNull;
    final shortcut = modes?.custom
        .where((mode) => mode.shortcut.toLowerCase() == action)
        .firstOrNull;
    if (action == 'record' || action == 'start recording') {
      context.push('/record');
    } else if (action == 'write' || action == 'writing assistant') {
      context.push('/write');
    } else if (action == 'knowledge' || action == 'knowledge base') {
      navigate('/knowledge');
    } else if (action == 'memory' || action == 'ai memory') {
      navigate('/memory');
    } else if (action == 'workflow' || action == 'workflows') {
      navigate('/workflows');
    } else if (action.startsWith('workflow ')) {
      forward.clear();
      context.push('/workflows', extra: value.trim().substring(9));
    } else if (action == 'record meeting') {
      context.push('/record-meeting');
    } else if (action == 'insights' ||
        action == 'meetings' ||
        action == 'library') {
      navigate('/$action');
    } else if (action == 'settings' ||
        action == 'home' ||
        action == 'modes' ||
        action == 'snippets') {
      navigate('/$action');
    } else if (action.startsWith('snippet ')) {
      forward.clear();
      context.push(
        Uri(
          path: '/snippets',
          queryParameters: {'query': value.trim().substring(8)},
        ).toString(),
      );
    } else if (shortcut != null) {
      try {
        await selectMode(ref, shortcut.id);
        if (!mounted) return;
        context.push('/record');
      } catch (_) {
        if (mounted) notice(context, 'Could not select that voice mode.');
      }
    } else {
      navigate('/calls');
      search.text = action == 'all calls'
          ? ''
          : value.trim().replaceFirst(
              RegExp(r'^search\s+', caseSensitive: false),
              '',
            );
      setState(() => mobileSearch = search.text.isNotEmpty);
    }
    command.clear();
    commandFocus.unfocus();
  }

  Widget sidebar() {
    final colors = Theme.of(context).colorScheme;
    final guest = ref.watch(sessionProvider).guest;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (wide)
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Collapse sidebar',
                      onPressed: () => setState(() => collapsed = true),
                      icon: const Icon(Icons.view_sidebar_outlined, size: 18),
                    ),
                  ),
                const Row(
                  children: [
                    BrandTile(size: 36),
                    SizedBox(width: 10),
                    Text(
                      'Sypha Sync',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () {
                    scaffold.currentState?.closeDrawer();
                    context.push('/record');
                  },
                  icon: const Icon(Icons.mic_none, size: 18),
                  label: const Text('Start recording'),
                ),
                const SizedBox(height: 20),
                for (final item in destinations.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      selected: path == item.key,
                      selectedTileColor: colors.surfaceContainerHighest,
                      selectedColor: colors.onSurface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      minLeadingWidth: 18,
                      horizontalTitleGap: 10,
                      leading: Icon(item.value.$2, size: 19),
                      title: Text(
                        item.value.$1,
                        style: TextStyle(
                          fontWeight: path == item.key
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      onTap: () => navigate(item.key),
                    ),
                  ),
                if (dashboard case final uri?)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.open_in_new, size: 19),
                    title: const Text('Web dashboard'),
                    onTap: () async {
                      if (!await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          ) &&
                          mounted) {
                        notice(context, 'Could not open the web dashboard.');
                      }
                    },
                  ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            onTap: () => navigate('/settings'),
            leading: CircleAvatar(
              backgroundColor: colors.surfaceContainerHighest,
              foregroundColor: colors.onSurface,
              child: Text(guest ? 'G' : 'S'),
            ),
            title: Text(guest ? 'Guest workspace' : 'Personal workspace'),
            subtitle: const Text('On this device'),
            trailing: const Icon(Icons.unfold_more, size: 16),
          ),
        ],
      ),
    );
  }

  Widget searchField({bool keyboardChip = false}) => TextField(
    controller: search,
    focusNode: searchFocus,
    onChanged: (_) {
      if (path != '/calls') navigate('/calls');
      setState(() {});
    },
    decoration: InputDecoration(
      hintText: 'Search calls',
      prefixIcon: const Icon(Icons.search, size: 18),
      suffixIcon: search.text.isNotEmpty
          ? IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                search.clear();
                setState(() {});
              },
            )
          : keyboardChip
          ? const Padding(padding: EdgeInsets.all(8), child: KeyChip('Ctrl+K'))
          : null,
    ),
  );

  Widget toolbar() {
    final current = destinations[path]!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          if (!wide || collapsed)
            IconButton(
              tooltip: 'Open navigation',
              onPressed: () {
                if (wide) {
                  setState(() => collapsed = false);
                } else {
                  scaffold.currentState?.openDrawer();
                }
              },
              icon: const Icon(Icons.menu, size: 20),
            ),
          if (wide) ...[
            IconButton(
              tooltip: 'Back',
              onPressed: canGoBack
                  ? () {
                      forward.add(path);
                      context.pop();
                    }
                  : null,
              icon: const Icon(Icons.chevron_left, size: 20),
            ),
            IconButton(
              tooltip: 'Forward',
              onPressed: forward.isEmpty
                  ? null
                  : () => context.push(forward.removeLast()),
              icon: const Icon(Icons.chevron_right, size: 20),
            ),
            const SizedBox(width: 4),
            Icon(current.$2, size: 18),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              current.$1,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (wide)
            SizedBox(
              width: MediaQuery.sizeOf(context).width >= 1080 ? 280 : 180,
              child: searchField(keyboardChip: true),
            )
          else
            IconButton(
              tooltip: 'Search calls',
              onPressed: focusSearch,
              icon: const Icon(Icons.search, size: 20),
            ),
          if (wide)
            TextButton.icon(
              onPressed: commandFocus.requestFocus,
              icon: const Icon(Icons.auto_awesome_outlined, size: 17),
              label: const Text('Ask'),
            ),
          IconButton(
            tooltip: 'Switch theme',
            onPressed: () => updateTheme(
              context,
              ref,
              Theme.of(context).brightness == Brightness.dark
                  ? ThemeMode.light
                  : ThemeMode.dark,
            ),
            icon: Icon(
              Theme.of(context).brightness == Brightness.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 19,
            ),
          ),
        ],
      ),
    );
  }

  Widget dock() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      constraints: const BoxConstraints(maxWidth: 640),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.auto_awesome_outlined,
              size: 18,
              color: colors.primary,
            ),
          ),
          Expanded(
            child: TextField(
              controller: command,
              focusNode: commandFocus,
              onSubmitted: submit,
              textInputAction: TextInputAction.go,
              decoration: const InputDecoration(
                hintText: 'Search calls or enter a command',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          if (wide)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: KeyChip('Ctrl+J'),
            ),
          IconButton(
            tooltip: 'Dictate a command',
            onPressed: () async {
              final words = await context.push<String>('/dictate-intent');
              if (mounted && words != null) {
                command.text = words.trim();
                commandFocus.requestFocus();
              }
            },
            icon: const Icon(Icons.mic_none, size: 19),
          ),
          IconButton.filled(
            tooltip: 'Run command',
            style: IconButton.styleFrom(
              backgroundColor: indigo,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => submit(command.text),
            icon: const Icon(Icons.arrow_upward, size: 18),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(modesProvider);
    ref.watch(languagePreferencesProvider);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true):
            commandFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyJ, meta: true):
            commandFocus.requestFocus,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: scaffold,
          drawer: wide ? null : Drawer(width: 256, child: sidebar()),
          body: Row(
            children: [
              if (wide && !collapsed) ...[
                SizedBox(width: 256, child: sidebar()),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: SafeArea(
                  child: Column(
                    children: [
                      toolbar(),
                      const Divider(),
                      if (!wide && mobileSearch && path == '/calls')
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: searchField(),
                        ),
                      Expanded(
                        child: _HistoryControls(
                          query: search.text,
                          child: NotificationListener<NavigationNotification>(
                            onNotification: (event) {
                              if (event.canHandlePop != canGoBack) {
                                setState(() => canGoBack = event.canHandlePop);
                              }
                              return false;
                            },
                            child: widget.body,
                          ),
                        ),
                      ),
                      dock(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkspaceHistory extends StatelessWidget {
  const WorkspaceHistory({super.key, this.home = false});
  final bool home;
  @override
  Widget build(BuildContext context) {
    final controls = context
        .dependOnInheritedWidgetOfExactType<_HistoryControls>()!;
    return HistoryView(query: home ? '' : controls.query, home: home);
  }
}

class _HistoryControls extends InheritedWidget {
  const _HistoryControls({required this.query, required super.child});
  final String query;
  @override
  bool updateShouldNotify(_HistoryControls oldWidget) =>
      query != oldWidget.query;
}

class KeyChip extends StatelessWidget {
  const KeyChip(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      child: Text(
        label,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
      ),
    ),
  );
}
