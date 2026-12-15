import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Ascent type system.
///
/// All styles are color-free — apply color at the call site via color tokens:
/// ```dart
/// Text('Hello', style: AscentTextStyles.row.copyWith(color: context.tokens.label))
/// ```
///
/// Fonts (docs/DESIGN_SYSTEM.md §3.2), bundled in `assets/fonts` so they work offline:
/// - **Headings and numbers** → Inter Tight
/// - **Text, rows and thoughts** → Inter
/// - **Code** → JetBrains Mono
///
/// New code uses the Home v7 roles at the top of the class. The older
/// styles below them render in Inter and move to the roles screen by
/// screen.
class AscentTextStyles {
  AscentTextStyles._();

  // ── Home v7 roles (the roles new code uses) ───────────────────────────────

  static TextStyle _inter(
    double size,
    FontWeight weight, {
    double height = 1.3,
    double spacing = 0,
    bool tabular = false,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: spacing,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );

  /// Inter Tight: headings and numbers. Confident, calm, tight tracking.
  static TextStyle _tight(
    double size,
    FontWeight weight, {
    double height = 1.15,
    double spacing = 0,
    bool tabular = false,
  }) => GoogleFonts.interTight(
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: spacing,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );

  /// 26 · Inter Tight 600 · −0.7 — Home's day line ("40% of today is done.")
  /// and onboarding titles.
  static TextStyle get greeting =>
      _tight(26, FontWeight.w600, height: 1.12, spacing: -0.7);

  /// 17 · Inter 500 — the quieter hello above it ("Good evening, Arun.").
  static TextStyle get hello => _inter(17, FontWeight.w500, height: 1.3);

  /// 17 · Inter Tight 650 · −0.4 — section titles ("Things").
  static TextStyle get section =>
      _tight(19, FontWeight.w600, height: 1.2, spacing: -0.4);

  /// 20 · Inter Tight 650 · −0.4 — the title inside the Now card.
  static TextStyle get nowTitle =>
      _tight(21, FontWeight.w600, height: 1.2, spacing: -0.4);

  /// 38 · Inter Tight 600 · tabular — the headline number of a Life panel
  /// ("1.8 L", "₹350").
  static TextStyle get heroNumber =>
      _tight(38, FontWeight.w600, height: 1, spacing: -1.2, tabular: true);

  /// 26 · Inter Tight 600 · tabular — big numbers (countdown, timer).
  static TextStyle get bigNumber =>
      _tight(26, FontWeight.w600, height: 1, spacing: -0.8, tabular: true);

  /// 17 · Inter Tight 600 · tabular — a metric value ("1.8").
  static TextStyle get value =>
      _tight(19, FontWeight.w600, height: 1.1, spacing: -0.3, tabular: true);

  /// 14.5 · Inter 400 — row titles: to-dos, reminders, doses.
  static TextStyle get row => _inter(16, FontWeight.w400, height: 1.3);

  /// Thoughts in the bundled book serif (Source Serif 4) instead of Inter,
  /// the person's choice in Make it yours. Set by the app root.
  static bool thoughtSerif = false;

  /// The book serif for thoughts, at the given size.
  static TextStyle thoughtBook(double size, {double height = 1.45}) =>
      TextStyle(
        fontFamily: 'SourceSerif4',
        fontSize: size + 0.5,
        fontWeight: FontWeight.w400,
        height: height,
      );

  /// 15 · Inter 400 · 1.4 — a thought, written like a message (or the book
  /// serif when the person chose it).
  static TextStyle get thought => thoughtSerif
      ? thoughtBook(15)
      : _inter(15, FontWeight.w400, height: 1.4);

  /// 12 · Inter 400 · tabular — meta and units ("9:00 · 45 min").
  static TextStyle get meta =>
      _inter(13, FontWeight.w400, height: 1.3, tabular: true);

  /// 11 · Inter 700 · tracked — eyebrows ("UP NEXT · 10:00"), set in caps
  /// by the caller.
  static TextStyle get eyebrow =>
      _inter(11.5, FontWeight.w700, height: 1.25, spacing: 0.6);

  /// 12.5 · Inter 600 — small buttons (28 pt tall).
  static TextStyle get button => _inter(14, FontWeight.w600, height: 1.2);

  /// 13.5 · Inter 600 — row and list labels ("Water", "Morning").
  static TextStyle get label => _inter(15, FontWeight.w600, height: 1.25);

  // Captions, tab labels and chips use the existing [caption] (12 · Medium).

  /// 17 · SemiBold — titles of full-screen create and edit pages.
  static TextStyle get pageBarTitle =>
      _inter(17, FontWeight.w600, height: 1.25, spacing: -0.2);

  /// 34 · Bold · −0.4 — large titles on pushed screens.
  static TextStyle get screenTitle =>
      _inter(34, FontWeight.w700, height: 1.15, spacing: -0.6);

  // ── Section 4 Apple-Inspired Canonical Type Scale (DM Sans) ───────────────

  /// 28 px · SemiBold (w600) · h 1.20 · ls −0.4 — Page title
  static TextStyle get pageTitle => GoogleFonts.inter(
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 1.20,
    letterSpacing: -0.4,
  );

  /// 34 px · Bold (w700) · h 1.20 · ls −0.4 — iOS Large Title (root tabs)
  static TextStyle get largeTitle => GoogleFonts.inter(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    height: 1.20,
    letterSpacing: -0.4,
  );

  /// 48 px · Medium (w500) · h 1.15 · ls 0 — Focus timer (JetBrains Mono)
  static TextStyle get focusTimer => GoogleFonts.jetBrainsMono(
    fontSize: 48,
    fontWeight: FontWeight.w500,
    height: 1.15,
    letterSpacing: 0,
  );

  /// 32 px · SemiBold (w600) · h 1.20 · ls −0.3 — Headline metric (DM Sans with tabular figures)
  static TextStyle get headlineMetric => GoogleFonts.inter(
    fontSize: 32,
    fontWeight: FontWeight.w600,
    height: 1.20,
    letterSpacing: -0.3,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// 20 px · SemiBold (w600) · h 1.25 · ls −0.2 — Section heading
  static TextStyle get sectionHeading => GoogleFonts.inter(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
    letterSpacing: -0.2,
  );

  /// 18 px · SemiBold (w600) · h 1.30 · ls −0.1 — Card and dialog title
  static TextStyle get cardTitle => GoogleFonts.inter(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.30,
    letterSpacing: -0.1,
  );

  /// 18 px · SemiBold (w600) · h 1.30 · ls −0.1 — Card and dialog title alias
  static TextStyle get dialogTitle => cardTitle;

  /// 16 px · Regular (w400) · h 1.45 · ls 0 — Body and editable input
  static TextStyle get body => GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.45,
    letterSpacing: 0,
  );

  /// 16 px · Regular (w400) · h 1.45 · ls 0 — Editable input alias
  static TextStyle get input => body;

  /// 15 px · SemiBold (w600) · h 1.30 · ls 0 — Button and segment label
  static TextStyle get buttonLabel => GoogleFonts.inter(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.30,
    letterSpacing: 0,
  );

  /// 15 px · SemiBold (w600) · h 1.30 · ls 0 — Segment label alias
  static TextStyle get segmentLabel => buttonLabel;

  /// 16 px · Medium (w500) · h 1.35 · ls 0 — List-row title
  static TextStyle get listRowTitle => GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0,
  );

