import 'dart:io';

import 'package:path/path.dart' as p;

import 'trip_purpose.dart';

/// Allowed offline document formats for Ascent Travel Vault.
const kSupportedDocExtensions = <String>{
  '.pdf',
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
};

/// 25 MB safety limit so offline backups stay fast and predictable.
const kMaxDocBytes = 25 * 1024 * 1024;

/// Validation result before storing any Travel document offline.
class DocValidationResult {
  const DocValidationResult({
    required this.ok,
    this.error,
    this.warning,
    this.extension = '',
    this.sizeBytes = 0,
  });

  const DocValidationResult.valid({
    this.warning,
    this.extension = '',
    this.sizeBytes = 0,
  }) : ok = true,
       error = null;

  const DocValidationResult.invalid(String message)
    : ok = false,
      error = message,
      warning = null,
      extension = '',
      sizeBytes = 0;

  final bool ok;
  final String? error;
  final String? warning;
  final String extension;
  final int sizeBytes;
}

/// Pure file-path / metadata validation (easy to unit-test with no disk I/O).
DocValidationResult validateDocFile({
  required String fileName,
  required int sizeBytes,
}) {
  final ext = p.extension(fileName).trim().toLowerCase();
  if (!kSupportedDocExtensions.contains(ext)) {
    return DocValidationResult.invalid(
      ext.isEmpty
          ? 'Unsupported file type. Pick a PDF or image (JPG, PNG, WebP).'
          : 'Cannot use "$ext" files. Pick a PDF, JPG, PNG, or WebP.',
    );
  }
  if (sizeBytes <= 0) {
    return const DocValidationResult.invalid(
      'This file appears empty or unreadable. Try another copy.',
    );
  }
  if (sizeBytes > kMaxDocBytes) {
    final mb = (sizeBytes / (1024 * 1024)).toStringAsFixed(1);
    return DocValidationResult.invalid(
      'File is $mb MB (max 25 MB). Compress or pick a smaller copy.',
    );
  }
  return DocValidationResult.valid(extension: ext, sizeBytes: sizeBytes);
}

/// Validates a real local file path before importing into private storage.
Future<DocValidationResult> validateLocalDocPath(String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) {
      return const DocValidationResult.invalid(
        'File could not be found on this phone.',
      );
    }
    final size = await file.length();
    return validateDocFile(fileName: path, sizeBytes: size);
  } catch (_) {
    return const DocValidationResult.invalid(
      'Could not read this file. Try picking it again.',
    );
  }
}

/// Expiry health for any Travel document (Passport applies the 6-month rule).
enum DocExpiryHealth { unknown, valid, expiringSoon, expired }

DocExpiryHealth checkDocExpiry({
  required String docKey,
  required DateTime? expiry,
  required DateTime refDate,
}) {
  if (expiry == null) return DocExpiryHealth.unknown;
  final e = DateTime(expiry.year, expiry.month, expiry.day);
  final r = DateTime(refDate.year, refDate.month, refDate.day);
  if (e.isBefore(r)) return DocExpiryHealth.expired;
  if (docKey == 'passport') {
    final sixMonths = DateTime(r.year, r.month + 6, r.day);
    if (e.isBefore(sixMonths)) return DocExpiryHealth.expiringSoon;
  } else {
    final thirtyDays = r.add(const Duration(days: 30));
    if (e.isBefore(thirtyDays)) return DocExpiryHealth.expiringSoon;
  }
  return DocExpiryHealth.valid;
}

/// Government IDs & sensitive travel credentials that auto-lock by default
/// (Arun's approved default: non-sensitive files like Wedding invite stay quick
/// to open unless manually locked).
const kAutoLockedGovIdKeys = <String>{
  'id_proof',
  'aadhaar',
  'pan',
  'driving_licence',
  'passport',
  'visa',
  'idp',
};

bool isGovernmentIdSlot(String docKey) {
  final k = docKey.trim().toLowerCase();
  return kAutoLockedGovIdKeys.contains(k) ||
      k.contains('aadhaar') ||
      k.contains('aadhar') ||
      k.contains('passport') ||
      k.contains('visa') ||
      k.contains('licence') ||
      k.contains('license') ||
      k == 'pan';
}

/// Masks sensitive reference numbers cleanly (`•••• 4821`).
String maskReference(String? raw, {bool revealed = false}) {
  final clean = (raw ?? '').trim();
  if (clean.isEmpty) return '';
  if (revealed) return clean;
  final compact = clean.replaceAll(RegExp(r'\s+'), '');
  if (compact.length <= 4) return '••••';
  return '•••• ${compact.substring(compact.length - 4)}';
}

/// Human-friendly file size label (`340 KB`, `1.8 MB`).
String formatFileSize(int bytes) {
  if (bytes <= 0) return '–';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Safe label for a document slot's expiry warning (zero sensitive data).
String? docExpiryMessage(String docKey, DocExpiryHealth health) =>
    switch (health) {
      DocExpiryHealth.expired => 'Expired — update before travelling',
      DocExpiryHealth.expiringSoon =>
        docKey == 'passport'
            ? 'Under 6 months validity — verify entry rules'
            : 'Expiring within 30 days',
      DocExpiryHealth.valid || DocExpiryHealth.unknown => null,
    };

/// Human check for whether a slot is effectively locked under default policy.
bool isSlotEffectivelyLocked({
  required StructuredDocSlot slot,
  required Set<String> lockedDocKeys,
  required Set<String> lockedDocSections,
  required Set<String> unlockedDocOverrides,
  required bool metaSensitive,
}) {
  if (unlockedDocOverrides.contains(slot.key)) return false;
  if (lockedDocKeys.contains(slot.key) || metaSensitive) return true;
  if (lockedDocSections.contains(slot.section.name)) return true;
  return isGovernmentIdSlot(slot.key);
}
