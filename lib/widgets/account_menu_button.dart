import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app.dart';
import '../models/user_models.dart';

/// Tasto Esci delle home. Con altri account entrati su questo dispositivo, o da
/// admin, diventa il menu account: passa a un altro account senza password,
/// aggiungi account, esci. Il router porta alla home del nuovo ruolo.
class AccountMenuButton extends ConsumerWidget {
  const AccountMenuButton({super.key});

  static String _label(UserProfile p) => p.isAdminPriv
      ? 'Admin CSL'
      : p.isAdminCrew
      ? 'Admin Volo'
      : p.fullName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    Future<void> exit({bool keepAccount = false}) async {
      await ref.read(authProvider).signOut(keepAccount: keepAccount);
      if (context.mounted) context.go('/login');
    }

    if (auth.otherAccounts.isEmpty && !auth.isAdmin) {
      return IconButton(
        tooltip: 'Esci',
        onPressed: exit,
        icon: const Icon(Icons.logout),
      );
    }

    Widget item(IconData icon, String text) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(text, overflow: TextOverflow.ellipsis),
    );

    return PopupMenuButton<String>(
      tooltip: 'Account',
      icon: const Icon(Icons.switch_account),
      onSelected: (value) => switch (value) {
        '+' => exit(keepAccount: true),
        '-' => exit(),
        _ => ref.read(authProvider).switchAccount(value),
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: item(
            Icons.account_circle,
            auth.userProfile == null ? '' : _label(auth.userProfile!),
          ),
        ),
        for (final p in auth.otherAccounts)
          PopupMenuItem(
            value: p.id,
            child: item(Icons.swap_horiz, 'Passa a ${_label(p)}'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: '+',
          child: item(Icons.person_add_alt, 'Aggiungi account'),
        ),
        PopupMenuItem(value: '-', child: item(Icons.logout, 'Esci')),
      ],
    );
  }
}