  /// 14 px · Regular (w400) · h 1.40 · ls 0 — Supporting text
  static TextStyle get supportingText => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.40,
    letterSpacing: 0,
  );

  /// 12 px · Medium (w500) · h 1.35 · ls 0 — Caption and tab label
  static TextStyle get caption => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0,
  );

  /// 12 px · Medium (w500) · h 1.35 · ls 0 — Tab label alias
  static TextStyle get tabLabel => caption;

  /// Helper to apply tabular figures to any style for money/statistics
  static TextStyle tabular(TextStyle base) => base.copyWith(
    fontFeatures: [...?base.fontFeatures, const FontFeature.tabularFigures()],
  );

  // ── Existing Roles (Mapped to Section 4 Type System) ───────────────────────

  /// 28 px · SemiBold · h 1.2 · ls −0.4 — screen titles
  static TextStyle get displayLarge => pageTitle;

  /// 20 px · SemiBold · h 1.25 · ls −0.2 — section headers
  static TextStyle get displayMedium => sectionHeading;

  /// 18 px · SemiBold · h 1.30 · ls −0.1 — card titles, dialog headings
  static TextStyle get displaySmall => cardTitle;

  // ── Body (DM Sans) ──────────────────────────────────────────────────────────

  /// 16 px · Regular · h 1.45 · ls −0.15
  static TextStyle get bodyLarge => GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.45,
    letterSpacing: -0.15,
  );

  /// 14 px · Regular · h 1.45 · ls −0.12
  static TextStyle get bodyMedium => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.45,
    letterSpacing: -0.12,
  );

  /// 12 px · Regular · h 1.4 · ls −0.05
  static TextStyle get bodySmall => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.4,
    letterSpacing: -0.05,
  );

  /// 14 px · Medium (w500) · h 1.45 · ls −0.12 — slightly emphasised body copy
  static TextStyle get bodyMediumMedium => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.45,
    letterSpacing: -0.12,
  );

  // ── Labels (DM Sans Medium) ─────────────────────────────────────────────────

  /// 16 px · Medium · h 1.3 · ls +0.05  — button labels, tab labels
  static TextStyle get labelLarge => GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.05,
  );

  /// 12 px · Medium · h 1.3 · ls +0.35  — chips, badges, metadata
  static TextStyle get labelSmall => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.35,
  );

  /// 14 px · Medium · h 1.3 · ls +0.1 — form labels, card subtitles
  static TextStyle get labelMedium => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.1,
  );

  /// 12 px · Medium · h 1.3 · ls +0.25 — captions, pills
  static TextStyle get captionMedium => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.25,
  );

  /// 18 px · SemiBold · h 1.3 — card titles and section headings
  static TextStyle get headlineMedium => GoogleFonts.inter(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  // ── Stats / Numbers (JetBrains Mono) ─────────────────────────────────────

  /// 14 px · Medium · h 1.2 — code snippets, mono badges
  static TextStyle get monoCode => GoogleFonts.jetBrainsMono(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.2,
  );

  /// 28 px · Medium · h 1.1  — hero stat figures
  static TextStyle get statLarge => GoogleFonts.jetBrainsMono(
    fontSize: 28,
    fontWeight: FontWeight.w500,
    height: 1.1,
  );

  /// 22 px · Medium · h 1.1  — dashboard counters
  static TextStyle get statMedium => GoogleFonts.jetBrainsMono(
    fontSize: 22,
    fontWeight: FontWeight.w500,
    height: 1.1,
  );

  /// 16 px · Medium · h 1.1  — inline numbers, percentage tags
  static TextStyle get statSmall => GoogleFonts.jetBrainsMono(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.1,
  );

  // ── Home Redesign Type Scale (Tokens) ────────────────────────────────────

  // Scoped monochrome interface roles; legacy recipes remain unchanged.
  static TextStyle get interfaceDisplay => GoogleFonts.inter(
    fontSize: 32,
    fontWeight: FontWeight.w600,
    height: 1.12,
    letterSpacing: -.6,
  );
  static TextStyle get homeSection => GoogleFonts.inter(
    fontSize: 24,
    fontWeight: FontWeight.w500,
    height: 1.2,
    letterSpacing: -.6,
  );
  static TextStyle get interfaceSection => GoogleFonts.inter(
    fontSize: 22,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: -.3,
  );
  static TextStyle get interfaceTitle => GoogleFonts.inter(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
    letterSpacing: -.2,
  );
  static TextStyle get interfaceBody => GoogleFonts.inter(
    fontSize: 17,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
  static TextStyle get interfaceNavigation => GoogleFonts.inter(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );
  static TextStyle get interfaceSupporting => GoogleFonts.inter(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );
  static TextStyle get interfaceLabel => GoogleFonts.inter(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );

  /// Legacy display role retained for existing consumers.
  static TextStyle get homeDisplay => GoogleFonts.inter(
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 38 / 32,
    letterSpacing: -0.8,
  );

  /// Title 21 / 27 · 700 (Plus Jakarta Sans) — Crisp geometric section heading
  /// Home section headings: Title 3, DM Sans 20/600 (docs/DESIGN_SYSTEM.md §3.2).
  static TextStyle get homeTitle => GoogleFonts.inter(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 26 / 20,
    letterSpacing: -0.3,
  );

  /// Headline 17 / 24 · 600 (DM Sans)
  static TextStyle get homeHeadline => GoogleFonts.inter(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 24 / 17,
  );

  /// Body 14 / 20 · 400 (DM Sans) · ls 0.1 — Crisp modern metadata and greeting
  static TextStyle get homeBody => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 20 / 14,
    letterSpacing: 0.1,
  );

  /// Secondary 13 / 18 · 400 (DM Sans) · ls −0.08
  static TextStyle get homeSecondary => GoogleFonts.inter(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
    letterSpacing: -0.08,
  );

  /// Caption 11 / 16 · 500 (DM Sans) · ls +0.35
  static TextStyle get homeCaption => GoogleFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0.35,
  );
}

