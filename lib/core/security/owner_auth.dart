import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../features/vault/providers/vault_providers.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import 'app_lock_provider.dart';

/// Verifies the device owner before sensitive security or destructive actions
/// (disabling App Lock, changing PIN, exporting/restoring full backups, or
/// wiping all app data).
///
/// - If no Master PIN has been configured yet, returns `true` (nothing to gate).
/// - Tries device biometrics first when enabled and available.
/// - Always falls back to a Master PIN prompt (never silently bypasses).
Future<bool> verifyOwnerAuth(
  BuildContext context,
  WidgetRef ref, {
  required String reason,
}) async {
  final security = ref.read(vaultSecurityServiceProvider);
  final hasPin = await security.hasMasterPin();
  if (!hasPin) return true;

  final lockState = ref.read(appLockProvider);
  if (lockState.biometricsEnabled) {
    try {
      if (await security.canAuthenticateWithBiometrics()) {
        final ok = await security.authenticateBiometrics(reason: reason);
        if (ok) return true;
      }
    } catch (_) {}
  }

  if (!context.mounted) return false;
  final pinCtrl = TextEditingController();
  String? errorText;
  try {
    final verified = await showAscentFrostedDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final t = ctx.tokens;
          return AscentDialog(
            icon: AppIcons.lockOutline,
            title: 'Verify it’s you',
            contentWidget: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  reason,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                AppTextField(
                  key: const ValueKey('owner_auth_pin_input'),
                  controller: pinCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  hintText: 'Enter your 4-digit PIN',
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorText!,
                    style: AscentTextStyles.meta.copyWith(color: t.danger),
                  ),
                ],
              ],
            ),
            actions: [
              AscentButton.secondary(
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.pop(dialogCtx, false),
              ),
              AscentButton.primary(
                key: const ValueKey('owner_auth_verify_btn'),
                label: 'Verify',
                compact: true,
                onPressed: () async {
                  final pin = pinCtrl.text.trim();
                  if (pin.length != 4 || int.tryParse(pin) == null) {
                    setDialogState(() => errorText = 'Enter your 4-digit PIN.');
                    return;
                  }
                  final ok = await security.verifyPin(pin);
                  if (!ok) {
                    setDialogState(
                      () => errorText = 'Incorrect PIN. Please try again.',
                    );
                    return;
                  }
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
                },
              ),
            ],
          );
        },
      ),
    );
    return verified == true;
  } finally {
    pinCtrl.dispose();
  }
}
