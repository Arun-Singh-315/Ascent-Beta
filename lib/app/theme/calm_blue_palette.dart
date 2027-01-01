import 'package:flutter/painting.dart';

/// Calm Blue, Harbor edition: Ascent's one colour palette (docs/DESIGN_SYSTEM.md §3.1).
/// A light blue-tinted page with a navy theme; red, green and amber are used
/// only where they mean something (overdue, done, due soon).
///
/// Soft, low-glare blues and a white/graphite base. Light and dark mirror
/// each other role for role. Every colour role in the app resolves here;
/// there are no alternative presets.
///
/// Rules this palette follows:
/// - No pure white text on black and no #007AFF-bright fills: text is a deep
///   navy ink by day and a soft off-white by night, so long reading is easy.
/// - Body text ≥ 7:1, secondary ≥ 4.5:1 on its surface; hints ≥ 4.5:1.
/// - Action blue is a calm, slightly desaturated blue. In dark mode links use
///   a soft periwinkle ink and filled buttons use a deeper blue so white
///   labels stay readable.
abstract final class CalmBluePalette {
  // ── Light ──────────────────────────────────────────────────────────────────
  static const canvas = Color(0xFFF1F5FB);
  static const surface = Color(0xFFFFFFFF);
  static const elevated = Color(0xFFFFFFFF);
  static const recessed = Color(0xFFE5ECF6);
  static const separator = Color(0xFFDCE4F0);
  static const label = Color(0xFF0F1D30);
  static const labelSecondary = Color(0xFF45556B);
  static const labelTertiary = Color(0xFF56657C);
  static const action = Color(0xFF13325C);
  static const actionPressed = Color(0xFF0E2747);
  static const actionTint = Color(0xFFDDE6F3);
  static const actionTintInk = Color(0xFF13325C);
  static const onAction = Color(0xFFFFFFFF);
  static const success = Color(0xFF24744B);
  static const successTint = Color(0xFFE2F2E9);
  static const warning = Color(0xFF94590F);
  static const warningTint = Color(0xFFF8ECD8);
  static const danger = Color(0xFFB23A32);
  static const dangerTint = Color(0xFFFBE8E6);
  static const star = Color(0xFFD9A514);
  static const track = Color(0x1A1A2332);
  static const shadow = Color(0x0D1A2332);

  /// Home section cards: a soft, wide lift (navy ink at 8%).
  static const cardShadow = Color(0x141A2332);

  // ── Dark: charcoal, designed on its own (not inverted navy) ──────────────────────────────────────────────────────────
  static const darkCanvas = Color(0xFF0A0F17);
  static const darkSurface = Color(0xFF131A24);
  static const darkElevated = Color(0xFF1A2230);
  static const darkRecessed = Color(0xFF1A2230);
  static const darkSeparator = Color(0xFF232D3C);
  static const darkLabel = Color(0xFFE6ECF5);
  static const darkLabelSecondary = Color(0xFFA6B3C6);
  static const darkLabelTertiary = Color(0xFF8796AD);
  static const darkAction = Color(0xFFA9C3E8);
  static const darkActionFill = Color(0xFF2C4A76);
  static const darkActionPressed = Color(0xFF243E63);
  static const darkOnAction = Color(0xFFE4ECF7);
  // Dark-mode bordered-transparent button tokens (Arun, 23 Dec 2026):
  // zero blue-blending into dark cards and zero glow.
  static const darkBtnPrimaryEdge = Color(0xFF5D86BA);
  static const darkBtnPrimaryInk = Color(0xFFDCE7F5);
  static const darkBtnSecondaryEdge = Color(0xFF394960);
  static const darkBtnSecondaryInk = Color(0xFFB8C7DB);
  static const darkBtnDangerEdge = Color(0xFF7A4342);
  static const darkBtnDangerInk = Color(0xFFEC9087);
  static const darkActionTint = Color(0xFF14213A);
  static const darkActionTintInk = Color(0xFFA9C3E8);
  static const darkSuccess = Color(0xFF6CCB98);
  static const darkSuccessTint = Color(0xFF14291E);
  static const darkWarning = Color(0xFFE8AE5C);
  static const darkWarningTint = Color(0xFF2E2314);
  static const darkDanger = Color(0xFFF08A80);
  static const darkDangerTint = Color(0xFF3A1D1C);
  static const darkStar = Color(0xFFE6C35A);
  static const darkTrack = Color(0x1FE4E9F0);
  static const darkShadow = Color(0x80000000);

