import 'package:intl/intl.dart';

import '../board/thought_lines.dart';
import 'thought_checklist_helper.dart';

/// Live tally for a checklist / market list card.
class MarketSummary {
  const MarketSummary({
    required this.openCount,
    required this.boughtCount,
    required this.totalPrice,
    required this.boughtPrice,
    required this.hasPrices,
  });

  final int openCount;
  final int boughtCount;
  final double totalPrice;
  final double boughtPrice;
  final bool hasPrices;

  int get totalCount => openCount + boughtCount;
}

/// Pure helpers for storing & reading inline `₹` prices right inside Mindspace
/// checklist lines (zero database migration needed).
///
/// Supported formats (never confuses bare quantities like `Rice 2kg` or `Eggs 12`):
/// - `Tomatoes · ₹60`
/// - `Milk - ₹55.50`
/// - `Onions ₹40`
/// - `₹120 Rice 2kg`
/// - `Bread Rs. 45` / `Apples rs 180`
class MarketPriceHelper {
  MarketPriceHelper._();

  static final RegExp _trailingPrice = RegExp(
    r'(?:\s*[·•\-–—|]\s*|\s+)(?:₹|rs\.?|inr)\s*([\d,]+(?:\.\d{1,2})?)\s*$',
    caseSensitive: false,
  );

  static final RegExp _leadingPrice = RegExp(
    r'^\s*(?:₹|rs\.?|inr)\s*([\d,]+(?:\.\d{1,2})?)(?:\s*[·•\-–—|]\s*|\s+)(.+)$',
    caseSensitive: false,
  );

  static final RegExp _checkboxPrefix = RegExp(
    r'^(\s*(?:(?:[-*•]|-->|->|→|\d{1,3}[.\)])?\s*\[[ xX]\]|☑|✓|☐)\s+)(.*)$',
  );

  static final RegExp _bulletPrefix = RegExp(
    r'^(\s*(?:[-*•]|-->|->|→|\d{1,3}[.\)])\s+)(.*)$',
  );

  static final NumberFormat _wholeInr = NumberFormat('#,##,##0', 'en_IN');
  static final NumberFormat _fracInr = NumberFormat('#,##,##0.00', 'en_IN');

  /// Extracts a rupee amount from a checklist item's text, or `null` if absent.
  static double? parsePrice(String itemText) {
    final trimmed = itemText.trim();
    if (trimmed.isEmpty) return null;

    final trailing = _trailingPrice.firstMatch(trimmed);
    if (trailing != null) {
      return _parseNumber(trailing.group(1));
    }

    final leading = _leadingPrice.firstMatch(trimmed);
    if (leading != null) {
      return _parseNumber(leading.group(1));
    }

    return null;
  }

