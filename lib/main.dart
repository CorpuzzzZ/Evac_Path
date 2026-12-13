import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'config/built_in_accounts.dart';
import 'logic/health_view.dart';
import 'models/auth_models.dart';
import 'screens/live_screen.dart';
import 'screens/login_screen.dart';
import 'screens/sensors_screen.dart';
import 'services/evac_source.dart';
import 'state/auth_store.dart';
import 'state/maintenance.dart';
import 'state/alarm.dart';
import 'theme.dart';
import 'widgets/account_dialogs.dart';
import 'widgets/alarm_bar.dart';
import 'widgets/common.dart';
import 'widgets/maintenance_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = AuthStore(defaultAccounts: builtInAccounts); // test accounts, see config/built_in_accounts.dart
  final source = EvacSource();
  final maintenance = MaintenanceStore();
  await Future.wait([auth.init(), source.init(), maintenance.init()]);
  maintenance.attach(source);
  final alarm = AlarmController(source)..enabled = auth.isSignedIn;
  runApp(EvacPathApp(auth: auth, source: source, alarm: alarm, maintenance: maintenance));
}

class EvacPathApp extends StatefulWidget {
  final AuthStore auth;
  final EvacSource source;
  final AlarmController alarm;
  final MaintenanceStore maintenance;

  const EvacPathApp({
    super.key,
    required this.auth,
    required this.source,
    required this.alarm,
    required this.maintenance,
  });

  @override
  State<EvacPathApp> createState() => _EvacPathAppState();
}

class _EvacPathAppState extends State<EvacPathApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.auth.addListener(_onAuthChanged);
    widget.source.addListener(_onSourceChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_onAuthChanged);
    widget.source.removeListener(_onSourceChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    widget.alarm.enabled = widget.auth.isSignedIn;
    if (!widget.auth.isSignedIn) {
      // Clear any pushed sub-routes (e.g. maintenance or dialogs) on logout/expiry.
      _navigatorKey.currentState?.popUntil((r) => r.isFirst);
    }
  }

  void _onSourceChanged() {
    // If session expired while an active hazard was displayed, enforce once clear.
    if (!widget.source.status.haz) {
      widget.auth.enforceExpiry(holdForActiveEvacuation: false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.auth.enforceExpiry(holdForActiveEvacuation: widget.source.status.haz);
    }
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _AuthGate(
        auth: widget.auth,
        source: widget.source,
        requestedRoute: AppRoute.fromPath(settings.name),
        routeArgs: settings.arguments,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: widget.auth,
      source: widget.source,
      alarm: widget.alarm,
      maintenance: widget.maintenance,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'EvacPath',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        onGenerateRoute: _onGenerateRoute,
        onUnknownRoute: _onGenerateRoute,
      ),
    );
  }
}

/// Enforces authentication and role permissions on every route.
class _AuthGate extends StatelessWidget {
  final AuthStore auth;
  final EvacSource source;
  final AppRoute? requestedRoute;
  final Object? routeArgs;

  const _AuthGate({required this.auth, required this.source, required this.requestedRoute, required this.routeArgs});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        if (auth.status == AuthStatus.loading) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        // No "Set up accounts" page: the built-in accounts always exist (see AuthStore.init).
        if (!auth.isSignedIn) {
          return LoginScreen(auth: auth);
        }

        final route = requestedRoute;
        if (route == null || !auth.canAccessRoute(route)) {
          return const HomeShell();
        }
        if (route == AppRoute.maintenanceHistory) {
          return const MaintenanceHistoryScreen();
        }
        if (route == AppRoute.maintenance && routeArgs is String) {
          return MaintenanceScreen(activityId: routeArgs! as String);
        }
        final initialTab = switch (auth.role!) {
          UserRole.admin => route == AppRoute.sensors ? 1 : 0,
          UserRole.staff => 0, // Staff: Live Map only
        };
        return HomeShell(initialTab: initialTab);
      },
    );
  }
}

enum _AccountMenuAction { settings, changePassword, resetStaffPassword, logout }

class HomeShell extends StatefulWidget {
  final int initialTab;
  const HomeShell({super.key, this.initialTab = 0});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _tab = widget.initialTab;
  String? _selectedSensor;
  bool _wasHaz = false;
  bool _alertOpen = false;
  AppScope? _scope;
  final _bodyKey = GlobalKey();

  static const _adminDest = [
    (Icons.map_outlined, Icons.map_rounded, 'Live Map'),
    (Icons.sensors_outlined, Icons.sensors_rounded, 'Sensors'),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    if (!identical(_scope, s)) {
      _scope?.source.removeListener(_onStatus);
      _scope = s;
      _wasHaz = s.source.status.haz;
      s.source.addListener(_onStatus);
    }
  }

  @override
  void dispose() {
    _scope?.source.removeListener(_onStatus);
    super.dispose();
  }

  // A new hazard switches to Live Map and shows a full-screen alert.
  void _onStatus() {
    if (!mounted) return;
    final st = _scope!.source.status;
    if (st.haz && !_wasHaz && !_alertOpen) {
      _alertOpen = true;
      // Close account/settings/maintenance overlays: evacuation comes first.
      Navigator.of(context).popUntil((r) => r.isFirst);
      setState(() => _tab = 0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAlarm());
    }
    _wasHaz = st.haz;
  }