  // ── Home sky (time of day): muted, low-glare pairs of (sky, light) ────────
  static const skyMorning = Color(0xFFCFE2F3);
  static const skyMorningLight = Color(0xFFF3E6D8);
  static const skyAfternoon = Color(0xFFC9E0F1);
  static const skyAfternoonLight = Color(0xFFE6EFF7);
  static const skyEvening = Color(0xFFD5D3EC);
  static const skyEveningLight = Color(0xFFEFE0D9);
  static const skyNight = Color(0xFFC8D2E8);
  static const skyNightLight = Color(0xFFDAD8EC);
  static const darkSkyMorning = Color(0xFF1D3450);
  static const darkSkyMorningLight = Color(0xFF39332E);
  static const darkSkyAfternoon = Color(0xFF1B3850);
  static const darkSkyAfternoonLight = Color(0xFF243649);
  static const darkSkyEvening = Color(0xFF2C2946);
  static const darkSkyEveningLight = Color(0xFF3B2E34);
  static const darkSkyNight = Color(0xFF192440);
  static const darkSkyNightLight = Color(0xFF272542);

  // ── Backdrops (top → bottom), one identity per screen ────────────────
  // Home: a plain white gradient (the user's call, Dec 2026), no tint.
  static const backdropLight = [pageTop, Color(0xFFF8FAFD), pageBottom];
  static const backdropDark = [
    Color(0xFF0A0F17),
    Color(0xFF0C1421),
    Color(0xFF0E1828),
  ];

  /// Two soft glows that make Home's background a mixture, not a flat fill.
  static const homeGlowSky = Color(0xFFBCD9F5);
  static const homeGlowAqua = Color(0xFFCDEDEE);
  static const cloudBlue = Color(0xFF8DB7F5);
  static const cloudLilac = Color(0xFFC7B8F2);

  // Calm (every screen without its own): white easing into a soft sky
  // mist with a faint warm glow, so no screen sits on flat grey.
  static const calmLight = [
    Color(0xFFFBFCFE),
    Color(0xFFF1F5FA),
    Color(0xFFE7EEF6),
  ];
  static const calmDark = [
    Color(0xFF0B0F16),
    Color(0xFF0A0E14),
    Color(0xFF080B10),
  ];
  static const calmGlowSky = Color(0xFFCFE2F6);
  static const calmGlowWarm = Color(0xFFF5E9D6);

  // Care (medicine, water, walk): warm white into a soft blush.
  static const careLight = [
    Color(0xFFFFFDFC),
    Color(0xFFFBF5F6),
    Color(0xFFF6EDF0),
  ];
  static const careDark = [
    Color(0xFF150E11),
    Color(0xFF110C0E),
    Color(0xFF0C090A),
  ];
  static const careGlowRose = Color(0xFFF6D3DC);
  static const careGlowPeach = Color(0xFFF8E3D2);

  // Money: warm white easing into soft mint by day (cosy, premium, calm
  // behind numbers), deep emerald night. No doodle: numbers stay clean.
  static const moneyLight = [
    Color(0xFFFFFDF9),
    Color(0xFFF6FAF6),
    Color(0xFFEDF5F0),
  ];
  static const moneyDark = [
    Color(0xFF0B1513),
    Color(0xFF0A1110),
    Color(0xFF080C0C),
  ];
  static const moneyGlowMint = Color(0xFFC6E9D6);
  static const moneyGlowGold = Color(0xFFF4E3BE);

