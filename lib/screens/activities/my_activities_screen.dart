import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../models/activity_models.dart';
import '../../services/activity_service.dart';
import '../../services/hours_format.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../widgets/radial_add_button.dart';

class MyActivitiesScreen extends ConsumerStatefulWidget {
  const MyActivitiesScreen({super.key, this.initialType});

  final String? initialType;

  @override
  ConsumerState<MyActivitiesScreen> createState() => _MyActivitiesScreenState();
}

class _MyActivitiesScreenState extends ConsumerState<MyActivitiesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late Future<_MyActivitiesData> _future;
  final _service = ActivityService();

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).userProfile;
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: _initialTabIndex(widget.initialType),
    );
    _future = user == null
        ? Future.value(const _MyActivitiesData.empty())
        : _load(user.id);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  int _initialTabIndex(String? type) {
    switch (type) {
      case 'flight':
        return 1;
      case 'tob':
        return 2;
      case 'seminar':
        return 3;
      case 'useful':
        return 4;
      case 'maintenance':
      default:
        return 0;
    }
  }

  void _reload(String userId) {
    setState(() => _future = _load(userId));
  }

  Future<bool> _confirmDelete(String title) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Conferma eliminazione'),
        content: Text('Eliminare l\'attività "$title"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _deleteActivity({
    required String title,
    required Future<void> Function() delete,
    required String userId,
  }) async {
    final confirmed = await _confirmDelete(title);
    if (!confirmed) {
      return;
    }
    await delete();
    if (!mounted) {
      return;
    }
    _reload(userId);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Attività eliminata.')));
  }

  // Modifica finché nessun admin l'ha validata (ricontrollato al salvataggio).
  Future<void> _editActivity(
    Future<bool> Function() edit,
    String userId,
  ) async {
    String message;
    try {
      if (!await edit()) return;
      message = 'Attività modificata.';
    } catch (e) {
      message = e.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    _reload(userId);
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

    final isCompactTabs = MediaQuery.of(context).size.width < 520;
    return Scaffold(
      floatingActionButton: RadialAddButton(
        onSelected: (tab) => context.go('/activities/add?tab=$tab'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      appBar: AppBar(
        title: const Text('Le Mie Attività'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: isCompactTabs,
          tabAlignment: isCompactTabs ? TabAlignment.start : null,
          tabs: const [
            Tab(text: 'Manutenzione'),
            Tab(text: 'Volo'),
            Tab(text: 'TOB'),
            Tab(text: 'Seminari'),
            Tab(text: 'Altre'),
          ],
        ),
      ),
      body: FutureBuilder<_MyActivitiesData>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return TabBarView(
            controller: _tabController,
            children: [
              _ActivitySection(
                title: 'Manutenzione',
                children: data.maintenance
                    .map(
                      (item) => _ActivityListTile(
                        title: '${item.helicopterCode} · ${item.privilegeName}',
                        subtitle: item.description ?? 'Nessuna descrizione',
                        date: item.activityDate,
                        isValidated: item.isValidated,
                        onEdit: item.id != null && !item.isValidated
                            ? () => _editActivity(
                                () => editMaintenanceActivity(
                                  context,
                                  item,
                                  pendingOnly: true,
                                ),
                                user.id,
                              )
                            : null,
                        onDelete: item.id != null && !item.isValidated
                            ? () {
                                _deleteActivity(
                                  title:
                                      '${item.helicopterCode} · ${item.privilegeName}',
                                  delete: () => _service
                                      .deleteMaintenanceActivity(item.id!),
                                  userId: user.id,
                                );
                              }
                            : null,
                      ),
                    )
                    .toList(),
              ),
              _ActivitySection(
                title: 'Volo',
                children: data.flight
                    .map(
                      (item) => _ActivityListTile(
                        title:
                            '${item.helicopterCode} · ${formatHours(item.flightHours)} h',
                        subtitle: item.description ?? 'Nessuna descrizione',
                        date: item.activityDate,
                        isValidated: item.isValidated,
                        onEdit: item.id != null && !item.isValidated
                            ? () => _editActivity(
                                () => editFlightActivity(
                                  context,
                                  item,
                                  pendingOnly: true,
                                ),
                                user.id,
                              )
                            : null,
                        onDelete: item.id != null && !item.isValidated
                            ? () {
                                _deleteActivity(
                                  title:
                                      '${item.helicopterCode} · ${formatHours(item.flightHours)} h',
                                  delete: () =>
                                      _service.deleteFlightActivity(item.id!),
                                  userId: user.id,
                                );
                              }
                            : null,
                      ),
                    )
                    .toList(),
              ),
              _ActivitySection(
                title: 'TOB',
                children: data.tob
                    .map(
                      (item) => _ActivityListTile(
                        title:
                            '${item.helicopterCode} · ${item.capabilityName} · ${formatHours(item.flightHours)} h',
                        subtitle: item.description ?? 'Nessuna descrizione',
                        date: item.activityDate,
                        isValidated: item.isValidated,
                        onEdit: item.id != null && !item.isValidated
                            ? () => _editActivity(
                                () => editTobActivity(
                                  context,
                                  item,
                                  pendingOnly: true,
                                ),
                                user.id,
                              )
                            : null,
                        onDelete: item.id != null && !item.isValidated
                            ? () {
                                _deleteActivity(
                                  title:
                                      '${item.helicopterCode} · ${item.capabilityName}',
                                  delete: () =>
                                      _service.deleteTobActivity(item.id!),
                                  userId: user.id,
                                );
                              }
                            : null,
                      ),
                    )
                    .toList(),
              ),
              _ActivitySection(
                title: 'Seminari NAM/MHF',
                children: data.seminars
                    .map(
                      (item) => _ActivityListTile(
                        title: 'Seminario NAM/MHF',
                        subtitle:
                            item.description ??
                            'Aggiornamento biennale NAM e MHF',
                        date: item.seminarDate,
                        isValidated: item.isValidated,
                        onEdit: item.id != null && !item.isValidated
                            ? () => _editActivity(
                                () => editSeminarActivity(
                                  context,
                                  item,
                                  pendingOnly: true,
                                ),
                                user.id,
                              )
                            : null,
                        onDelete: item.id != null && !item.isValidated
                            ? () {
                                _deleteActivity(
                                  title: 'Seminario NAM/MHF',
                                  delete: () =>
                                      _service.deleteSeminarActivity(item.id!),
                                  userId: user.id,
                                );
                              }
                            : null,
                      ),
                    )
                    .toList(),
              ),
              _ActivitySection(
                title: 'Altre attività tecniche',
                children: data.useful
                    .map(
                      (item) => _ActivityListTile(
                        title: item.helicopterCode.isEmpty
                            ? item.activityKind
                            : '${item.helicopterCode} · ${item.activityKind}',
                        subtitle: item.description ?? 'Nessuna descrizione',
                        date: item.activityDate,
                        isValidated: item.isValidated,
                        onEdit: item.id != null && !item.isValidated
                            ? () => _editActivity(
                                () => editUsefulActivity(
                                  context,
                                  item,
                                  pendingOnly: true,
                                ),
                                user.id,
                              )
                            : null,
                        onDelete: item.id != null && !item.isValidated
                            ? () {
                                _deleteActivity(
                                  title: item.activityKind,
                                  delete: () =>
                                      _service.deleteUsefulActivity(item.id!),
                                  userId: user.id,
                                );
                              }
                            : null,
                      ),
                    )
                    .toList(),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<_MyActivitiesData> _load(String userId) async {
    final maintenance = await _service.getUserMaintenanceActivities(userId);
    final flight = await _service.getUserFlightActivities(userId);
    final tob = await _service.getUserTobActivities(userId);
    final seminars = await _service.getUserSeminarActivities(userId);
    final useful = await _service.getUserUsefulActivities(userId);
    return _MyActivitiesData(
      maintenance: maintenance,
      flight: flight,
      tob: tob,
      seminars: seminars,
      useful: useful,
    );
  }
}

class _MyActivitiesData {
  const _MyActivitiesData({
    required this.maintenance,
    required this.flight,
    required this.tob,
    required this.seminars,
    required this.useful,
  });

  const _MyActivitiesData.empty()
    : maintenance = const [],
      flight = const [],
      tob = const [],
      seminars = const [],
      useful = const [];

  final List<MaintenanceActivity> maintenance;
  final List<FlightActivity> flight;
  final List<TobActivity> tob;
  final List<SeminarActivity> seminars;
  final List<UsefulActivity> useful;
}

class _ActivitySection extends StatelessWidget {
  const _ActivitySection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      // In basso spazio per il "+".
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (children.isEmpty)
                  const Text('Nessuna attività registrata.')
                else
                  ...children,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivityListTile extends StatelessWidget {
  const _ActivityListTile({
    required this.title,
    required this.subtitle,
    required this.date,
    required this.isValidated,
    this.onEdit,
    this.onDelete,
  });

  final String title;
  final String subtitle;
  final DateTime date;
  final bool isValidated;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, softWrap: true),
      subtitle: Text(
        '$subtitle\n${DateFormat('dd/MM/yyyy').format(date)}',
        softWrap: true,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Chip(
            label: Text(isValidated ? 'Validata' : 'In attesa', softWrap: true),
          ),
          if (onEdit != null)
            IconButton(
              tooltip: 'Modifica attività',
              visualDensity: VisualDensity.compact,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
          if (onDelete != null) ...[
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Elimina attività',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            ),
          ],
        ],
      ),
    );
  }
}
