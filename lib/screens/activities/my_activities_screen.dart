import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/easy_input.dart';
import '../../widgets/radial_add_button.dart';
import '../../widgets/sent_activity.dart';

/// Attività dell'utente per tipo (dalle card currency), con le stesse tessere
/// e card dell'inserimento; il + inserisce.
class MyActivitiesScreen extends ConsumerStatefulWidget {
  const MyActivitiesScreen({super.key, this.initialType});

  final String? initialType;

  @override
  ConsumerState<MyActivitiesScreen> createState() => _MyActivitiesScreenState();
}

class _MyActivitiesScreenState extends ConsumerState<MyActivitiesScreen>
    with SingleTickerProviderStateMixin {
  static const _typeKeys = [
    'maintenance',
    'flight',
    'tob',
    'seminar',
    'useful',
  ];

  late final TabController _tabs = TabController(
    length: activityTypes.length,
    vsync: this,
    initialIndex: _typeKeys.indexOf(widget.initialType ?? '').clamp(0, 4),
  );
  Future<List<SentActivity>>? _all;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _after(Future<String?> action) async {
    final message = await action;
    if (message == null || !mounted) return;
    setState(() => _all = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).userProfile;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    _all ??= loadSentActivities(context, user.id);
    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(fallbackRoute: '/dashboard'),
        title: const Text('Le mie attività'),
      ),
      floatingActionButton: RadialAddButton(
        onSelected: (tab) => context.go('/activities/add?tab=$tab'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: Column(
        children: [
          _centered(
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: AnimatedBuilder(
                animation: _tabs,
                builder: (context, _) => Row(
                  children: [
                    for (var i = 0; i < activityTypes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      // Stesse proporzioni della fila dell'inserimento.
                      Expanded(
                        flex: activityTypes[i].label.length + 4,
                        child: TypeTile(
                          icon: activityTypes[i].icon,
                          label: activityTypes[i].label,
                          selected: _tabs.index == i,
                          onTap: () => _tabs.animateTo(i),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<SentActivity>>(
              future: _all,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text('Errore: ${snap.error}'));
                }
                final all = snap.data;
                if (all == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return TabBarView(
                  controller: _tabs,
                  children: [
                    for (var i = 0; i < activityTypes.length; i++)
                      _page([
                        for (final s in all)
                          if (s.type == i) s,
                      ]),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static Widget _centered(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );

  Widget _page(List<SentActivity> items) {
    final pending = [
      for (final s in items)
        if (!s.validated) s,
    ];
    final done = [
      for (final s in items)
        if (s.validated) s,
    ];
    return ListView(
      // In fondo spazio per il +.
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 112),
      children: [
        _centered(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (items.isEmpty)
                sectionHeading(
                  'Nessuna attività',
                  'Tocca + per inserire la prima.',
                )
              else ...[
                if (pending.isNotEmpty) ...[
                  sectionHeading(
                    'In attesa di validazione',
                    'Finché un amministratore non le valida puoi '
                        'modificarle o eliminarle.',
                  ),
                  for (final s in pending)
                    SentActivityCard(
                      sent: s,
                      onEdit: () => _after(editSent(s)),
                      onDelete: () => _after(deleteSent(context, s)),
                    ),
                  const SizedBox(height: 16),
                ],
                sectionHeading(
                  'Validate',
                  done.isEmpty
                      ? 'Ancora nessuna.'
                      : '${done.length}, la più recente in alto.',
                ),
                for (final s in done) SentActivityCard(sent: s),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
