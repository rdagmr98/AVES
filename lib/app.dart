// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'constants/app_constants.dart';
import 'providers/auth_provider.dart';
import 'providers/currency_provider.dart';

import 'screens/activities/add_activity_screen.dart';
import 'screens/activities/my_activities_screen.dart';
import 'screens/activities/pta_screen.dart';
import 'screens/admin/currency_settings_screen.dart';
import 'screens/admin/insert_activity_admin_screen.dart';
import 'screens/admin/pta_management_screen.dart';
import 'screens/admin/user_management_screen.dart';
import 'screens/admin/validate_activities_screen.dart';
import 'screens/auth/change_password_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/dashboard/admin_crew_dashboard.dart';
import 'screens/dashboard/admin_privileges_dashboard.dart';
import 'screens/dashboard/user_dashboard.dart';
import 'screens/profile/profile_screen.dart';
import 'services/gh_db_service.dart';

export 'providers/auth_provider.dart' show authProvider;

final currencyProviderProv = ChangeNotifierProvider<CurrencyProvider>(
  (ref) => CurrencyProvider(),
);

class AvesApp extends ConsumerStatefulWidget {
  const AvesApp({super.key});

  @override
  ConsumerState<AvesApp> createState() => _AvesAppState();
}

class _AvesAppState extends ConsumerState<AvesApp>
    with WidgetsBindingObserver {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final StreamSubscription<html.Event> _unloadSub;

  // Tasto indietro del telefono (web = indietro del browser). La navigazione
  // interna sostituisce la voce di cronologia (routerNeglect); fuori dalla
  // home, o con un dialog aperto, c'è una sola voce in più, la «trappola»:
  // l'indietro la consuma, noi chiudiamo il dialog (o la domanda precedente
  // dell'inserimento, PopScope) oppure torniamo alla home. Dalla home esce.
  // Una volta creata, la trappola si rimette con history.forward(): una
  // pushState senza tocco dell'utente farebbe saltare a Chrome la voce sotto.
  static const _homes = {
    '', // prima della prima rotta
    '/',
    '/login',
    '/dashboard',
    '/admin/priv',
    '/admin/crew',
  };
  bool _trap = false, _hasForward = false, _syncQueued = false;
  int _selfNav = 0;

  String get _path => _router.routerDelegate.currentConfiguration.uri.path;
  NavigatorState? get _nav => _router.routerDelegate.navigatorKey.currentState;

  void _queueSync() {
    if (_syncQueued) return;
    _syncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncQueued = false;
      final need = !_homes.contains(_path) || (_nav?.canPop() ?? false);
      if (need == _trap) return;
      _trap = need;
      final history = html.window.history;
      if (need && !_hasForward) {
        history.pushState(history.state, 'flutter', null);
        return;
      }
      _selfNav++;
      need ? history.forward() : history.back();
      _hasForward = !need;
    });
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final history = html.window.history;
    if (_selfNav > 0) {
      // Spostamento nostro: la voce raggiunta prende l'indirizzo attuale.
      _selfNav--;
      final uri = _router.routerDelegate.currentConfiguration.uri;
      history.replaceState(history.state, 'flutter', '#$uri');
      return true;
    }
    // Indietro dell'utente: è sceso dalla trappola alla voce sotto.
    _trap = false;
    _hasForward = true;
    final handled = await _nav?.maybePop() ?? false;
    if (!handled && !_homes.contains(_path)) _router.go('/');
    _queueSync();
    return true;
  }

  late final GoRouter _router = GoRouter(
    initialLocation: '/',
    routerNeglect: true,
    observers: [_NavChanges(_queueSync)],
    refreshListenable: ref.read(authProvider),
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const _RouterSplashScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const UserDashboard(),
      ),
      GoRoute(
        path: '/admin/priv',
        builder: (context, state) => const AdminPrivilegesDashboard(),
      ),
      GoRoute(
        path: '/admin/crew',
        builder: (context, state) => const AdminCrewDashboard(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/activities/add',
        builder: (context, state) => AddActivityScreen(
          initialTab: int.tryParse(state.uri.queryParameters['tab'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/activities/my',
        builder: (context, state) =>
            MyActivitiesScreen(initialType: state.uri.queryParameters['type']),
      ),
      GoRoute(
        path: '/admin/validate',
        builder: (context, state) => const ValidateActivitiesScreen(),
      ),
      GoRoute(
        path: '/admin/users',
        builder: (context, state) => const UserManagementScreen(),
      ),
      GoRoute(
        path: '/admin/settings',
        builder: (context, state) => const CurrencySettingsScreen(),
      ),
      GoRoute(
        path: '/admin/insert',
        builder: (context, state) => const InsertActivityAdminScreen(),
      ),
      GoRoute(
        path: '/admin/pta',
        builder: (context, state) => const PtaManagementScreen(),
      ),
      GoRoute(path: '/pta', builder: (context, state) => const PtaScreen()),
      GoRoute(
        path: '/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),
    ],
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final location = state.matchedLocation;
      const publicRoutes = {'/', '/login', '/register'};
      const adminPrivRoutes = {'/admin/priv', '/admin/pta'};
      const adminRoutes = {
        '/admin/priv',
        '/admin/crew',
        '/admin/validate',
        '/admin/users',
        '/admin/settings',
        '/admin/insert',
        '/admin/pta',
      };

      String defaultHome() {
        if (auth.isAdminPriv) {
          return '/admin/priv';
        }
        if (auth.isAdminCrew) {
          return '/admin/crew';
        }
        return '/dashboard';
      }

      if (!auth.initialized) {
        return location == '/' ? null : '/';
      }

      if (!auth.isAuthenticated) {
        if (location == '/') {
          return '/login';
        }
        return publicRoutes.contains(location) ? null : '/login';
      }

      if (auth.userProfile?.mustChangePassword == true) {
        return location == '/change-password' ? null : '/change-password';
      }
      if (location == '/change-password') {
        return defaultHome();
      }

      // /register resta: signUp autentica, ma la schermata deve completare
      // licenze/privilegi, mostrare il dialog e fare logout.
      if (location == '/' || location == '/login') {
        return defaultHome();
      }

      // Schermate da tecnico: un admin ci arrivava col tasto indietro dopo un
      // cambio account (cronologia del browser) e vedeva la dashboard utente.
      const userRoutes = {
        '/dashboard',
        '/activities/add',
        '/activities/my',
        '/pta',
      };
      if (userRoutes.contains(location) && auth.role != AppStrings.roleUser) {
        return defaultHome();
      }

      if (adminPrivRoutes.contains(location) && !auth.isAdminPriv) {
        return defaultHome();
      }

      if ((location == '/admin/settings') && !auth.isAdmin) {
        return defaultHome();
      }

      if (location == '/admin/crew' && !auth.isAdminCrew) {
        return defaultHome();
      }

      if (adminRoutes.contains(location) && !auth.isAdmin) {
        return defaultHome();
      }

      return null;
    },
  );

  @override
  void initState() {
    super.initState();
    // Prima del router: così l'indietro del browser arriva qui per primo.
    WidgetsBinding.instance.addObserver(this);
    _router.routerDelegate.addListener(_queueSync);
    GhDbService.saveError.addListener(_onSaveError);
    // Salvataggi in coda non ancora su GitHub: il browser chiede conferma prima
    // di chiudere/ricaricare, così una F5 subito dopo "Salva" non perde dati.
    _unloadSub = html.window.onBeforeUnload.listen((e) {
      if (GhDbService.pendingSaves.value > 0) {
        (e as html.BeforeUnloadEvent).returnValue = 'Salvataggio in corso';
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authProvider).initialize();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.routerDelegate.removeListener(_queueSync);
    GhDbService.saveError.removeListener(_onSaveError);
    _unloadSub.cancel();
    super.dispose();
  }

  void _onSaveError() {
    if (GhDbService.saveError.value == null) return;
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Text(
          'Salvataggio non riuscito. Controlla la connessione e riprova.',
        ),
        backgroundColor: AppColors.currencyExpired,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppStrings.appName,
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      // calendari e testi di sistema in italiano, settimana da lunedì
      locale: const Locale('it'),
      supportedLocales: const [Locale('it')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      // credito dell'autore su ogni schermata, telefono e PC; non intercetta i tocchi
      builder: (context, child) => Stack(
        children: [
          child!,
          const Positioned(
            left: 8,
            bottom: 2,
            child: IgnorePointer(
              child: SafeArea(
                top: false,
                child: Material(
                  type: MaterialType.transparency,
                  child: Text(
                    'Sviluppato da Gianmarco ARDIA',
                    style: TextStyle(fontSize: 9, color: Color(0x8CFFFFFF)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouterSplashScreen extends StatelessWidget {
  const _RouterSplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

/// Avvisa a ogni dialog, sheet o pagina aperti o chiusi.
class _NavChanges extends NavigatorObserver {
  _NavChanges(this.onChange);

  final VoidCallback onChange;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChange();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChange();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChange();
}