/// Central font catalog, retaining the established glass type scale.
/// Repeated styles share a definition; screens supply semantic colors only.
/// Legacy inter* accessor names remain compatible but render DM Sans body copy.
class AppTypography {
  AppTypography._();

  /// Dedicated typography for thought reflections and notes: crisp, readable,
  /// breathable line-height, and gentle letter-spacing.
  // DM Sans like the rest of the app (docs/DESIGN_SYSTEM.md §3.2: serif only in the
  // book reader), a touch larger and airier for easy reading.
  static TextStyle thoughtContent({Color? color, TextDecoration? decoration}) =>
      AscentTextStyles.thoughtSerif
      ? AscentTextStyles.thoughtBook(
          15.5,
          height: 1.5,
        ).copyWith(color: color, decoration: decoration)
      : GoogleFonts.inter(
        fontSize: 15.5,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: color,
        decoration: decoration,
      );

  static TextStyle inter13Regular1({FontWeight? fontWeight, Color? color}) =>
      GoogleFonts.inter(fontSize: 13, fontWeight: fontWeight, color: color);
  static TextStyle jetBrainsMono11W7002({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle inter11W7003({Color? color}) => GoogleFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: color,
  );
  static TextStyle plusJakartaSans18W6004({
    Color? color,
    TextDecoration? decoration,
  }) => GoogleFonts.inter(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.35,
    color: color,
    decoration: decoration,
  );
  static TextStyle inter14Regular5({Color? color}) =>
      GoogleFonts.inter(fontSize: 14, height: 1.4, color: color);
  static TextStyle inter13Regular6({Color? color}) =>
      GoogleFonts.inter(fontSize: 13, color: color);
  static TextStyle plusJakartaSans14W7007({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono10Regular8({Color? color}) =>
      GoogleFonts.jetBrainsMono(fontSize: 10, color: color);
  static TextStyle jetBrainsMono115W7009({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans105W60010({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle jetBrainsMono11W60011({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans16W70012({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans125Regular15({
    FontWeight? fontWeight,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: 12.5,
    fontWeight: fontWeight,
    color: color,
  );
  static TextStyle plusJakartaSans13W70016({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: color,
      );
  static TextStyle plusJakartaSans14Regular17({
    FontWeight? fontWeight,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: fontWeight,
    color: color,
  );
  static TextStyle plusJakartaSans13Regular18({Color? color}) =>
      GoogleFonts.inter(fontSize: 13, color: color);
  static TextStyle jetBrainsMono48W70019({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 48,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        color: color,
      );
  static TextStyle plusJakartaSans12W50020({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: color,
      );
  static TextStyle plusJakartaSans14W70021({Color? color}) =>
      GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        fontSize: 14,
        color: color,
      );
  static TextStyle plusJakartaSans14Regular22({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontStyle: FontStyle.italic,
        height: 1.35,
        color: color,
      );
  static TextStyle plusJakartaSans11W80023({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: color,
      );
  static TextStyle plusJakartaSans44W80024({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 44,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.5,
        color: color,
      );
  static TextStyle plusJakartaSans105W80025({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.5,
        color: color,
      );
  static TextStyle jetBrainsMono13W60026({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans95W70027({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      );
  static TextStyle jetBrainsMono15W70028({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans95W50029({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 9.5,
        fontWeight: FontWeight.w500,
        color: color,
      );
  static TextStyle plusJakartaSans155W70030({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans13W70031() =>
      GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13);
  static TextStyle plusJakartaSans13W60032() =>
      GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13);
  static TextStyle jetBrainsMono12W60033({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle jetBrainsMono105W70034({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans15W70035({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono11Regular36({Color? color}) =>
      GoogleFonts.jetBrainsMono(fontSize: 11, color: color);
  static TextStyle plusJakartaSans125W60037({
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => GoogleFonts.inter(
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle jetBrainsMono105Regular38({Color? color}) =>
      GoogleFonts.jetBrainsMono(fontSize: 10.5, color: color);
  static TextStyle jetBrainsMono115W60039({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans13Regular40({
    FontWeight? fontWeight,
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => GoogleFonts.inter(
    fontSize: 13,
    height: 1.25,
    fontWeight: fontWeight,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle jetBrainsMono105W60041({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans115Regular42({
    FontWeight? fontWeight,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: 11.5,
    fontWeight: fontWeight,
    color: color,
  );
  static TextStyle plusJakartaSans125Regular43({Color? color}) =>
      GoogleFonts.inter(fontSize: 12.5, height: 1.4, color: color);
  static TextStyle plusJakartaSans13W70044({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans18W70045({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono11W80046({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
        color: color,
      );
  static TextStyle plusJakartaSans135W70047({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono95W70048({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: color,
      );
  static TextStyle jetBrainsMono95W60049({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans16W70050({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.25,
        color: color,
      );
  static TextStyle jetBrainsMono12W80051({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: color,
      );
  static TextStyle jetBrainsMono11W60052({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: color,
      );
  static TextStyle plusJakartaSans18W70053({
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => GoogleFonts.inter(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle jetBrainsMono32W80054({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -1,
        color: color,
      );
  static TextStyle jetBrainsMono11W70055({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
        color: color,
      );
  static TextStyle plusJakartaSans135W60056({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans12Regular57({Color? color}) =>
      GoogleFonts.inter(fontSize: 12, color: color);
  static TextStyle plusJakartaSans11Regular58({Color? color}) =>
      GoogleFonts.inter(fontSize: 11, color: color);
  static TextStyle plusJakartaSans125Regular59({
    FontWeight? fontWeight,
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => GoogleFonts.inter(
    fontSize: 12.5,
    fontWeight: fontWeight,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle jetBrainsMono11Regular60({
    Color? color,
    FontWeight? fontWeight,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: 11,
    color: color,
    fontWeight: fontWeight,
  );
  static TextStyle interInheritedRegular61({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
  );
  static TextStyle inter12W50062({Color? color}) => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: color,
  );
  static TextStyle jetBrainsMono12W70063({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans20W80064({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: color,
      );
  static TextStyle plusJakartaSans125Regular65({Color? color}) =>
      GoogleFonts.inter(fontSize: 12.5, height: 1.35, color: color);
  static TextStyle jetBrainsMono13W70066({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontWeight: FontWeight.w700,
        fontSize: 13,
        color: color,
      );
  static TextStyle jetBrainsMono11W80067({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontWeight: FontWeight.w800,
        fontSize: 11,
        color: color,
      );
  static TextStyle jetBrainsMono105W70068({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      );
  static TextStyle jetBrainsMono14W70069({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono13W80070({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: color,
      );
  static TextStyle plusJakartaSans14W60071({
    Color? color,
    TextDecoration? decoration,
  }) => GoogleFonts.inter(
    fontWeight: FontWeight.w500,
    height: 1.45,
    fontSize: 14,
    letterSpacing: -0.12,
    color: color,
    decoration: decoration,
  );
  static TextStyle jetBrainsMonoInheritedRegular72({TextStyle? textStyle}) =>
      GoogleFonts.jetBrainsMono(textStyle: textStyle);
  static TextStyle plusJakartaSans12W60073({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle jetBrainsMono52W40074({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 52,
        fontWeight: FontWeight.w400,
        letterSpacing: -1.5,
        color: color,
      );
  static TextStyle jetBrainsMono10W70075({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans17W70076({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans115Regular77({
    Color? color,
    FontWeight? fontWeight,
  }) => GoogleFonts.inter(
    fontSize: 11.5,
    color: color,
    fontWeight: fontWeight,
  );
  static TextStyle plusJakartaSans125W70078() =>
      GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700);
  static TextStyle jetBrainsMono10W70079({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: color,
      );
  static TextStyle plusJakartaSans14W60080({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle plusJakartaSans115Regular81({Color? color}) =>
      GoogleFonts.inter(fontSize: 11.5, color: color);
  static TextStyle jetBrainsMono10W70082({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans13W60083({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle jetBrainsMono13W70084({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle jetBrainsMono11W70085({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: color,
      );
  static TextStyle plusJakartaSans14W70086() =>
      GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700);
  static TextStyle jetBrainsMono11W70087({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: color,
      );
  static TextStyle plusJakartaSans20W70088({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle plusJakartaSans14Regular89({Color? color}) =>
      GoogleFonts.inter(fontSize: 14, height: 1.4, color: color);
  static TextStyle jetBrainsMono42W70090({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 42,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        color: color,
      );
  static TextStyle plusJakartaSansInheritedW70091() =>
      GoogleFonts.inter(fontWeight: FontWeight.w700);
  static TextStyle plusJakartaSans13Regular92({
    FontWeight? fontWeight,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: 13,
    fontWeight: fontWeight,
    color: color,
  );
  static TextStyle plusJakartaSans125W70093({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: color,
      );
  static TextStyle plusJakartaSans135W60094({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: color,
      );
  static TextStyle plusJakartaSans16W70095({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: color,
      );
  static TextStyle jetBrainsMono10W70096({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: color,
      );
  static TextStyle plusJakartaSans12W60097() =>
      GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600);
  static TextStyle plusJakartaSans13W70098() =>
      GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700);
  static TextStyle bricolageGrotesque15W70099({Color? color}) =>
      GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        fontSize: 15,
        color: color,
      );
  static TextStyle bricolageGrotesque20W700100({Color? color}) =>
      GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        fontSize: 20,
        color: color,
      );
  static TextStyle bricolageGrotesque18W700101({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: color,
      );
  static TextStyle dmSans13Regular102({Color? color}) =>
      GoogleFonts.inter(fontSize: 13, color: color);
  static TextStyle dmSansInheritedW600103() =>
      GoogleFonts.inter(fontWeight: FontWeight.w600);
  static TextStyle bricolageGrotesqueInheritedW700104({
    double? fontSize,
    Color? color,
  }) => GoogleFonts.inter(
    fontWeight: FontWeight.w700,
    fontSize: fontSize,
    color: color,
  );
  static TextStyle dmSans13Regular105({Color? color}) =>
      GoogleFonts.inter(fontSize: 13, height: 1.4, color: color);
  static TextStyle dmSans14W600106() =>
      GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600);
  static TextStyle bricolageGrotesque17W600107({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle dmSans11W400108({Color? color}) => GoogleFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w400,
    color: color,
  );
  static TextStyle jetBrainsMono12W600109({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontWeight: FontWeight.w600,
        fontSize: 12,
        color: color,
      );
  static TextStyle jetBrainsMono12W500110({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontWeight: FontWeight.w500,
        fontSize: 12,
        color: color,
      );
  static TextStyle inter12W600111({Color? color}) => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: color,
  );
  static TextStyle plusJakartaSans20W800112({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
        color: color,
      );
  static TextStyle plusJakartaSans32W800113({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 32,
        fontWeight: FontWeight.w800,
        color: color,
      );
  static TextStyle plusJakartaSans12W700114({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      );
  static TextStyle plusJakartaSans15W700115() =>
      GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700);
  static TextStyle plusJakartaSans14W600116({
    Color? color,
    TextDecoration? decoration,
  }) => GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.45,
    letterSpacing: -0.12,
    color: color,
    decoration: decoration,
  );
  static TextStyle jetBrainsMono10W700117({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      );
  static TextStyle plusJakartaSans155W700118({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: color,
      );
  static TextStyle plusJakartaSans125W600119({Color? color}) =>
      GoogleFonts.inter(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
  static TextStyle jetBrainsMono105W500120({Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
        color: color,
      );
  static TextStyle plusJakartaSans18W700121({Color? color}) =>
      GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        fontSize: 18,
        color: color,
      );
}

/// Shared typography overrides used with the central text theme.
class AppTypeRoles {
  AppTypeRoles._();
  static const typeRole1 = TextStyle(fontSize: AppTypeScale.type18);
  static const typeRole2 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole3 = TextStyle(
    fontSize: AppTypeScale.type10,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole4 = TextStyle(fontSize: AppTypeScale.type11);
  static const typeRole5 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type18,
  );
  static const typeRole6 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type17,
  );
  static const typeRole7 = TextStyle(
    fontSize: AppTypeScale.type12,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole8 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole9 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole10 = TextStyle(fontSize: AppTypeScale.type16);
  static const typeRole11 = TextStyle(
    fontSize: AppTypeScale.type22,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole12 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type11,
  );
  static const typeRole13 = TextStyle(fontSize: AppTypeScale.type17);
  static const typeRole14 = TextStyle(
    fontSize: AppTypeScale.type12,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole15 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
  static const typeRole16 = TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
  static const typeRole17 = TextStyle(
    fontSize: AppTypeScale.type12,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole18 = TextStyle(fontSize: AppTypeScale.type10);
  static const typeRole19 = TextStyle(
    fontSize: AppTypeScale.type10,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole20 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW800,
  );
  static const typeRole21 = TextStyle(
    fontSize: AppTypeScale.type18,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole22 = TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole23 = TextStyle(fontSize: AppTypeScale.type115);
  static const typeRole24 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type12,
  );
  static const typeRole25 = TextStyle(
    fontSize: AppTypeScale.type26,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole26 = TextStyle(
    fontSize: AppTypeScale.type13,
    fontWeight: AppTypeScale.typeFontWeightW400,
  );
  static const typeRole27 = TextStyle(fontSize: AppTypeScale.type12);
  static const typeRole28 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type16,
  );
  static const typeRole29 = TextStyle(fontSize: AppTypeScale.type22);
  static const typeRole30 = TextStyle(
    fontSize: AppTypeScale.type16,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole31 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW700,
    fontSize: AppTypeScale.type11,
  );
  static const typeRole32 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW600,
    fontSize: AppTypeScale.type14,
  );
  static const typeRole33 = TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole34 = TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole35 = TextStyle(
    fontSize: AppTypeScale.type24,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole36 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW600,
    fontSize: AppTypeScale.type11,
  );
  static const typeRole37 = TextStyle(
    fontSize: AppTypeScale.type17,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole38 = TextStyle(
    fontSize: AppTypeScale.type125,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole39 = TextStyle(
    fontSize: AppTypeScale.type135,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole40 = TextStyle(fontSize: AppTypeScale.type125);
  static const typeRole41 = TextStyle(fontSize: AppTypeScale.type15);
  static const typeRole42 = TextStyle(
    fontSize: AppTypeScale.type125,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole43 = TextStyle(
    fontSize: AppTypeScale.type125,
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
  static const typeRole44 = TextStyle(
    fontSize: AppTypeScale.type10,
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
  static const typeRole45 = TextStyle(
    fontSize: AppTypeScale.type32,
    fontWeight: AppTypeScale.typeFontWeightW800,
  );
  static const typeRole46 = TextStyle(
    fontSize: AppTypeScale.type26,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole47 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW600,
    fontSize: AppTypeScale.type13,
  );
  static const typeRole48 = TextStyle(
    fontSize: AppTypeScale.type24,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole49 = TextStyle(
    fontSize: AppTypeScale.type16,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole50 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW700,
    fontSize: AppTypeScale.type15,
  );
  static const typeRole51 = TextStyle(
    fontSize: AppTypeScale.type10,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole52 = TextStyle(
    fontSize: AppTypeScale.type13,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole53 = TextStyle(
    fontSize: AppTypeScale.type18,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole54 = TextStyle(fontSize: AppTypeScale.type105);
  static const typeRole55 = TextStyle(
    fontSize: AppTypeScale.type9,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole56 = TextStyle(
    fontSize: AppTypeScale.type85,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole57 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW700,
    fontSize: AppTypeScale.type16,
  );
  static const typeRole58 = TextStyle(fontSize: AppTypeScale.type13);
  static const typeRole59 = TextStyle(fontSize: AppTypeScale.type14);
  static const typeRole60 = TextStyle(
    fontSize: AppTypeScale.type15,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole61 = TextStyle(
    fontSize: AppTypeScale.type14,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole62 = TextStyle(
    fontSize: AppTypeScale.type95,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole63 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightW600,
    fontSize: AppTypeScale.type12,
  );
  static const typeRole64 = TextStyle(fontSize: AppTypeScale.type44);
  static const typeRole65 = TextStyle(
    fontSize: AppTypeScale.type9,
    fontWeight: AppTypeScale.typeFontWeightW800,
  );
  static const typeRole66 = TextStyle(
    fontSize: AppTypeScale.type105,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole67 = TextStyle(
    fontSize: AppTypeScale.type155,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole68 = TextStyle(
    fontSize: AppTypeScale.type15,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole69 = TextStyle(
    fontSize: AppTypeScale.type17,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static const typeRole70 = TextStyle(
    fontSize: AppTypeScale.type17,
    fontWeight: AppTypeScale.typeFontWeightW600,
  );
  static const typeRole71 = TextStyle(
    fontSize: AppTypeScale.type13,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static const typeRole72 = TextStyle(
    fontSize: AppTypeScale.type105,
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
  static const typeRole73 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type22,
  );
  static const typeRole74 = TextStyle(
    fontWeight: AppTypeScale.typeFontWeightBold,
    fontSize: AppTypeScale.type14,
  );
  static const typeRole75 = TextStyle(fontSize: AppTypeScale.type9);
  static const typeRole76 = TextStyle(
    fontSize: AppTypeScale.type12,
    fontWeight: AppTypeScale.typeFontWeightW500,
  );
}

/// State-dependent type recipes preserve existing emphasis without inline fonts.
class AppStateTypography {
  AppStateTypography._();
  static TextStyle stateType1({required bool state0}) =>
      TextStyle(fontWeight: state0 ? FontWeight.w600 : FontWeight.w500);
  static TextStyle stateType2({required bool state0, Color? color}) =>
      AppTypography.inter13Regular1(
        fontWeight: state0 ? FontWeight.w600 : FontWeight.w500,
        color: color,
      );
  static TextStyle stateType3({required bool state0}) => TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: state0 ? FontWeight.w600 : FontWeight.w400,
  );
  static const stateType4 = TextStyle(fontSize: AppTypeScale.type10);
  static TextStyle stateType5({required bool state0}) => TextStyle(
    fontWeight: state0 ? FontWeight.bold : FontWeight.normal,
    fontSize: AppTypeScale.type11,
  );
  static TextStyle stateType6({required bool state0}) =>
      TextStyle(fontWeight: state0 ? FontWeight.w600 : FontWeight.w400);
  static TextStyle stateType7({required bool state0}) => TextStyle(
    fontWeight: state0 ? FontWeight.w600 : FontWeight.normal,
    fontSize: AppTypeScale.type12,
  );
  static TextStyle stateType8({required bool state0, Color? color}) =>
      AppTypography.plusJakartaSans125Regular15(
        fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
        color: color,
      );
  static TextStyle stateType9({required bool state0, Color? color}) =>
      AppTypography.plusJakartaSans14Regular17(
        fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
        color: color,
      );
  static TextStyle stateType10({required bool state0}) => TextStyle(
    fontWeight: state0 ? FontWeight.w600 : FontWeight.w400,
    fontSize: AppTypeScale.type12,
  );
  static TextStyle stateType11({
    required bool state0,
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => AppTypography.plusJakartaSans13Regular40(
    fontWeight: state0 ? FontWeight.w700 : FontWeight.w600,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle stateType12({required bool state0, Color? color}) =>
      AppTypography.plusJakartaSans115Regular42(
        fontWeight: state0 ? FontWeight.w700 : FontWeight.w600,
        color: color,
      );
  static TextStyle stateType13({required bool state0}) => TextStyle(
    fontSize: AppTypeScale.type115,
    fontWeight: state0 ? FontWeight.w600 : FontWeight.normal,
  );
  static const stateType14 = TextStyle(fontSize: AppTypeScale.type11);
  static TextStyle stateType15({required bool state0}) => TextStyle(
    fontSize: state0 ? 18 : 23,
    fontWeight: AppTypeScale.typeFontWeightW700,
  );
  static TextStyle stateType16({
    required bool state0,
    Color? color,
    TextDecoration? decoration,
    Color? decorationColor,
  }) => AppTypography.plusJakartaSans125Regular59(
    fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
    color: color,
    decoration: decoration,
    decorationColor: decorationColor,
  );
  static TextStyle stateType17({required bool state0, Color? color}) =>
      AppTypography.jetBrainsMono11Regular60(
        fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
        color: color,
      );
  static TextStyle stateType18({
    required bool state0,
    required bool state1,
    Color? color,
  }) => AppTypography.interInheritedRegular61(
    fontSize: state0 ? 10.5 : 11,
    fontWeight: state1 ? FontWeight.w700 : FontWeight.w500,
    color: color,
  );
  static TextStyle stateType19({required bool state0}) => TextStyle(
    fontSize: AppTypeScale.type12,
    fontWeight: state0 ? FontWeight.w600 : FontWeight.w500,
  );
  static TextStyle stateType20({required bool state0}) => TextStyle(
    fontWeight: state0 ? FontWeight.w600 : FontWeight.w400,
    fontSize: AppTypeScale.type11,
  );
  static const stateType21 = TextStyle(
    fontSize: AppTypeScale.type11,
    fontWeight: AppTypeScale.typeFontWeightBold,
  );
  static TextStyle stateType22({required bool state0}) => TextStyle(
    fontSize: AppTypeScale.type105,
    fontWeight: state0 ? FontWeight.w600 : FontWeight.w400,
  );
  static TextStyle stateType23({required bool state0, Color? color}) =>
      AppTypography.plusJakartaSans115Regular77(
        fontWeight: state0 ? FontWeight.w600 : FontWeight.normal,
        color: color,
      );
  static TextStyle stateType24({required bool state0, Color? color}) =>
      AppTypography.plusJakartaSans13Regular92(
        fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
        color: color,
      );
  static TextStyle stateType25({required bool state0, Color? color}) =>
      AppTypography.bricolageGrotesqueInheritedW700104(
        fontSize: state0 ? 22 : 20,
        color: color,
      );
  static TextStyle stateType26({required bool state0}) => TextStyle(
    fontSize: AppTypeScale.type10,
    fontWeight: state0 ? FontWeight.w700 : FontWeight.w500,
  );
}

class AppTypeScale {
  AppTypeScale._();
  static const double type18 = 18;
  static const double type10 = 10;
  static const double type11 = 11;
  static const typeFontWeightW700 = FontWeight.w700;
  static const double type17 = 17;
  static const double type12 = 12;
  static const double type16 = 16;
  static const typeFontWeightBold = FontWeight.bold;
  static const typeFontWeightW600 = FontWeight.w600;
  static const double type22 = 22;
  static const typeFontWeightW500 = FontWeight.w500;
  static const typeFontWeightW800 = FontWeight.w800;
  static const double type115 = 11.5;
  static const double type26 = 26;
  static const double type13 = 13;
  static const typeFontWeightW400 = FontWeight.w400;
  static const double type14 = 14;
  static const double type24 = 24;
  static const double type125 = 12.5;
  static const double type135 = 13.5;
  static const double type15 = 15;
  static const double type32 = 32;
  static const double type105 = 10.5;
  static const double type9 = 9;
  static const double type85 = 8.5;
  static const double type95 = 9.5;
  static const double type44 = 44;
  static const double type155 = 15.5;
}