  Future<void> _showAlarm() async {
    if (!mounted) {
      _alertOpen = false;
      return;
    }
    final st = _scope!.source.status;
    await showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      pageBuilder: (ctx, a, b) => SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Material(
                color: EvacColors.danger,
                borderRadius: BorderRadius.circular(24),
                child: SingleChildScrollView(
                  // large text sizes: the alarm scrolls instead of cutting off the button
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 72),
                      const SizedBox(height: 8),
                      const Text(
                        'EVACUATE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final m in st.messages())
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $m', style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
                        ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: EvacColors.danger,
                        ),
                        onPressed: () {
                          _scope?.alarm.silence();
                          Navigator.of(ctx).pop();
                        },
                        icon: const Icon(Icons.volume_off_rounded),
                        label: const Text('Silence alarm'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white),
                        ),
                        onPressed: () {
                          _scope?.alarm.enableSound(); // a tap lets the browser play the alarm
                          Navigator.of(ctx).pop();
                        },
                        icon: const Icon(Icons.map_rounded),
                        label: const Text('View live map'),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Follow the green LED arrows to the nearest open exit.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _alertOpen = false;
  }

  Future<void> _onAccountMenuSelected(_AccountMenuAction action, AppScope scope) async {
    switch (action) {
      case _AccountMenuAction.settings:
        await showAdminSettingsDialog(context, scope.source);
      case _AccountMenuAction.changePassword:
        await showChangePasswordDialog(context, scope.auth);
      case _AccountMenuAction.resetStaffPassword:
        await showResetStaffPasswordDialog(context, scope.auth);
      case _AccountMenuAction.logout:
        await scope.auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.auth,
      builder: (context, _) {
        final session = scope.auth.session;
        if (session == null || !scope.auth.isSignedIn) {
          return LoginScreen(auth: scope.auth);
        }
        final isAdmin = session.role == UserRole.admin;
        final dest = isAdmin ? _adminDest : const <(IconData, IconData, String)>[];
        final pages = isAdmin
            ? <Widget>[
                LiveScreen(
                  onOpenSensors: (id) => setState(() {
                    _selectedSensor = id;
                    _tab = 1;
                  }),
                ),
                SensorsScreen(initialSelectedId: _selectedSensor),
              ]
            : const <Widget>[LiveScreen()]; // Staff: Live Map only
        final activeTab = _tab.clamp(0, pages.length - 1);
        final wide = MediaQuery.sizeOf(context).width >= 980;
        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, // the alarm bar spans the full width
          children: [
            AlarmBar(alarm: scope.alarm),
            Expanded(
              child: KeyedSubtree(
                key: _bodyKey,
                child: IndexedStack(index: activeTab, children: pages),
              ),
            ),
          ],
        );
        final showNav = dest.length > 1;

        Widget tabIcon(int index, IconData iconData, {bool selected = false}) {
          if (!isAdmin || index != 1) return Icon(iconData);
          return ListenableBuilder(
            listenable: scope.source,
            builder: (context, _) {
              final count = HealthView(scope.source.health).attentionCount;
              return Semantics(
                label: count > 0 ? 'Sensors, $count need${count == 1 ? 's' : ''} attention' : 'Sensors',
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(iconData),
                    if (count > 0)
                      Positioned(
                        right: -10,
                        top: -6,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 18),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: EvacColors.danger, borderRadius: BorderRadius.circular(10)),
                          child: Text(
                            '$count',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        }

        final appBar = AppBar(
          titleSpacing: 16,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Row(
            children: [
              Icon(Icons.exit_to_app_rounded, color: EvacColors.red, size: 28),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'EvacPath',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22),
                ),
              ),
            ],
          ),
          actions: [
            ListenableBuilder(
              listenable: scope.source,
              builder: (context, _) => ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.42),
                child: ConnectionPill(source: scope.source, compact: true),
              ),
            ),
            ...[
              const SizedBox(width: 4),
              PopupMenuButton<_AccountMenuAction>(
                tooltip: 'Account menu',
                icon: const Icon(Icons.account_circle_rounded, color: EvacColors.ink),
                onSelected: (a) => _onAccountMenuSelected(a, scope),
                itemBuilder: (context) => [
                  PopupMenuItem<_AccountMenuAction>(
                    enabled: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          session.username,
                          style: const TextStyle(color: EvacColors.ink, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Role: ${session.role.label}',
                          style: TextStyle(color: EvacColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  if (isAdmin)
                    const PopupMenuItem(
                      value: _AccountMenuAction.settings,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.settings_input_antenna_rounded),
                        title: Text('ESP32 connection'),
                      ),
                    ),
                  const PopupMenuItem(
                    value: _AccountMenuAction.changePassword,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.key_rounded),
                      title: Text('Change password'),
                    ),
                  ),
                  if (isAdmin)
                    const PopupMenuItem(
                      value: _AccountMenuAction.resetStaffPassword,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.lock_reset_rounded),
                        title: Text('Reset Staff password'),
                      ),
                    ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: _AccountMenuAction.logout,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.logout_rounded, color: EvacColors.redDeep),
                      title: Text(
                        'Log out',
                        style: TextStyle(color: EvacColors.redDeep, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(width: 8),
          ],
        );

        return Scaffold(
          appBar: appBar,
          body: wide && showNav
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: activeTab,
                      onDestinationSelected: (i) => setState(() => _tab = i),
                      labelType: NavigationRailLabelType.all,
                      backgroundColor: Colors.white,
                      destinations: [
                        for (var i = 0; i < dest.length; i++)
                          NavigationRailDestination(
                            icon: tabIcon(i, dest[i].$1),
                            selectedIcon: tabIcon(i, dest[i].$2, selected: true),
                            label: Text(dest[i].$3),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide || !showNav
              ? null
              : NavigationBar(
                  selectedIndex: activeTab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  backgroundColor: Colors.white,
                  destinations: [
                    for (var i = 0; i < dest.length; i++)
                      NavigationDestination(
                        icon: tabIcon(i, dest[i].$1),
                        selectedIcon: tabIcon(i, dest[i].$2, selected: true),
                        label: dest[i].$3,
                      ),
                  ],
                ),
        );
      },
    );
  }
}