  // Category tints (icon tiles and bars only; muted, never purple).
  static const catFood = Color(0xFFD9822B);
  static const catGroceries = Color(0xFF3A9A63);
  static const catShopping = Color(0xFF2F68C8);
  static const catTransport = Color(0xFF2F8F8A);
  static const catFuel = Color(0xFFC0602F);
  static const catBills = Color(0xFFB7871F);
  static const catRent = Color(0xFF5E7088);
  static const catHealth = Color(0xFFD1495B);
  static const catFun = Color(0xFFE0607E);
  static const catTravel = Color(0xFF3A9CC9);
  static const catEducation = Color(0xFF3F6FD1);
  static const catSubs = Color(0xFF4F7FA8);
  static const catCare = Color(0xFFC2648A);
  static const catPeople = Color(0xFFE07A5F);
  static const catInvest = Color(0xFF2E7D6B);
  static const catNeutral = Color(0xFF6B7788);
  static const darkCatFood = Color(0xFFF0A65C);
  static const darkCatGroceries = Color(0xFF6CCB98);
  static const darkCatShopping = Color(0xFF8EB1EC);
  static const darkCatTransport = Color(0xFF6CCBC3);
  static const darkCatFuel = Color(0xFFE58A5A);
  static const darkCatBills = Color(0xFFE6C35A);
  static const darkCatRent = Color(0xFFA3B2C6);
  static const darkCatHealth = Color(0xFFEE8293);
  static const darkCatFun = Color(0xFFEE93B1);
  static const darkCatTravel = Color(0xFF7CC6EA);
  static const darkCatEducation = Color(0xFF8FA8F2);
  static const darkCatSubs = Color(0xFF93B5D6);
  static const darkCatCare = Color(0xFFE39BBB);
  static const darkCatPeople = Color(0xFFF2A48E);
  static const darkCatInvest = Color(0xFF6CC6AE);
  static const darkCatNeutral = Color(0xFFA9B4C2);

  // Mindspace: soft teal-blue mist by day, deep sea by night (no purple).
  static const mindLight = [
    Color(0xFFE3F1F1),
    Color(0xFFEEF6F7),
    Color(0xFFF8FBFC),
  ];
  static const mindDark = [
    Color(0xFF0C1C1F),
    Color(0xFF0B1518),
    Color(0xFF080D10),
  ];
  static const mindCloudA = Color(0xFF8FD3CC);
  static const mindCloudB = Color(0xFF9CC3EE);
  static const mindDoodleLight = Color(0x1A2F8F8A);
  static const mindDoodleDark = Color(0x1A6CCBC3);

  // Things: clear morning-sky blue by day, deep navy night (the plan pillar).
  static const thingsLight = [
    Color(0xFFE6EFFA),
    Color(0xFFF0F5FC),
    Color(0xFFF8FAFD),
  ];
  static const thingsDark = [
    Color(0xFF0D1626),
    Color(0xFF0B121E),
    Color(0xFF080C13),
  ];
  static const thingsCloudA = Color(0xFF9CC3EE);
  static const thingsCloudB = Color(0xFFB9E0E6);
  static const thingsDoodleLight = Color(0x122F68C8);
  static const thingsDoodleDark = Color(0x148EB1EC);

  // Riya: a calm, airy sky by day and the plain night canvas after dark,
  // so the conversation is the only thing on screen.
  static const riyaLight = [
    Color(0xFFEAF1FA),
    Color(0xFFF2F6FB),
    Color(0xFFF7F9FC),
  ];
  static const riyaDark = [
    Color(0xFF10151D),
    Color(0xFF0D1118),
    Color(0xFF0B0E13),
  ];
  static const riyaCloudA = Color(0xFFA9C8EE);
  static const riyaCloudB = Color(0xFFC6DDF2);

  /// Doodle ink for the Home tone (unused by default).
  static const doodleLight = Color(0x142F68C8);
  static const doodleDark = Color(0x14A9C4F2);

  // ── iOS glass cards ───────────────────────────────────────────────────────
  static const glassFillLight = Color(0xB8FFFFFF);
  static const glassFillDark = Color(0x8C1A2234);
  static const glassRimLight = Color(0xCCFFFFFF);
  static const glassRimDark = Color(0x1FFFFFFF);
  static const glassShadow = Color(0x142F4F86);

  // ── Pillar kinds (text and icons on canvas or surface, ≥ 4.5:1) ─────────
  static const think = Color(0xFF3F5BC4);
  static const darkThink = Color(0xFF94A8F2);
  // Promises: a calm blue of their own (the old amber read harsh).
  static const commit = Color(0xFF3A64B0);
  static const darkCommit = Color(0xFF9DB8EA);
  static const care = Color(0xFFA93A5D);
  static const darkCare = Color(0xFFEE93B1);
  static const water = Color(0xFF16698F);
  static const darkWater = Color(0xFF6EC0EA);
  static const money = Color(0xFF24744B);
  static const darkMoney = Color(0xFF6CCB98);

