import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../constants/app_constants.dart';
import '../../data/helicopter_catalog.dart';
import '../../models/activity_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/currency_service.dart';
import '../../services/notification_service.dart';
import '../../services/pta_service.dart';
import '../../services/web_notification_service.dart';
import '../../widgets/account_menu_button.dart';
import '../../widgets/aves_logo_widget.dart';
import '../../widgets/form_parts.dart';
import '../../widgets/maml_viewer.dart';
import '../../widgets/stamp_widget.dart';
import '../../services/hours_format.dart';
import '../../widgets/notification_panel_widget.dart';
import '../../widgets/radial_add_button.dart';
import '../../widgets/user_avatar.dart';

class UserDashboard extends ConsumerStatefulWidget {
  const UserDashboard({super.key});

  @override
  ConsumerState<UserDashboard> createState() => _UserDashboardState();
}

class _UserDashboardState extends ConsumerState<UserDashboard> {
  final _ptaService = PtaService();
  bool _emailDialogOpen = false;

  void _promptInstitutionalEmail(UserProfile user) {
    if (_emailDialogOpen || user.isAdmin || user.hasInstitutionalEmail) {
      return;
    }
    _emailDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text(
            'Email istituzionale richiesta',
            textAlign: TextAlign.center,
          ),
          content: const Text(
            'Per continuare ad utilizzare l\'app è necessario inserire il tuo indirizzo email istituzionale (@esercito.difesa.it). Vai al profilo per completare i dati.',
            textAlign: TextAlign.center,
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                context.go('/profile');
              },
              child: const Text('Vai al Profilo'),
            ),
          ],
        ),
      );
      _emailDialogOpen = false;
    });
  }

  // GO/NO GO dice già lo stato: il sottotitolo serve solo se la causa è il seminario.
  // Es. "Seminario MHF scaduto", "Seminario NAM mancante" (label di currency_service).
  String _maintenanceSubtitle(CurrencyStatus? status) {
    final label = status?.label ?? '';
    final i = label.indexOf('seminario');
    if (i < 0 || !(status!.isExpired || status.isWarning)) return '';
    return 'S${label.substring(i + 1)}';
  }

  DateTime? _maintenanceExpiryDate(CurrencyStatus? status) {
    final currentStatus =
        status ??
        const CurrencyStatus(
          status: CurrencyStatusEnum.noData,
          label: 'Nessun dato',
        );
    if (currentStatus.label.toLowerCase().contains('seminario') &&
        currentStatus.secondaryExpiryDate != null) {
      return currentStatus.secondaryExpiryDate;
    }
    return currentStatus.expiryDate;
  }

  String _flightSubtitle(CurrencyStatus? status) {
    final currentStatus =
        status ??
        const CurrencyStatus(
          status: CurrencyStatusEnum.noData,
          label: 'Nessun dato',
        );
    final hours = currentStatus.flightHours;
    final minHours = currentStatus.minFlightHours;
    if (hours != null && minHours != null) {
      return '${formatHours(hours)} h  /  ${formatHours(minHours)} h';
    }
    return 'Nessun dato ore di volo';
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.userProfile;
    final today = DateTime.now();
    final flightFitnessDate = user?.flightFitnessExpiry;
    final flightFitnessBlocking =
        flightFitnessDate != null &&
        flightFitnessDate.isBefore(
          DateTime(today.year, today.month, today.day),
        );

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    _promptInstitutionalEmail(user);

    final hasMaintenanceAccess =
        auth.licenses.isNotEmpty || auth.privileges.isNotEmpty;
    final helicopterIds = <int>{
      ...auth.licenses.map((item) => item.helicopterTypeId),
      ...auth.privileges.map((item) => item.helicopterTypeId),
      ...auth.crewAssignments.map((item) => item.helicopterTypeId),
      ...auth.tobCapabilities.map((item) => item.helicopterTypeId),
    };
    final assignedHelicopters = auth.helicopterTypes
        .where((item) => helicopterIds.contains(item.id))
        .toList();
    final blockingPtas = _ptaService.getBlockingPtaForUser(user.id);
    final unreadPtas = _ptaService.getUserUnreadPtas(user.id);

    Future<void> openNotifications() async {
      // Da PC dialog largo al centro, sul telefono foglio dal basso.
      final desk = desktopWidth(context, max: 900);
      if (desk != null) {
        await showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: desk,
              height: MediaQuery.sizeOf(context).height * 0.8,
              child: NotificationPanelWidget(userId: user.id),
            ),
          ),
        );
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => FractionallySizedBox(
          heightFactor: 0.88,
          child: NotificationPanelWidget(userId: user.id),
        ),
      );
    }

    final tobFascia = auth.crewAssignments
        .where((item) => item.crewType == 'TOB')
        .map((item) => item.fascia)
        .firstWhere((item) => item != null, orElse: () => null);

    // Idoneità al volo scaduta: sospende tutte le currency di equipaggio.
    const fitnessExpired = CurrencyStatus(
      status: CurrencyStatusEnum.expired,
      label: 'Idoneità al volo scaduta',
    );
    CurrencyStatus? crewStatus(String key) =>
        flightFitnessBlocking ? fitnessExpired : auth.currency[key];
    DateTime? crewExpiry(String key) => flightFitnessBlocking
        ? flightFitnessDate
        : auth.currency[key]?.expiryDate;

    // Tocco su una miniatura: privilegi con GO/NO GO e qualifiche di volo.
    void openHelicopter(HelicopterType heli) {
      String? fascia;
      for (final c in auth.crewAssignments) {
        if (c.helicopterTypeId == heli.id && c.crewType == 'TOB') {
          fascia = c.fascia;
        }
      }
      final crewTypes = auth.crewAssignments
          .where((c) => c.helicopterTypeId == heli.id)
          .map((c) => c.crewType)
          .toSet();
      Widget sheet(BuildContext _) => _HelicopterSheet(
        helicopter: heli,
        privileges: auth.privileges
            .where((p) => p.helicopterTypeId == heli.id)
            .toList(),
        licenses: [
          for (final l in auth.licenses)
            if (l.helicopterTypeId == heli.id) l.licenseName,
        ],
        maintenance: auth.currency['maintenance'],
        perPrivilege: CurrencyService().getPerPrivilegeCurrency(
          user.id,
          helicopterTypeIds: {heli.id},
        ),
        flight: [
          if (crewTypes.isNotEmpty)
            (
              crewTypes.contains('T')
                  ? 'Volo T'
                  : crewTypes.contains('TOB')
                  ? 'Volo TOB'
                  : 'Volo MTB',
              '3 h a semestre',
              crewStatus('flight_t'),
            ),
          if (crewTypes.contains('TOB'))
            ('Base TOB', 'Fascia ${fascia ?? '-'}', crewStatus('tob_base')),
          for (final cap in auth.tobCapabilities)
            if (cap.helicopterTypeId == heli.id)
              (
                cap.capabilityName,
                'Capacità TOB',
                crewStatus('tob_${heli.id}_${cap.tobCapabilityId}'),
              ),
          if (crewTypes.contains('MTB'))
            ('Mitragliere di Bordo', 'Poligono', crewStatus('mtb')),
        ],
      );
      // Da PC dialog largo al centro, sul telefono foglio dal basso.
      final desk = desktopWidth(context, max: 1000);
      if (desk != null) {
        showDialog<void>(
          context: context,
          builder: (c) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: desk, child: sheet(c)),
          ),
        );
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppColors.surface,
        builder: sheet,
      );
    }

    // Volo: una card sola (richiesta 6/12). Il TOB contiene la T: le sue ore
    // valgono anche per le 3 h a semestre. TOB in regola → card TOB; TOB
    // scaduto con le ore del semestre fatte → card T in regola con avviso
    // «TOB NO GO»; ore del semestre mancanti → NO GO. L'MTB idem col poligono.
    bool ok(CurrencyStatus? s) =>
        s != null && s.hasData && !s.isExpired && !s.isSuspended;
    // Tra due currency in regola conta quella che scade prima.
    CurrencyStatus? first(CurrencyStatus? a, CurrencyStatus? b) =>
        a?.expiryDate == null
        ? b
        : b?.expiryDate == null || !b!.expiryDate!.isBefore(a!.expiryDate!)
        ? a
        : b;
    final semester = crewStatus('flight_t');
    final fitSub = flightFitnessBlocking ? 'Idoneità scaduta' : null;
    _CurrencyCard? flightCard;
    if (auth.hasTobCrew) {
      final base = crewStatus('tob_base');
      final lostCaps = [
        for (final cap in auth.tobCapabilities)
          if (!ok(
            crewStatus('tob_${cap.helicopterTypeId}_${cap.tobCapabilityId}'),
          ))
            cap.capabilityName,
      ];
      final tobOk = ok(base);
      final shown = !ok(semester)
          ? semester
          : tobOk
          ? first(semester, base)
          : semester;
      flightCard = _CurrencyCard(
        title: ok(semester) && !tobOk ? 'Volo T' : 'TOB',
        status: shown,
        subtitle:
            fitSub ??
            (ok(semester) && tobOk
                ? 'Fascia ${tobFascia ?? '-'}'
                : _flightSubtitle(auth.currency['flight_t'])),
        expiry: shown?.expiryDate,
        alert: !ok(semester) || flightFitnessBlocking
            ? null
            : !tobOk
            ? 'TOB NO GO'
            : lostCaps.isNotEmpty
            ? '${lostCaps.join(', ')} scadut${lostCaps.length > 1 ? 'e' : 'a'}'
            : null,
        alertColor: tobOk
            ? AppColors.currencyWarning
            : AppColors.currencyExpired,
        onTap: () => context.go('/activities/my?type=tob'),
      );
    } else if (auth.hasTCrew) {
      flightCard = _CurrencyCard(
        title: 'Volo T',
        status: semester,
        subtitle: fitSub ?? _flightSubtitle(auth.currency['flight_t']),
        expiry: crewExpiry('flight_t'),
        onTap: () => context.go('/activities/my?type=flight'),
      );
    } else if (auth.hasMdbCrew) {
      final range = crewStatus('mtb');
      final shown = !ok(semester)
          ? semester
          : !ok(range)
          ? range
          : first(semester, range);
      flightCard = _CurrencyCard(
        title: 'Mitragliere di Bordo',
        status: shown,
        subtitle:
            fitSub ??
            (!ok(range) && ok(semester)
                ? 'Poligono scaduto'
                : _flightSubtitle(auth.currency['flight_t'])),
        expiry: shown?.expiryDate,
        onTap: () => context.go('/activities/my?type=flight'),
      );
    }

    final currencyCards = <_CurrencyCard>[
      if (hasMaintenanceAccess)
        _CurrencyCard(
          title: 'Manutenzione',
          status: auth.currency['maintenance'],
          subtitle: _maintenanceSubtitle(auth.currency['maintenance']),
          expiry: _maintenanceExpiryDate(auth.currency['maintenance']),
          onTap: () => context.go('/activities/my?type=maintenance'),
        ),
      ?flightCard,
    ];

    final textTheme = Theme.of(context).textTheme;
    final sectionStyle = textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
    );
    // Anello attorno all'avatar = stato peggiore tra le currency mostrate.
    const rank = [
      CurrencyStatusEnum.valid,
      CurrencyStatusEnum.noData,
      CurrencyStatusEnum.warning,
      CurrencyStatusEnum.suspended,
      CurrencyStatusEnum.expired,
    ];
    final worst =
        [
          for (final card in currencyCards)
            card.status?.status ?? CurrencyStatusEnum.noData,
          if (currencyCards.any((c) => c.alert != null))
            CurrencyStatusEnum.warning,
          if (blockingPtas.isNotEmpty) CurrencyStatusEnum.suspended,
        ].fold<CurrencyStatusEnum?>(
          null,
          (a, b) => a == null || rank.indexOf(b) > rank.indexOf(a) ? b : a,
        );

    final header = _CompactHeader(
      user: user,
      ringColor: worst == null
          ? null
          : CurrencyStatus(status: worst, label: '').color,
      badges: [
        if (user.isTi) _Badge('TI', Colors.blue.shade300),
        if (user.isEtp) _Badge('ETP', Colors.purple.shade200),
      ],
      caption: flightFitnessDate == null
          ? null
          : _FitnessCaption(
              date: flightFitnessDate,
              blocking: flightFitnessBlocking,
            ),
      onTap: () => context.go('/profile'),
    );

    final approvalBanner = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.currencyWarning.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.currencyWarning),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.pending_actions, color: AppColors.currencyWarning),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'In attesa di approvazione. Alcune funzionalità saranno abilitate dopo la verifica del profilo.',
              softWrap: true,
            ),
          ),
        ],
      ),
    );

    final ptaBanner = InkWell(
      onTap: () => context.go('/pta'),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF8E44AD).withValues(alpha: 0.2),
              AppColors.surface,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF8E44AD)),
        ),
        child: Row(
          children: [
            const Icon(Icons.block, color: Color(0xFFCE93D8)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'CURRENCY SOSPESA — PTA attiva',
                    style: TextStyle(
                      color: Color(0xFFCE93D8),
                      fontWeight: FontWeight.bold,
                    ),
                    softWrap: true,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    unreadPtas.isNotEmpty
                        ? 'PTA: ${unreadPtas.map((p) => p.number).join(', ')} — Tocca per prendere visione'
                        : 'PTA: ${blockingPtas.map((p) => p.number).join(', ')} — Presa visione registrata, in attesa di chiusura',
                    style: const TextStyle(fontSize: 13),
                    softWrap: true,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Color(0xFFCE93D8)),
          ],
        ),
      ),
    );

    final Widget currencySection = currencyCards.isEmpty
        ? const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Nessuna currency operativa assegnata al tuo profilo.',
                textAlign: TextAlign.center,
                softWrap: true,
              ),
            ),
          )
        : _CompactGrid(currencyCards);

    final children = <Widget>[
      header,
      _PushPermissionBanner(userId: user.id),
      if (!user.isApproved) ...[const SizedBox(height: 12), approvalBanner],
      if (blockingPtas.isNotEmpty) ...[const SizedBox(height: 12), ptaBanner],
      const SizedBox(height: 24),
      Text('Currency', style: sectionStyle),
      const SizedBox(height: 12),
      currencySection,
      if (assignedHelicopters.isNotEmpty) ...[
        const SizedBox(height: 28),
        Text('Elicotteri', style: sectionStyle),
        const SizedBox(height: 12),
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.all(6),
          child: AvesLogoWidget(size: 32),
        ),
        title: const Text('AVES Tecnici'),
        actions: [
          IconButton(
            tooltip: 'Notifiche',
            onPressed: openNotifications,
            icon: Badge.count(
              isLabelVisible: auth.unreadNotifications > 0,
              count: auth.unreadNotifications,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          const AccountMenuButton(),
        ],
      ),
      floatingActionButton: RadialAddButton(
        onSelected: (tab) => context.go('/activities/add?tab=$tab'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: () => ref.read(authProvider).refreshUserData(),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      sliver: SliverList.list(children: children),
                    ),
                    // Gli elicotteri prendono tutta l'altezza che resta sopra i
                    // pulsanti in basso (96), su qualunque telefono.
                    if (assignedHelicopters.isNotEmpty)
                      SliverLayoutBuilder(
                        builder: (context, c) => SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                          sliver: SliverToBoxAdapter(
                            child: _HelicopterTiles(
                              helicopters: assignedHelicopters,
                              onTap: openHelicopter,
                              width: c.crossAxisExtent - 32,
                              height: c.viewportMainAxisExtent -
                                  c.precedingScrollExtent -
                                  96,
                            ),
                          ),
                        ),
                      )
                    else
                      const SliverToBoxAdapter(child: SizedBox(height: 96)),
                  ],
                ),
              ),
            ),
          ),
          // Timbro personale (MdQ P4-04) a sinistra, come la MAML a destra.
          if (user.timbri.isNotEmpty)
            Positioned(
              left: 16,
              bottom: 16,
              child: StampButton(stamps: user.timbri, fab: true),
            ),
          // ponytail: secondo FAB nel body, lo Scaffold ne ha uno solo (il "+").
          Positioned(
            right: 16,
            bottom: 16,
            child: MamlButton(
              userId: user.id,
              name: user.fullName,
              fab: true,
              onMissing: () => context.go('/profile'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Header compatto: riga profilo stile iOS (tutta tappabile), avatar con
/// anello colorato dallo stato peggiore, nome grande, TI/ETP, idoneità.
class _CompactHeader extends StatelessWidget {
  const _CompactHeader({
    required this.user,
    required this.ringColor,
    required this.badges,
    required this.caption,
    required this.onTap,
  });

  final UserProfile user;
  final Color? ringColor;
  final List<Widget> badges;
  final Widget? caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.surfaceVariant, AppColors.surface],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 12, 20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ringColor ?? Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                  child: UserAvatar(user: user, radius: 34),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.nome,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                height: 1.15,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          for (final badge in badges) ...[
                            const SizedBox(width: 8),
                            badge,
                          ],
                        ],
                      ),
                      if (caption != null) ...[
                        const SizedBox(height: 6),
                        caption!,
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textHint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Riga idoneità al volo sotto il nome: discreta se valida, rossa se scaduta.
class _FitnessCaption extends StatelessWidget {
  const _FitnessCaption({required this.date, required this.blocking});

  final DateTime date;
  final bool blocking;

  @override
  Widget build(BuildContext context) {
    final text = DateFormat('dd/MM/yyyy').format(date);
    return Row(
      children: [
        Icon(
          blocking ? Icons.warning_amber_rounded : Icons.verified_outlined,
          size: 15,
          color: blocking ? Colors.redAccent : AppColors.currencyValid,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            blocking
                ? 'Idoneità volo scaduta $text · SOSPESO'
                : 'Idoneità volo $text',
            style: TextStyle(
              color: blocking ? Colors.redAccent : AppColors.textSecondary,
              fontSize: 13,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Pillola accanto al nome nell'header compatto (TI, ETP).
class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Miniature degli elicotteri assegnati: ritaglio senza sfondo e nome.
/// Riempiono [height]: si sceglie il numero di colonne che dà l'immagine più
/// grande, l'ultima riga incompleta si allarga su tutta la larghezza.
class _HelicopterTiles extends StatelessWidget {
  const _HelicopterTiles({
    required this.helicopters,
    required this.onTap,
    required this.width,
    required this.height,
  });

  final List<HelicopterType> helicopters;
  final ValueChanged<HelicopterType> onTap;
  final double width;
  final double height;

  static const _gap = 12.0;
  // margini della foto nella tile a riempimento (il nome sta nei 18 in basso)
  static const _padH = 12.0, _padV = 24.0;

  @override
  Widget build(BuildContext context) {
    final sorted = [...helicopters]..sort((a, b) => a.code.compareTo(b.code));
    final n = sorted.length;
    var best = 0.0, cols = 1;
    for (var c = 1; c <= n; c++) {
      final r = (n / c).ceil();
      final byWidth = (width - _gap * (c - 1)) / c - _padH;
      final byHeight = ((height - _gap * (r - 1)) / r - _padV) * 1.6;
      final size = math.min(byWidth, byHeight);
      if (size > best) (best, cols) = (size, c);
    }
    // Troppi elicotteri o poco spazio: altezza naturale, la pagina scorre.
    if (best < 80) {
      final columns = math.max(3, width ~/ 150);
      final w = (width - _gap * (columns - 1)) / columns;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final heli in sorted) SizedBox(width: w, child: _tile(heli)),
        ],
      );
    }
    return SizedBox(
      height: height,
      child: Column(
        spacing: _gap,
        children: [
          for (var i = 0; i < n; i += cols)
            Expanded(
              child: Row(
                spacing: _gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final heli in sorted.skip(i).take(cols))
                    Expanded(child: _tile(heli, fill: true)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(HelicopterType heli, {bool fill = false}) {
    final image = helicopterImage(heli.code);
    final accent = catalogAccent(heli.code);
    final picture = image == null
        ? Icon(Icons.flight, color: accent, size: 32)
        : Image.asset(image, fit: BoxFit.contain);
    final name = Text(
      heli.name.isEmpty ? heli.code : heli.name,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        shadows: [Shadow(blurRadius: 4)],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [accent.withValues(alpha: 0.16), AppColors.surface],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: InkWell(
          onTap: () => onTap(heli),
          // A riempimento il nome sta sul bordo basso della foto (margine
          // vuoto del ritaglio): l'immagine prende quasi tutta la tile.
          child: fill
              ? Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
                        child: picture,
                      ),
                    ),
                    Positioned(left: 8, right: 8, bottom: 6, child: name),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                  child: Column(
                    children: [
                      AspectRatio(aspectRatio: 16 / 10, child: picture),
                      const SizedBox(height: 10),
                      name,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Scheda dell'elicottero: privilegi con GO/NO GO e qualifiche di volo.
class _HelicopterSheet extends StatelessWidget {
  const _HelicopterSheet({
    required this.helicopter,
    required this.privileges,
    required this.licenses,
    required this.maintenance,
    required this.perPrivilege,
    required this.flight,
  });

  final HelicopterType helicopter;
  final List<UserPrivilege> privileges;
  final List<String> licenses;
  final CurrencyStatus? maintenance;
  final Future<List<PrivilegeCurrencyStatus>> perPrivilege;
  final List<(String, String, CurrencyStatus?)> flight;

  @override
  Widget build(BuildContext context) {
    final image = helicopterImage(helicopter.code);
    final sorted = [...privileges]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    // PTA o seminario mancante/scaduto fermano tutti i privilegi: sono gli
    // unici NO GO generali senza data del seminario (currency_service).
    final general = maintenance;
    final blocked =
        general != null &&
            (general.isSuspended ||
                (general.isExpired && general.secondaryExpiryDate == null))
        ? general
        : null;
    final sectionStyle = Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);

    // Da PC (dialog): privilegi a sinistra, volo e licenze a destra.
    final wide = desktopWidth(context) != null;
    final privSection = <Widget>[
      if (sorted.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('Privilegi', style: sectionStyle),
        const SizedBox(height: 8),
        FutureBuilder<List<PrivilegeCurrencyStatus>>(
          future: perPrivilege,
          builder: (context, snap) {
            CurrencyStatus? statusFor(UserPrivilege p) {
              if (blocked != null) return blocked;
              for (final s in snap.data ?? const []) {
                if (s.privilegeTypeId == p.privilegeTypeId &&
                    s.licenseTypeId == p.licenseTypeId) {
                  return s.status;
                }
              }
              return null;
            }

            return _SheetGroup([
              for (final p in sorted)
                _SheetRow(
                  title: p.privilegeCode.isEmpty
                      ? p.label
                      : '${p.privilegeCode} · ${p.label}',
                  status: snap.hasData ? statusFor(p) : null,
                  loading: !snap.hasData,
                ),
            ]);
          },
        ),
      ],
    ];
    final others = <Widget>[
      if (flight.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('Qualifiche di volo', style: sectionStyle),
        const SizedBox(height: 8),
        _SheetGroup([
          for (final f in flight)
            _SheetRow(title: f.$1, subtitle: f.$2, status: f.$3),
        ]),
      ],
      if (licenses.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('Licenze', style: sectionStyle),
        const SizedBox(height: 8),
        _SheetGroup([
          for (final l in licenses) _SheetRow(title: l, showStatus: false),
        ]),
      ],
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: wide
            ? const EdgeInsets.all(24)
            : const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (image != null)
              SizedBox(
                height: 120,
                child: Image.asset(image, fit: BoxFit.contain),
              ),
            const SizedBox(height: 12),
            Text(
              helicopter.name.isEmpty ? helicopter.code : helicopter.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            if (!wide) ...[
              ...privSection,
              ...others,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: privSection,
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: others,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SheetGroup extends StatelessWidget {
  const _SheetGroup(this.rows);

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 16, color: AppColors.border),
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// Riga della scheda: pallino e GO/NO GO a destra.
class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.title,
    this.subtitle = '',
    this.status,
    this.loading = false,
    this.showStatus = true,
  });

  final String title;
  final String subtitle;
  final CurrencyStatus? status;
  final bool loading;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final go = s == null || !s.hasData
        ? 'N/D'
        : s.isExpired || s.isSuspended
        ? 'NO GO'
        : 'GO';
    final color = s?.color ?? AppColors.textHint;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          if (loading)
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (showStatus) ...[
            const SizedBox(width: 12),
            Icon(Icons.circle, size: 10, color: color),
            const SizedBox(width: 6),
            Text(
              go,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Griglia a colonne fisse con card della stessa altezza per riga.
class _CompactGrid extends StatelessWidget {
  const _CompactGrid(this.cards);

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = math.max(2, constraints.maxWidth ~/ 190);
        return Column(
          children: [
            for (var i = 0; i < cards.length; i += columns)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + columns; j++) ...[
                        if (j > i) const SizedBox(width: 12),
                        Expanded(
                          child: j < cards.length
                              ? cards[j]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CurrencyCard extends StatelessWidget {
  const _CurrencyCard({
    required this.title,
    required this.status,
    required this.subtitle,
    required this.expiry,
    required this.onTap,
    this.alert,
    this.alertColor = AppColors.currencyExpired,
  });

  final String title;
  final CurrencyStatus? status;
  final String subtitle;
  final DateTime? expiry;
  final VoidCallback onTap;

  /// Avviso su una card in regola (es. «TOB NO GO» con le ore T fatte).
  final String? alert;
  final Color alertColor;

  @override
  Widget build(BuildContext context) {
    final currentStatus =
        status ??
        const CurrencyStatus(
          status: CurrencyStatusEnum.noData,
          label: 'Nessun dato',
        );
    final goText = currentStatus.hasData
        ? (currentStatus.isExpired || currentStatus.isSuspended
              ? 'NO GO'
              : 'GO')
        : 'N/D';
    final date = expiry;
    final textTheme = Theme.of(context).textTheme;

    // Stile widget iOS/Fitness: nome in alto, stato grande con anello,
    // countdown e data. Anello = ore del semestre se c'è un minimo ore,
    // altrimenti tempo residuo tra ultima attività e scadenza.
    const secondary = TextStyle(color: AppColors.textSecondary, fontSize: 12);
    final color = currentStatus.color;
    final today = DateUtils.dateOnly(DateTime.now());
    final days = date == null ? null : _daysBetween(today, date);
    final hours = currentStatus.flightHours;
    final minHours = currentStatus.minFlightHours;
    final last = currentStatus.lastActivityDate;
    final progress = hours != null && minHours != null && minHours > 0
        ? hours / minHours
        : days != null && last != null
        ? days / math.max(1, _daysBetween(last, date!))
        : 0.0;
    final countdown = days == null
        ? ''
        : days > 0
        ? 'Scade tra $days gg'
        : days == 0
        ? 'Scade oggi'
        : 'Scaduta da ${-days} gg';
    // Anello grande con lo stato dentro (scelta utente 6/12, opzione B del
    // mock): nome e motivo in alto, countdown e data sotto, tutto centrato.
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color.lerp(AppColors.surface, color, 0.22)!,
              AppColors.surface,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: secondary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (alert != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: alertColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      alert!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                const Spacer(),
                const SizedBox(height: 10),
                SizedBox.square(
                  dimension: 104,
                  child: CustomPaint(
                    painter: _StatusRing(color, progress.clamp(0.0, 1.0)),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            goText,
                            style: TextStyle(
                              color: color,
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              height: 1,
                              shadows: [
                                Shadow(
                                  color: color.withValues(alpha: 0.6),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (date != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    countdown,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: days != null && days < 30
                          ? color
                          : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    DateFormat('d MMM yyyy', 'it').format(date),
                    style: secondary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Anello di avanzamento della card GO: traccia tenue e arco con sfumatura
/// dal colore schiarito al colore pieno.
class _StatusRing extends CustomPainter {
  _StatusRing(this.color, this.value);

  final Color color;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      r,
      0,
      2 * math.pi,
      false,
      p..color = color.withValues(alpha: 0.18),
    );
    if (value <= 0) return;
    // Colore opaco: con il shader l'alpha del colore farebbe da opacità.
    canvas.drawArc(
      r,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      p
        ..color = Colors.white
        ..shader = SweepGradient(
          colors: [Color.lerp(color, Colors.white, 0.35)!, color],
          transform: const GradientRotation(-math.pi / 2),
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_StatusRing old) =>
      old.color != color || old.value != value;
}

/// Giorni di calendario tra due date (UTC: niente sorprese da ora legale).
int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Invita a consentire le notifiche di sistema: il permesso va chiesto da un
/// tocco (iPhone e Chrome bloccano la richiesta automatica al login).
class _PushPermissionBanner extends StatefulWidget {
  const _PushPermissionBanner({required this.userId});

  final String userId;

  @override
  State<_PushPermissionBanner> createState() => _PushPermissionBannerState();
}

class _PushPermissionBannerState extends State<_PushPermissionBanner> {
  bool _hidden = false;
  bool _busy = false;

  Future<void> _enable() async {
    setState(() => _busy = true);
    await NotificationService().enablePush(widget.userId);
    if (!mounted) return;
    setState(() => _busy = false);
    final err = WebNotificationService.lastError;
    if (WebNotificationService.pushActive.value || err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            err == null ? 'Notifiche attivate' : 'Notifiche non attivate: $err',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: WebNotificationService.pushActive,
    builder: (context, active, _) => _banner(active),
  );

  Widget _banner(bool active) {
    final permission = WebNotificationService.permission;
    final install = WebNotificationService.needsHomeScreen;
    // Permesso già concesso (anche da un'altra app sulla stessa origine, es.
    // Squadrone) ma nessuna sottoscrizione qui: serve comunque un tocco.
    if (_hidden || active || (permission == 'unsupported' && !install)) {
      return const SizedBox.shrink();
    }
    final denied = permission == 'denied';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.accent),
        ),
        child: Row(
          children: [
            Icon(
              denied || install
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined,
              color: AppColors.accentGlow,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                install
                    ? "Per le notifiche su iPhone: Condividi → Aggiungi alla schermata Home, poi apri l'app da lì"
                    : denied
                    ? 'Notifiche bloccate: riattivale dalle impostazioni del sito nel browser'
                    : permission == 'granted'
                    ? 'Notifiche non ancora attive su questo dispositivo'
                    : 'Consenti le notifiche per ricevere gli avvisi di scadenza anche ad app chiusa',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            if (!denied && !install)
              _busy
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton(
                      onPressed: _enable,
                      child: Text(
                        permission == 'granted' ? 'Attiva' : 'Consenti',
                      ),
                    ),
            IconButton(
              tooltip: 'Nascondi',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _hidden = true),
            ),
          ],
        ),
      ),
    );
  }
}
