import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/app_navigation.dart';
import '../../features/vault/models/vault_item_model.dart';
import '../../features/vault/providers/vault_providers.dart';
import '../../features/vault/widgets/vault_item_detail_sheet.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'booking_providers.dart';
import 'booking_service.dart';
import 'trip_itinerary.dart';

/// Keyword hints mapping each Travel document slot to likely Vault items.
const _docVaultKeywords = <String, List<String>>{
  'passport': ['passport'],
  'visa': ['visa', 'e-visa', 'evisa', 'schengen', 'eta'],
  'id_proof': ['aadhaar', 'aadhar', 'pan', 'voter', 'national id', 'id proof', 'id card'],
  'driving_licence': ['driving', 'licence', 'license', 'dl'],
  'idp': ['idp', 'international driving', 'international permit'],
  'intl_insurance': ['insurance', 'policy', 'mediclaim', 'travel cover'],
  'insurance': ['insurance', 'policy', 'mediclaim', 'travel cover'],
  'vaccination': ['vaccin', 'covid', 'yellow fever', 'health cert', 'immuniz'],
  'forex_esim': ['forex', 'esim', 'e-sim', 'roaming', 'currency', 'niyo', 'intl card'],
  'permits': ['permit', 'ilp', 'inner line', 'trek pass', 'entry pass'],
};

/// Returns Vault items that likely belong to a Travel document slot.
/// Matches ONLY on non-secret `title` and `category` so locked Vault fields
/// are never read or leaked.
List<VaultItem> matchingVaultItems(
  TripDocItem doc,
  List<VaultItem> allItems,
) {
  final docEligible = allItems.where(
    (item) =>
        item.category == VaultCategory.idDoc ||
        item.category == VaultCategory.document ||
        item.category == VaultCategory.card ||
        item.category == VaultCategory.note,
  );
  final kws =
      _docVaultKeywords[doc.key] ??
      doc.title
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3)
          .toList();
  if (kws.isEmpty) return const [];

  return [
    for (final item in docEligible)
      if (_titleMatchesAny(item.title, kws)) item,
  ];
}

bool _titleMatchesAny(String title, List<String> keywords) {
  final lower = title.toLowerCase();
  final tokens = lower
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .toSet();
  for (final kw in keywords) {
    if (kw.length <= 2) {
      if (tokens.contains(kw)) return true;
    } else if (lower.contains(kw)) {
      return true;
    }
  }
  return false;
}

/// Attempts to parse an expiry date from a decrypted Vault Passport item's
/// `fields` map (e.g. `expiry`, `expiryDate`, `validUntil`, `date_of_expiry`).
DateTime? extractPassportExpiryFromVault(VaultItem item) {
  for (final entry in item.fields.entries) {
    final k = entry.key.toLowerCase();
    if (!(k.contains('expir') || k.contains('valid') || k == 'doe')) continue;
    final raw = '${entry.value}'.trim();
    if (raw.isEmpty) continue;
    final parsed = _parseFlexibleDate(raw);
    if (parsed != null) return parsed;
  }
  return null;
}

DateTime? _parseFlexibleDate(String raw) {
  final iso = DateTime.tryParse(raw);
  if (iso != null) return DateTime(iso.year, iso.month, iso.day);
  // DD/MM/YYYY or DD-MM-YYYY
  final m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(raw);
  if (m != null) {
    final d = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final y = int.tryParse(m.group(3)!);
    if (d != null && mo != null && y != null && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
      return DateTime(y, mo, d);
    }
  }
  return null;
}

/// Ensures Vault access before reading decrypted Vault fields/files or opening
/// `VaultItemDetailSheet`. Uses device biometrics when Vault has a PIN.
Future<bool> ensureVaultAccess(BuildContext context, WidgetRef ref) async {
  if (ref.read(vaultSessionUnlockedProvider)) return true;
  final security = ref.read(vaultSecurityServiceProvider);
  final hasPin = await security.hasMasterPin();
  if (!hasPin) {
    ref.read(vaultSessionUnlockedProvider.notifier).unlock();
    return true;
  }
  final ok = await security.authenticateBiometrics(
    reason: 'Unlock Vault to use your saved trip document',
  );
  if (ok) {
    ref.read(vaultSessionUnlockedProvider.notifier).unlock();
    return true;
  }
  if (context.mounted) {
    AscentSnackBar.show(
      context,
      message: 'Unlock Vault with your PIN to access saved items.',
      actionLabel: 'Open Vault',
      onAction: () => context.open('/vault'),
    );
  }
  return false;
}

