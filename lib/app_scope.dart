import 'package:flutter/widgets.dart';

import 'services/evac_source.dart';
import 'state/auth_store.dart';
import 'state/maintenance.dart';
import 'state/alarm.dart';

/// Gives every screen access to auth, live data, the alarm, and maintenance.
class AppScope extends InheritedWidget {
  final AuthStore auth;
  final EvacSource source;
  final AlarmController alarm;
  final MaintenanceStore maintenance;

  const AppScope({
    super.key,
    required this.auth,
    required this.source,
    required this.alarm,
    required this.maintenance,
    required super.child,
  });

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth ||
      source != oldWidget.source ||
      alarm != oldWidget.alarm ||
      maintenance != oldWidget.maintenance;
}
