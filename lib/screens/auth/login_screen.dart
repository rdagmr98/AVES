import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app.dart';
import '../../constants/app_constants.dart';
import '../../models/user_models.dart';
import '../../services/gh_db_service.dart';
import '../../services/user_service.dart';
import '../../widgets/aves_logo_widget.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _loadLastUsername();
  }

  @override
  void dispose() {
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _usernameCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLastUsername() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString('last_username') ?? '';
    if (!mounted || last.isEmpty) {
      return;
    }
    setState(() => _usernameCtrl.text = last);
  }

  Future<void> _saveLastUsername(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_username', username);
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    // Se il DB è vuoto, prova a ricaricare prima di procedere
    final db = GhDbService();
    try {
      if (db.users.isEmpty) {
        await db.init();
      } else {
        // Una password reimpostata vale anche con la pagina già aperta.
        await db.refresh();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Impossibile contattare il server. Controlla la connessione e riprova.',
          ),
          backgroundColor: AppColors.currencyExpired,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Riprova', onPressed: _login),
        ),
      );
      return;
    }

    final auth = ref.read(authProvider);
    final username = _usernameCtrl.text.trim();
    final ok = await auth.signIn(username, _passCtrl.text);
    if (!mounted) {
      return;
    }
    if (ok) {
      await _saveLastUsername(username);
      _navigateToDashboard();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(auth.error ?? 'Errore di accesso'),
          backgroundColor: AppColors.currencyExpired,
        ),
      );
    }
  }

  /// Per chi non ricorda il numero della licenza: sceglie il proprio nome e la
  /// licenza (o lo username) si scrive da sola. Solo account già registrati.
  Future<void> _pickUser() async {
    try {
      final db = GhDbService();
      if (db.users.isEmpty) await db.init();
    } catch (_) {}
    final users = (await UserService().getAllUsers())
        .where((u) => !u.isPreRegistered)
        .toList();
    if (!mounted) return;
    var filtro = '';
    final scelto = await showDialog<UserProfile>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final q = filtro.trim().toLowerCase();
          final lista = users
              .where((u) => u.fullName.toLowerCase().contains(q))
              .toList();
          return AlertDialog(
            title: const Text('Scegli il tuo nome'),
            content: SizedBox(
              width: 360,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Cerca per cognome',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setD(() => filtro = v),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: lista.isEmpty
                        ? const Center(child: Text('Nessun utente trovato'))
                        : ListView.builder(
                            itemCount: lista.length,
                            itemBuilder: (_, i) => ListTile(
                              dense: true,
                              leading: const Icon(Icons.person_outline),
                              title: Text(
                                lista[i].fullName,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.of(ctx).pop(lista[i]),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annulla'),
              ),
            ],
          );
        },
      ),
    );
    if (scelto == null || !mounted) return;
    final user = scelto.username?.trim() ?? '';
    final login = user.isNotEmpty ? user : (scelto.numeroLicenza ?? '').trim();
    setState(() => _usernameCtrl.text = login);
    _passwordFocus.requestFocus();
  }

  Future<void> _forgotPassword() async {
    final ctrl = TextEditingController(text: _usernameCtrl.text.trim());
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Password dimenticata'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'La richiesta arriva agli amministratori, che ti daranno una password temporanea.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Numero Licenza / Username',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () {
              if (ctrl.text.trim().isNotEmpty) Navigator.of(ctx).pop(true);
            },
            child: const Text('Invia richiesta'),
          ),
        ],
      ),
    );
    final login = ctrl.text.trim();
    ctrl.dispose();
    if (send != true || !mounted) return;
    var message =
        'Se l\'utente esiste, la richiesta è stata inviata agli amministratori.';
    try {
      final db = GhDbService();
      if (db.users.isEmpty) await db.init();
      await UserService().requestPasswordReset(login);
    } catch (_) {
      message = 'Impossibile contattare il server. Riprova.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _navigateToDashboard() {
    final auth = ref.read(authProvider);
    if (auth.isAdminPriv) {
      context.go('/admin/priv');
    } else if (auth.isAdminCrew) {
      context.go('/admin/crew');
    } else {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    final logoSize = isMobile ? 96.0 : 120.0;
    final cardPadding = isMobile ? 20.0 : 28.0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.primaryDark,
              AppColors.background,
              AppColors.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AvesLogoWidget(size: logoSize),
                    const SizedBox(height: 24),
                    Text(
                      'AVES',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(
                            color: AppColors.textPrimary,
                            letterSpacing: 10,
                            fontWeight: FontWeight.w900,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'AVIAZIONE DELL\'ESERCITO',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppColors.secondary,
                        letterSpacing: 2.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Gestione Currency',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'v1.0.2 • 27-05-2026',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary.withAlpha(120),
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 36),
                    // Banner di avviso se il database non è ancora caricato
                    if (GhDbService().users.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade900.withAlpha(180),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.orange,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Connessione al database in corso… Se l\'accesso fallisce, riprova tra qualche secondo.',
                                style: TextStyle(
                                  color: Colors.orange.shade200,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Card(
                      child: Padding(
                        padding: EdgeInsets.all(cardPadding),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'ACCESSO',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(letterSpacing: 1.8),
                              ),
                              const SizedBox(height: 16),
                              TextFormField(
                                controller: _usernameCtrl,
                                focusNode: _usernameFocus,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Numero Licenza / Username',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                ),
                                validator: (value) =>
                                    value == null || value.trim().isEmpty
                                    ? 'Campo obbligatorio'
                                    : null,
                                onFieldSubmitted: (_) => FocusScope.of(
                                  context,
                                ).requestFocus(_passwordFocus),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _pickUser,
                                  child: const Text(
                                    'Non ricordi la licenza? Scegli il tuo nome',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _passCtrl,
                                focusNode: _passwordFocus,
                                textInputAction: TextInputAction.done,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outlined),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                    onPressed: () =>
                                        setState(() => _obscure = !_obscure),
                                  ),
                                ),
                                obscureText: _obscure,
                                validator: (value) =>
                                    value == null || value.isEmpty
                                    ? 'Campo obbligatorio'
                                    : null,
                                onFieldSubmitted: (_) => _login(),
                              ),
                              const SizedBox(height: 24),
                              if (auth.isLoading)
                                const Center(child: CircularProgressIndicator())
                              else
                                ElevatedButton(
                                  onPressed: _login,
                                  child: const Text('ACCEDI'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _forgotPassword,
                      child: const Text('Password dimenticata?'),
                    ),
                    TextButton(
                      onPressed: () => context.go('/register'),
                      child: const Text('Non hai un account? Registrati'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
