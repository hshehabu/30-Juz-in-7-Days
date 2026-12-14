import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_update/in_app_update.dart';

/// Where a Play update stands, as the Today page shows it.
enum UpdateStage { none, available, downloading, ready }

/// Offers a new version from Google Play inside the app: it downloads while
/// the reader carries on, then one tap restarts into it. Works only when the
/// app was installed from Play; anywhere else it stays quietly out of sight.
class AppUpdateNotifier extends StateNotifier<UpdateStage> {
  AppUpdateNotifier() : super(UpdateStage.none);

  bool _checked = false;

  /// Asks Play once per launch.
  Future<void> check() async {
    if (_checked || kIsWeb || !Platform.isAndroid) return;
    _checked = true;
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (!mounted) return;
      if (info.installStatus == InstallStatus.downloaded) {
        state = UpdateStage.ready;
      } else if (info.updateAvailability == UpdateAvailability.updateAvailable &&
          info.flexibleUpdateAllowed) {
        state = UpdateStage.available;
      }
    } catch (_) {
      // Not installed from Play, or no Play services: nothing to offer.
    }
  }

  /// Downloads in the background; Play asks the reader to confirm first.
  Future<void> download() async {
    state = UpdateStage.downloading;
    try {
      final result = await InAppUpdate.startFlexibleUpdate();
      if (!mounted) return;
      state = result == AppUpdateResult.success ? UpdateStage.ready : UpdateStage.available;
    } catch (_) {
      if (mounted) state = UpdateStage.available;
    }
  }

  /// Installs the downloaded version; the app restarts into it.
  Future<void> install() async {
    try {
      await InAppUpdate.completeFlexibleUpdate();
    } catch (_) {
      if (mounted) state = UpdateStage.available;
    }
  }

  /// Hidden until the next launch.
  void dismiss() => state = UpdateStage.none;
}

final appUpdateProvider =
    StateNotifierProvider<AppUpdateNotifier, UpdateStage>((ref) => AppUpdateNotifier());