  // ── Home colour zones (background tints, mixed into the canvas) ─────────
  static const zoneNow = Color(0xFFD6E6F8);
  static const zonePlan = Color(0xFFDCE8FA);
  static const zoneKeep = Color(0xFFFBE4D2);
  static const zoneMind = Color(0xFFD5EEEA);
  static const zoneCare = Color(0xFFF8DBE4);
  static const zoneMoney = Color(0xFFD6EEDF);
  static const zoneMore = Color(0xFFE3E7EE);
  static const darkZoneNow = Color(0xFF18273D);
  static const darkZonePlan = Color(0xFF15233A);
  static const darkZoneKeep = Color(0xFF2C2118);
  static const darkZoneMind = Color(0xFF10292A);
  static const darkZoneCare = Color(0xFF2E1A23);
  static const darkZoneMoney = Color(0xFF12291E);
  static const darkZoneMore = Color(0xFF1B1F26);

  // Focus (indigo-blue), used for focus sessions and their charts.
  static const focus = Color(0xFF3F5BC4);
  static const darkFocus = Color(0xFF94A8F2);

  // Home's 3D app tiles: Mind teal and Focus amber, so no two tiles share
  // a colour (the pillar tokens above give both indigo).
  static const tileMind = Color(0xFF2F8F8A);
  static const darkTileMind = Color(0xFF5FB5AF);
  static const tileFocus = Color(0xFFD98F2B);
  static const darkTileFocus = Color(0xFFE0A458);

  // Home v7 soft sections: a barely-there fill and two lighter edges for
  // lines inside a section (rows, groups).
  static const region = Color(0x6BFFFFFF);
  static const darkRegion = Color(0x09FFFFFF);
  static const line = Color(0xFFE2E9F3);
  static const darkLine = Color(0xFF18212E);
  static const lineFaint = Color(0xFFE7EDF5);

  // Ocean edge for Home sections: sky at the top into a deeper sea blue.
  static const oceanTop = Color(0x8CA9D6F2);
  static const oceanBottom = Color(0x8C3E8CC4);
  static const darkOceanTop = Color(0x8C3D6F94);

  /// Thought highlighter: a soft butter yellow by day, a dim gold at night
  /// (ink stays at full contrast on both).
  static const mark = Color(0xFFFFE8A3);
  static const darkMark = Color(0xFF5A4614);
  static const darkOceanBottom = Color(0x8C1F4D73);
  static const darkLineFaint = Color(0xFF151E2A);

  // ── Home summary panel (deep navy, same in both themes' spirit) ──────────
  static const summaryTop = Color(0xFF1B3D6B);
  static const summaryBottom = Color(0xFF0E2442);
  static const darkSummaryTop = Color(0xFF18304F);
  static const darkSummaryBottom = Color(0xFF0E1A2E);
  static const summaryEdge = Color(0xFF22324A);
  static const summaryInk = Color(0xFFFFFFFF);
  static const summaryMuted = Color(0xFFB9C7DC);
  static const summarySoft = Color(0xFFD6E1F0);
  static const summaryTrack = Color(0x21FFFFFF);
  static const summaryDivider = Color(0x24FFFFFF);
  static const summaryUp = Color(0xFF8FE0B4);
  static const summaryDown = Color(0xFFF4A39B);
  static const ringThings = Color(0xFFFFFFFF);
  static const ringWater = Color(0xFF6EC6F2);
  static const ringFocus = Color(0xFFF2BF66);
  static const summaryShadow = Color(0x990E2442);

  // Home by day (the user's call, Dec 2026): calm white. A near-white
  // page with a faint cool wash, white section cards with a hairline edge
  // and a soft shadow, and one dark slate top card that leads the page.
  static const homePage = [
    Color(0xFFFFFFFF),
    Color(0xFFF7F9FC),
    Color(0xFFF0F4F9),
  ];
  static const homeCardEdge = Color(0xFFD3DCE6);
  // The top card is blue (the user's call, Dec 2026): steel blue by day,
  // a deep night blue in dark mode, with the logo's peak drawn faintly in
  // its corner.
  static const homeTopTop = Color(0xFF2B5C9E);
  static const homeTopBottom = Color(0xFF1B3D70);
  static const homeTopEdge = Color(0xFF3A6AAE);
  static const homeTopNightTop = Color(0xFF1B2D4D);
  static const homeTopNightBottom = Color(0xFF121E35);
  static const homeTopNightEdge = Color(0xFF2A3F63);
  // Full-width obsidian slate Home header (23 Dec 2026: calm dark anchor,
  // zero loud blue).
  static const headerObsidianLightTop = Color(0xFF141D2B);
  static const headerObsidianLightBottom = Color(0xFF1E2B3E);
  static const headerObsidianDarkTop = Color(0xFF141922);
  static const headerObsidianDarkBottom = Color(0xFF1B2330);
  static const headerObsidianEdge = Color(0xFF2B3442);