  static double? _parseNumber(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.replaceAll(',', '');
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0) return null;
    return value;
  }

  /// Removes any inline `₹` price token so the label and price pill stay clean.
  static String stripPrice(String itemText) {
    final trimmed = itemText.trim();
    if (trimmed.isEmpty) return trimmed;

    final trailing = _trailingPrice.firstMatch(trimmed);
    if (trailing != null) {
      final clean = trimmed.substring(0, trailing.start).trim();
      return clean.isEmpty ? trimmed : clean;
    }

    final leading = _leadingPrice.firstMatch(trimmed);
    if (leading != null) {
      final clean = (leading.group(2) ?? '').trim();
      return clean.isEmpty ? trimmed : clean;
    }

    return trimmed;
  }

  /// Formats an amount cleanly as `₹60`, `₹1,250`, or `₹55.50`.
  static String formatRupees(double amount) {
    final rounded = amount.roundToDouble();
    if ((amount - rounded).abs() < 0.005) {
      return '₹${_wholeInr.format(rounded.toInt())}';
    }
    return '₹${_fracInr.format(amount)}';
  }

  /// Sets, updates, or clears (`price == null`) the inline price of the
  /// checklist item at [targetIndex] while preserving tick state & highlight.
  static String setItemPrice(String body, int targetIndex, double? price) {
    final lines = body.split(RegExp(r'\r?\n'));
    final items = ThoughtChecklistHelper.parseItems(body);
    if (targetIndex < 0 || targetIndex >= items.length) return body;

    final item = items[targetIndex];
    final raw = lines[item.lineIndex];
    final cleanLabel = stripPrice(item.text);
    final highlightMarker = item.isHighlighted ? '★ ' : '';
    final priceSuffix = (price != null && price.isFinite && price >= 0)
        ? ' · ${formatRupees(price)}'
        : '';

    final prefix = _extractPrefix(raw, isDone: item.isDone);
    lines[item.lineIndex] = '$prefix$highlightMarker$cleanLabel$priceSuffix';
    return lines.join('\n');
  }

  /// Marks item [targetIndex] done and optionally saves [price] in one write.
  static String setItemDoneAndPrice(
    String body,
    int targetIndex, {
    required bool done,
    required double? price,
  }) {
    var next = setItemPrice(body, targetIndex, price);
    final items = ThoughtChecklistHelper.parseItems(next);
    if (targetIndex >= 0 &&
        targetIndex < items.length &&
        items[targetIndex].isDone != done) {
      next = ThoughtChecklistHelper.toggleItemDone(next, targetIndex);
    }
    return next;
  }

  /// Appends a new unchecked item to [body], turning a plain text note header
  /// cleanly into a multi-line checklist.
  static String appendChecklistItem(String body, String rawItem) {
    final item = rawItem.trim();
    if (item.isEmpty) return body;
    final clean = body.trimRight();
    if (clean.isEmpty) return '☐ $item';
    return '$clean\n☐ $item';
  }

  /// Computes bought/open counts and rupee sums for a parsed thought card.
  static MarketSummary summarize(List<ThoughtLine> lines) {
    var openCount = 0;
    var boughtCount = 0;
    var totalPrice = 0.0;
    var boughtPrice = 0.0;
    var hasPrices = false;

    for (final line in lines) {
      if (!line.isItem) continue;
      final price = parsePrice(line.text);
      if (price != null) {
        hasPrices = true;
        totalPrice += price;
        if (line.isDone) boughtPrice += price;
      }
      if (line.isDone) {
        boughtCount++;
      } else {
        openCount++;
      }
    }

    return MarketSummary(
      openCount: openCount,
      boughtCount: boughtCount,
      totalPrice: totalPrice,
      boughtPrice: boughtPrice,
      hasPrices: hasPrices,
    );
  }

  /// Converts multi-line or comma-separated text into clean `☐ item` lines.
  /// Leaves already-checkboxed lines and a leading `Title:` line intact.
  static String convertToChecklist(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final rawLines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final expanded = <String>[];
    if (rawLines.length == 1 && rawLines.first.contains(',')) {
      final only = rawLines.first;
      // Handle "Market: milk, eggs, bread"
      final colon = only.indexOf(':');
      if (colon > 0 && colon < 28 && !only.startsWith('☐')) {
        expanded.add(only.substring(0, colon + 1).trim());
        expanded.addAll(
          only
              .substring(colon + 1)
              .split(',')
              .map((p) => p.trim())
              .where((p) => p.isNotEmpty),
        );
      } else {
        expanded.addAll(
          only.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty),
        );
      }
    } else {
      expanded.addAll(rawLines);
    }

    final out = <String>[];
    for (var i = 0; i < expanded.length; i++) {
      final line = expanded[i];
      if (ThoughtChecklistHelper.isCheckboxLine(line)) {
        out.add(line);
      } else if (i == 0 && line.endsWith(':') && expanded.length > 1) {
        out.add(line);
      } else {
        final bullet = _bulletPrefix.firstMatch(line);
        final clean = bullet != null ? (bullet.group(2) ?? '').trim() : line;
        if (clean.isNotEmpty) out.add('☐ $clean');
      }
    }
    return out.join('\n');
  }

  /// True when typed text has 2+ lines or comma-separated entries ready to
  /// become a fast checkable shopping list in one tap.
  static bool looksConvertibleToList(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.any(ThoughtChecklistHelper.isCheckboxLine)) return false;
    if (lines.length >= 2) return true;
    final parts = trimmed
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.length >= 2;
  }

  static String _extractPrefix(String rawLine, {required bool isDone}) {
    final boxMatch = _checkboxPrefix.firstMatch(rawLine);
    if (boxMatch != null) return boxMatch.group(1)!;
    final bulletMatch = _bulletPrefix.firstMatch(rawLine);
    if (bulletMatch != null) return bulletMatch.group(1)!;
    return isDone ? '☑ ' : '☐ ';
  }
}