/// Opens a Vault item linked to a Travel document slot securely.
Future<void> openLinkedVaultItem(
  BuildContext context,
  WidgetRef ref,
  int vaultItemId,
) async {
  final ok = await ensureVaultAccess(context, ref);
  if (!ok || !context.mounted) return;
  final item = await ref.read(vaultStorageServiceProvider).getItemById(vaultItemId);
  if (!context.mounted) return;
  if (item == null) {
    AscentSnackBar.show(context, message: 'That item is no longer in Vault.');
    return;
  }
  await VaultItemDetailSheet.show(context, item);
}

/// Lets the user pick a Vault document (auto-matched items floated first!) and:
/// 1. Links its `id` to [doc.key] in `TripItinerary.vaultDocLinks`.
/// 2. Copies any attached PDF/photo scans offline into `BookingFileTable` so
///    they open offline at the airport via `PDF ›` (SHA-256 deduplicated).
/// 3. For `passport`, auto-fills `passportExpiry` if present in Vault fields!
Future<bool> pickAndLinkFromVault({
  required BuildContext context,
  required WidgetRef ref,
  required String tripId,
  required TripDocItem doc,
}) async {
  final all = await ref.read(vaultStorageServiceProvider).getAllItems();
  if (!context.mounted) return false;
  if (all.isEmpty) {
    AscentSnackBar.show(
      context,
      message: 'Nothing saved in Vault yet.',
      actionLabel: 'Open Vault',
      onAction: () => context.open('/vault'),
    );
    return false;
  }

  final ok = await ensureVaultAccess(context, ref);
  if (!ok || !context.mounted) return false;

  final suggested = matchingVaultItems(doc, all);
  final suggestedIds = {for (final i in suggested) ?i.id};
  final others = all.where((i) => !suggestedIds.contains(i.id)).toList();
  final ordered = [...suggested, ...others];

  final chosenId = await showAscentActionMenu<int>(
    context: context,
    title: 'Pick ${doc.title} from Vault',
    actions: [
      for (final item in ordered)
        if (item.id != null)
          AscentAction(
            item.id!,
            suggestedIds.contains(item.id)
                ? '${item.title} · Recommended'
                : item.title,
            item.category == VaultCategory.card
                ? AppIcons.creditCard
                : AppIcons.badge,
          ),
    ],
  );
  if (chosenId == null || !context.mounted) return false;

  final chosen = ordered.where((i) => i.id == chosenId).firstOrNull;
  if (chosen == null) return false;

  final notifier = ref.read(tripItineraryProvider(tripId).notifier);
  await notifier.linkVaultDoc(doc.key, chosenId);

  // Copy any real scan files offline into the trip folder (deduplicated).
  final ticketFiles = <TicketFile>[];
  for (final path in chosen.mediaPaths) {
    try {
      final f = File(path);
      if (await f.exists()) {
        final len = await f.length();
        if (len > 0 && len <= 12 * 1024 * 1024) {
          ticketFiles.add(TicketFile(p.basename(path), await f.readAsBytes()));
        }
      }
    } catch (_) {
      // Keep Vault link even if a media path is missing.
    }
  }
  if (ticketFiles.isNotEmpty) {
    await ref
        .read(bookingServiceProvider)
        .attachTripDocument(
          tripId: tripId,
          docKey: doc.key,
          title: doc.title,
          files: ticketFiles,
        );
    ref.invalidate(tripBookingsProvider(tripId));
  }

  // Bonus: auto-fill Passport expiry date from Vault if found!
  if (doc.key == 'passport') {
    final exp = extractPassportExpiryFromVault(chosen);
    if (exp != null) {
      await notifier.setPassportExpiry(exp);
    }
  }

  if (context.mounted) {
    AscentSnackBar.show(
      context,
      message: ticketFiles.isNotEmpty
          ? '${doc.title} linked & copied offline from Vault.'
          : '${doc.title} linked from Vault.',
    );
  }
  return true;
}
