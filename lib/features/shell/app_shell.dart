import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/measurement_models.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/floating_dock.dart';
import '../body/body_screen.dart';
import '../capture/quick_capture_screen.dart';
import '../journal/journal_screen.dart';
import '../profile/profile_screen.dart';
import '../supplements/supplements_screen.dart';

/// Root 4-tab shell with dynamic pastel ambient wash and translucent FloatingDock.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  AppTab _currentTab = AppTab.journal;
  MeasurementKind _activeBodyKind = MeasurementKind.weight;

  AmbientWash get _activeWash => switch (_currentTab) {
    AppTab.journal => AmbientWash.green,
    AppTab.supplements => AmbientWash.yellow,
    AppTab.body => _activeBodyKind.wash,
    AppTab.profile => AmbientWash.lavender,
  };

  Future<void> _openQuickCapture() async {
    final logged = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => const QuickCaptureScreen(),
      ),
    );
    if (logged == true && mounted) setState(() => _currentTab = AppTab.journal);
  }

  @override
  Widget build(BuildContext context) {
    return AmbientScaffold(
      wash: _activeWash,
      safeBottom: false,
      bottomOverlay: FloatingDock(
        currentTab: _currentTab,
        onTabSelected: (tab) => setState(() => _currentTab = tab),
        onCapturePressed: _openQuickCapture,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: IndexedStack(
            index: _currentTab.index,
            children: [
              JournalScreen(
                onOpenSupplements: () =>
                    setState(() => _currentTab = AppTab.supplements),
                onOpenBody: () => setState(() => _currentTab = AppTab.body),
                onOpenCapture: _openQuickCapture,
              ),
              const SupplementsScreen(),
              BodyScreen(
                selectedKind: _activeBodyKind,
                onKindChanged: (kind) => setState(() => _activeBodyKind = kind),
              ),
              const ProfileScreen(),
            ],
          ),
        ),
      ),
    );
  }
}