  // Chromatic liquid glass Home header v8 (24 Dec 2026): muted midnight base
  // with whisper-quiet cobalt, teal & warm dusk refraction orbs (zero neon).
  static const glassHeaderBaseLight = Color(0xFF101724);
  static const glassHeaderBaseDark = Color(0xFF0D1119);
  static const glassHeaderCobalt = Color(0xFF2A4B8D);
  static const glassHeaderTeal = Color(0xFF1C5361);
  static const glassHeaderDusk = Color(0xFF563963);
  static const glassHeaderRimLight = Color(0x45DCE8FF);
  static const glassHeaderRimDark = Color(0x28DCE8FF);
  static const glassHeaderPanelFill = Color(0x14FFFFFF);
  static const glassHeaderTileActive = Color(0x22FFFFFF);
  static const glassHeaderTileIdle = Color(0x0DFFFFFF);
  static const glassHeaderInk = Color(0xFFF3F6FB);
  static const glassHeaderInkSoft = Color(0xB8DCE6F5);
  static const glassHeaderInkMuted = Color(0x8CD0DCED);
  static const glassStatusLive = Color(0xFF7CC4FA);
  static const glassStatusPending = Color(0xFFF6C46D);
  static const glassStatusReady = Color(0xFF7CD9A3);
  static const glassStatusUrgent = Color(0xFFFF8E86);
  static const glassStatusMind = Color(0xFF8FD3CE);
  static const glassStatusUrgentFill = Color(0x16FF8E86);
  static const glassStatusLiveFill = Color(0x167CC4FA);
  static const glassStatusPendingFill = Color(0x14F6C46D);

  // Text on the blue card: blue-tinted whites (≥ 4.5:1 on both blues).
  static const onTopLabelSecondary = Color(0xFFDCE5F3);
  static const onTopLabelTertiary = Color(0xFFCCD8EE);
  static const cardTop = Color(0xFFFFFFFF);
  // Cards shade softly downwards (Arun, 20 Dec 2026: "shades in cards and
  // border"); the top card a little deeper, with a cooler edge.
  static const cardShade = Color(0xFFF6F8FC);
  static const leadCardShade = Color(0xFFEDF2F9);
  static const leadCardEdge = Color(0xFFC5D1E0);
  static const darkLeadCardTop = Color(0xFF232A35);
  static const darkLeadCardEdge = Color(0xFF384252);
  static const darkCardTop = Color(0xFF1D2128);
  static const darkCardBottom = Color(0xFF181B21);
  static const darkCardEdge = Color(0xFF2B3038);
  static const pageTop = Color(0xFFFFFFFF);
  static const pageBottom = Color(0xFFF1F5FB);

  // The "Sunrise peak" logo (Dec 2026): a bright dawn tile (sky → mint →
  // peach, no dark), a small first step, a bold blue peak, and the sun
  // rising behind the summit. Drawn by scripts/draw_logo.py for the
  // launcher icon and by AscentMarkPainter in the app.
  static const logoSky = Color(0xFFBFDBFF);
  static const logoMint = Color(0xFFCDEFE3);
  static const logoPeach = Color(0xFFFFD7BD);
  static const logoStep = Color(0xFF6F9BE6);
  static const logoPeak = Color(0xFF2F68C8);
  static const logoSunTop = Color(0xFFFFC35C);
  static const logoSunBottom = Color(0xFFFF9466);

  // The first-run tour: the veil, the spotlight rim and the card shadow.
  static const tourScrim = Color(0xB3000000);
  static const tourRim = Color(0xCCFFFFFF);
  static const tourShadow = Color(0x33000000);

  // Calendar-based festive accents for the dark glass Home header (subtle,
  // warm, never neon).
  static const occasionGold = Color(0xFFF5D080);
  static const occasionGoldSoft = Color(0x28F5D080);
  static const occasionSaffron = Color(0xFFF4A261);
  static const occasionMint = Color(0xFF7CD9A3);
  static const occasionRose = Color(0xFFF4A6B8);
  static const occasionSky = Color(0xFF8CC5F8);
  static const occasionCrimson = Color(0xFFE88D8D);
}
