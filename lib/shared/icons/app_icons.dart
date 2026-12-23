import 'package:flutter/widgets.dart';

/// Ascent's one icon list. Every icon in the app comes from here, so the
/// look is consistent and can change in one file. Names describe the
/// meaning, not the pack.
///
/// Glyphs are Phosphor (MIT), read straight from the fonts bundled by the
/// `phosphor_flutter` package: Regular line weight for controls and rows,
/// Fill only where a filled state means something (a done tick, a star).
/// Its Dart API is not used (it does not build on current Flutter).
abstract final class AppIcons {
  static const _reg = 'PhosphorRegular';
  static const _fill = 'PhosphorFill';
  static const _pkg = 'phosphor_flutter';

  /// Phosphor regular `snowflake`.
  static const IconData acUnit = IconData(
    0xe5aa,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clock`.
  static const IconData accessTime = IconData(
    0xe19a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bank`.
  static const IconData accountBalance = IconData(
    0xe0b4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `wallet`.
  static const IconData accountBalanceWallet = IconData(
    0xe68a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `plus`.
  static const IconData add = IconData(
    0xe3d4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `alarm`.
  static const IconData addAlarm = IconData(
    0xe006,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `creditCard`.
  static const IconData addCard = IconData(
    0xe1d2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `plusCircle`.
  static const IconData addCircle = IconData(
    0xe3d6,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `plusCircle`.
  static const IconData addCircleOutline = IconData(
    0xe3d6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapPinPlus`.
  static const IconData addLocationAlt = IconData(
    0xe314,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `listPlus`.
  static const IconData addTask = IconData(
    0xe2f8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `wind`.
  static const IconData air = IconData(
    0xe5d2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `alarm`.
  static const IconData alarm = IconData(
    0xe006,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `alarm`.
  static const IconData alarmAdd = IconData(
    0xe006,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `alarm`.
  static const IconData alarmOff = IconData(
    0xe006,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `alarm`.
  static const IconData alarmOn = IconData(
    0xe006,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `infinity`.
  static const IconData allInclusive = IconData(
    0xe634,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `at`.
  static const IconData alternateEmail = IconData(
    0xe0ac,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `archive`.
  static const IconData archive = IconData(
    0xe00c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowLeft`.
  static const IconData arrowBack = IconData(
    0xe058,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretLeft`.
  static const IconData arrowBackIosNew = IconData(
    0xe138,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowDown`.
  static const IconData arrowDownward = IconData(
    0xe03e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowRight`.
  static const IconData arrowForward = IconData(
    0xe06c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretRight`.
  static const IconData arrowForwardIos = IconData(
    0xe13a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowUpRight`.
  static const IconData arrowOutward = IconData(
    0xe092,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowUp`.
  static const IconData arrowUpward = IconData(
    0xe08e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `paperclip`.
  static const IconData attachFile = IconData(
    0xe39a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `sparkle`.
  static const IconData autoAwesome = IconData(
    0xe6a2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `squaresFour`.
  static const IconData autoAwesomeMosaic = IconData(
    0xe464,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `stack`.
  static const IconData autoAwesomeMotion = IconData(
    0xe466,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `magicWand`.
  static const IconData autoFixHigh = IconData(
    0xe6b6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `backspace`.
  static const IconData backspace = IconData(
    0xe0ae,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloudArrowUp`.
  static const IconData backup = IconData(
    0xe1ae,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `identificationBadge`.
  static const IconData badge = IconData(
    0xe6f6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chartBar`.
  static const IconData barChart = IconData(
    0xe150,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `umbrella`.
  static const IconData beachAccess = IconData(
    0xe684,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `moon`.
  static const IconData bedtime = IconData(
    0xe330,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lightning`.
  static const IconData bolt = IconData(
    0xe2de,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bookmarkSimple`.
  static const IconData bookmarkAdd = IconData(
    0xe0ea,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `bookmarkSimple`.
  static const IconData bookmarkAdded = IconData(
    0xe0ea,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bookmarkSimple`.
  static const IconData bookmarkBorder = IconData(
    0xe0ea,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `highlighterCircle`.
  static const IconData borderColor = IconData(
    0xe632,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `imageBroken`.
  static const IconData brokenImage = IconData(
    0xe7a8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `circlesThree`.
  static const IconData bubbleChart = IconData(
    0xe192,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bug`.
  static const IconData bugReport = IconData(
    0xe5f4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cake`.
  static const IconData cake = IconData(
    0xe780,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarDots`.
  static const IconData calendarMonth = IconData(
    0xe7b4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendar`.
  static const IconData calendarToday = IconData(
    0xe108,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `camera`.
  static const IconData cameraAlt = IconData(
    0xe10e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `target`.
  static const IconData centerFocusStrong = IconData(
    0xe47c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chatCircle`.
  static const IconData chatBubbleOutline = IconData(
    0xe168,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `check`.
  static const IconData check = IconData(
    0xe182,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `checkSquare`.
  static const IconData checkBox = IconData(
    0xe186,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `square`.
  static const IconData checkBoxOutlineBlank = IconData(
    0xe45e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `checkCircle`.
  static const IconData checkCircle = IconData(
    0xe184,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `checkCircle`.
  static const IconData checkCircleOutline = IconData(
    0xe184,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `listChecks`.
  static const IconData checklist = IconData(
    0xeadc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretLeft`.
  static const IconData chevronLeft = IconData(
    0xe138,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretRight`.
  static const IconData chevronRight = IconData(
    0xe13a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `circle`.
  static const IconData circle = IconData(
    0xe18a,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `x`.
  static const IconData clear = IconData(
    0xe4f6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `x`.
  static const IconData close = IconData(
    0xe4f6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloud`.
  static const IconData cloud = IconData(
    0xe1aa,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloudSlash`.
  static const IconData cloudOff = IconData(
    0xe1b6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloudArrowUp`.
  static const IconData cloudUpload = IconData(
    0xe1ae,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `code`.
  static const IconData code = IconData(
    0xe1bc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `coffee`.
  static const IconData coffee = IconData(
    0xe1c2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `contactlessPayment`.
  static const IconData contactless = IconData(
    0xed42,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clipboardText`.
  static const IconData contentPaste = IconData(
    0xe198,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clipboard`.
  static const IconData contentPasteOff = IconData(
    0xe196,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `copy`.
  static const IconData copy = IconData(
    0xe1ca,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folderPlus`.
  static const IconData createNewFolder = IconData(
    0xe258,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `creditCard`.
  static const IconData creditCard = IconData(
    0xe1d2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `squaresFour`.
  static const IconData dashboard = IconData(
    0xe464,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `squaresFour`.
  static const IconData dashboardCustomize = IconData(
    0xe464,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarDots`.
  static const IconData dateRange = IconData(
    0xe7b4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `trash`.
  static const IconData delete = IconData(
    0xe4a6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `trash`.
  static const IconData deleteForever = IconData(
    0xe4a6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `trash`.
  static const IconData deleteOutline = IconData(
    0xe4a6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `fileText`.
  static const IconData description = IconData(
    0xe23a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `train`.
  static const IconData directionsSubway = IconData(
    0xe496,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `train`.
  static const IconData directionsTransit = IconData(
    0xe496,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `personSimpleWalk`.
  static const IconData directionsWalk = IconData(
    0xe73a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `checks`.
  static const IconData doneAll = IconData(
    0xe53a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `downloadSimple`.
  static const IconData download = IconData(
    0xe20c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `dotsSixVertical`.
  static const IconData dragIndicator = IconData(
    0xeae2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folderSimpleUser`.
  static const IconData driveFileMove = IconData(
    0xeb60,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `leaf`.
  static const IconData eco = IconData(
    0xe2da,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pencilSimple`.
  static const IconData edit = IconData(
    0xe3b4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarPlus`.
  static const IconData editCalendar = IconData(
    0xe714,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapPinLine`.
  static const IconData editLocationAlt = IconData(
    0xe318,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `notePencil`.
  static const IconData editNote = IconData(
    0xe34c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `trophy`.
  static const IconData emojiEvents = IconData(
    0xe67e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lightbulb`.
  static const IconData emojiObjects = IconData(
    0xe2dc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lockKey`.
  static const IconData enhancedEncryption = IconData(
    0xe2fe,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `warningCircle`.
  static const IconData errorOutline = IconData(
    0xe4e2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarBlank`.
  static const IconData event = IconData(
    0xe10a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarCheck`.
  static const IconData eventAvailable = IconData(
    0xe712,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarX`.
  static const IconData eventBusy = IconData(
    0xe10c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarBlank`.
  static const IconData eventNote = IconData(
    0xe10a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarPlus`.
  static const IconData eventRepeat = IconData(
    0xe714,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretUp`.
  static const IconData expandLess = IconData(
    0xe13c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretDown`.
  static const IconData expandMore = IconData(
    0xe136,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `heart`.
  static const IconData favorite = IconData(
    0xe2a8,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `heart`.
  static const IconData favoriteBorder = IconData(
    0xe2a8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `heart`.
  static const IconData favoriteOutline = IconData(
    0xe2a8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `funnel`.
  static const IconData filterList = IconData(
    0xe266,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `fingerprint`.
  static const IconData fingerprint = IconData(
    0xe23e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `barbell`.
  static const IconData fitnessCenter = IconData(
    0xe0b6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `flag`.
  static const IconData flag = IconData(
    0xe244,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `airplaneTakeoff`.
  static const IconData flightTakeoff = IconData(
    0xe504,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloudFog`.
  static const IconData foggy = IconData(
    0xe53c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folder`.
  static const IconData folder = IconData(
    0xe24a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folderMinus`.
  static const IconData folderOff = IconData(
    0xe254,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folderOpen`.
  static const IconData folderOpen = IconData(
    0xe256,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `folderStar`.
  static const IconData folderSpecial = IconData(
    0xea86,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `textB`.
  static const IconData formatBold = IconData(
    0xe5be,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `listBullets`.
  static const IconData formatListBulleted = IconData(
    0xe2f2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chats`.
  static const IconData forum = IconData(
    0xe17c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `coins`.
  static const IconData generatingTokens = IconData(
    0xe78e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `dotsNine`.
  static const IconData grain = IconData(
    0xe1fc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `users`.
  static const IconData groups = IconData(
    0xe4d6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `handshake`.
  static const IconData handshake = IconData(
    0xe582,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `headphones`.
  static const IconData headphones = IconData(
    0xe2a6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `question`.
  static const IconData helpOutline = IconData(
    0xe3e8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clockCounterClockwise`.
  static const IconData history = IconData(
    0xe1a0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `scroll`.
  static const IconData historyEdu = IconData(
    0xeb7a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `house`.
  static const IconData home = IconData(
    0xe2c2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bed`.
  static const IconData hotel = IconData(
    0xe0cc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `image`.
  static const IconData image = IconData(
    0xe2ca,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `tray`.
  static const IconData inbox = IconData(
    0xe4aa,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `info`.
  static const IconData info = IconData(
    0xe2ce,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `info`.
  static const IconData infoOutline = IconData(
    0xe2ce,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chartLineUp`.
  static const IconData insights = IconData(
    0xe156,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `package`.
  static const IconData inventory2 = IconData(
    0xe390,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `export`.
  static const IconData iosShare = IconData(
    0xeaf0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `key`.
  static const IconData key = IconData(
    0xe2d6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretDown`.
  static const IconData keyboardArrowDown = IconData(
    0xe136,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretUp`.
  static const IconData keyboardArrowUp = IconData(
    0xe13c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `tag`.
  static const IconData labelOutline = IconData(
    0xe478,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `globe`.
  static const IconData language = IconData(
    0xe288,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `lightbulb`.
  static const IconData lightbulb = IconData(
    0xe2dc,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lightbulb`.
  static const IconData lightbulbOutline = IconData(
    0xe2dc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `link`.
  static const IconData link = IconData(
    0xe2e2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `television`.
  static const IconData liveTv = IconData(
    0xe754,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `coffee`.
  static const IconData localCafe = IconData(
    0xe1c2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pintGlass`.
  static const IconData localDrink = IconData(
    0xedd0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `fire`.
  static const IconData localFireDepartment = IconData(
    0xe242,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `flower`.
  static const IconData localFlorist = IconData(
    0xe75e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bag`.
  static const IconData localMall = IconData(
    0xe0b0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapPin`.
  static const IconData locationOn = IconData(
    0xe316,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `lock`.
  static const IconData lock = IconData(
    0xe2fa,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lockOpen`.
  static const IconData lockOpen = IconData(
    0xe306,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `lock`.
  static const IconData lockOutline = IconData(
    0xe2fa,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `suitcaseRolling`.
  static const IconData luggage = IconData(
    0xe9b0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `envelope`.
  static const IconData mailOutline = IconData(
    0xe214,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `firstAidKit`.
  static const IconData medicalServices = IconData(
    0xe570,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `firstAidKit` (minimal medical cross; replaces capsule pill).
  static const IconData medication = IconData(
    0xe570,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `flask`.
  static const IconData medicationLiquid = IconData(
    0xe79e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bookOpen`.
  static const IconData menuBook = IconData(
    0xe0e6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `gitMerge`.
  static const IconData merge = IconData(
    0xe280,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `whatsappLogo`.
  static const IconData whatsapp = IconData(
    0xe5d0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cornersOut`.
  static const IconData openInFull = IconData(
    0xe1d0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `microphone`.
  static const IconData micNone = IconData(
    0xe326,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `microphone`.
  static const IconData mic = IconData(
    0xe326,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `speakerHigh`.
  static const IconData volumeUp = IconData(
    0xe44a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `speakerSlash`.
  static const IconData volumeOff = IconData(
    0xe45a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `microphoneSlash`.
  static const IconData micOff = IconData(
    0xe328,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `dotsThree`.
  static const IconData moreHoriz = IconData(
    0xe1fe,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `dotsThreeVertical`.
  static const IconData moreVert = IconData(
    0xe208,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `filmSlate`.
  static const IconData movie = IconData(
    0xe8c2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `musicNote`.
  static const IconData musicNote = IconData(
    0xe33c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `crosshair`.
  static const IconData myLocation = IconData(
    0xe1d6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowCircleRight`.
  static const IconData nextPlan = IconData(
    0xe02e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `moon`.
  static const IconData nightlight = IconData(
    0xe330,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `moon`.
  static const IconData nightlightRound = IconData(
    0xe330,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `moonStars`.
  static const IconData nightsStay = IconData(
    0xe58e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowUpRight`.
  static const IconData northEast = IconData(
    0xe092,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `notePencil`.
  static const IconData noteAdd = IconData(
    0xe34c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `notepad`.
  static const IconData notes = IconData(
    0xe63e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bellRinging`.
  static const IconData notificationsActive = IconData(
    0xe5e8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bell`.
  static const IconData notificationsNone = IconData(
    0xe0ce,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bellSlash`.
  static const IconData notificationsOff = IconData(
    0xe0d4,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowSquareOut`.
  static const IconData openInNew = IconData(
    0xe5de,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `password`.
  static const IconData password = IconData(
    0xe752,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pause`.
  static const IconData pause = IconData(
    0xe39e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pauseCircle`.
  static const IconData pauseCircleOutline = IconData(
    0xe3a0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `money`.
  static const IconData payments = IconData(
    0xe588,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor `phone-call`.
  static const IconData phoneCall = IconData(
    0xe3ba,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `user`.
  static const IconData person = IconData(
    0xe4c2,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `user`.
  static const IconData personOutline = IconData(
    0xe4c2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `phoneOutgoing`.
  static const IconData phoneForwarded = IconData(
    0xe3c0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `images`.
  static const IconData photoLibrary = IconData(
    0xe836,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chartPie`.
  static const IconData pieChartOutline = IconData(
    0xe158,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pushPin`.
  static const IconData pin = IconData(
    0xe3e2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapPin`.
  static const IconData place = IconData(
    0xe316,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `play`.
  static const IconData playArrow = IconData(
    0xe3d0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `playCircle`.
  static const IconData playCircleOutline = IconData(
    0xe3d2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `listPlus`.
  static const IconData playlistAdd = IconData(
    0xe2f8,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `brain`.
  static const IconData psychology = IconData(
    0xe74e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `pushPin`.
  static const IconData pushPin = IconData(
    0xe3e2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chats`.
  static const IconData questionAnswer = IconData(
    0xe17c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `radioButton`.
  static const IconData radioButtonChecked = IconData(
    0xeb08,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `radioButton`.
  static const IconData radioButtonOn = IconData(
    0xeb08,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `circle`.
  static const IconData radioButtonUnchecked = IconData(
    0xe18a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `receipt`.
  static const IconData receiptLong = IconData(
    0xe3ec,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowUUpRight`.
  static const IconData redo = IconData(
    0xe08c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowClockwise`.
  static const IconData refresh = IconData(
    0xe036,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `minusCircle`.
  static const IconData removeCircleOutline = IconData(
    0xe32c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `repeat`.
  static const IconData repeat = IconData(
    0xe3f6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowCounterClockwise`.
  static const IconData replay = IconData(
    0xe038,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowCounterClockwise`.
  static const IconData restartAlt = IconData(
    0xe038,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `forkKnife`.
  static const IconData restaurant = IconData(
    0xe262,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowCounterClockwise`.
  static const IconData restore = IconData(
    0xe038,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `piggyBank`.
  static const IconData savings = IconData(
    0xea04,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clock`.
  static const IconData schedule = IconData(
    0xe19a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `graduationCap`.
  static const IconData school = IconData(
    0xe62c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `magnifyingGlass`.
  static const IconData search = IconData(
    0xe30c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `magnifyingGlassMinus`.
  static const IconData searchOff = IconData(
    0xe30e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `shieldCheck`.
  static const IconData security = IconData(
    0xe40c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `gear`.
  static const IconData settings = IconData(
    0xe270,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `shareNetwork`.
  static const IconData share = IconData(
    0xe408,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `shield`.
  static const IconData shield = IconData(
    0xe40a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `shoppingBag`.
  static const IconData shoppingBag = IconData(
    0xe416,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `basket`.
  static const IconData shoppingBasket = IconData(
    0xe964,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `skipForward`.
  static const IconData skipNext = IconData(
    0xe5a6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bellZ`.
  static const IconData snooze = IconData(
    0xe5ee,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `flowerLotus`.
  static const IconData spa = IconData(
    0xe6cc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `gauge`.
  static const IconData speed = IconData(
    0xe628,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `gameController`.
  static const IconData sportsEsports = IconData(
    0xe26e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor fill `star`.
  static const IconData star = IconData(
    0xe46a,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `star`.
  static const IconData starBorder = IconData(
    0xe46a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `star`.
  static const IconData starOutline = IconData(
    0xe46a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `note`.
  static const IconData stickyNote2 = IconData(
    0xe348,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `stop`.
  static const IconData stop = IconData(
    0xe46c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowsLeftRight`.
  static const IconData swapHoriz = IconData(
    0xe0a0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowsClockwise`.
  static const IconData sync = IconData(
    0xe094,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `warningCircle`.
  static const IconData syncProblem = IconData(
    0xe4e2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `checkCircle`.
  static const IconData taskAlt = IconData(
    0xe184,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `thermometer`.
  static const IconData thermostat = IconData(
    0xe5c6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `cloudLightning`.
  static const IconData thunderstorm = IconData(
    0xe1b2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chartLine`.
  static const IconData timeline = IconData(
    0xe154,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `timer`.
  static const IconData timer = IconData(
    0xe492,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `timer`.
  static const IconData timerOff = IconData(
    0xe492,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `textT`.
  static const IconData title = IconData(
    0xe48a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `calendarCheck`.
  static const IconData today = IconData(
    0xe712,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `handTap`.
  static const IconData touchApp = IconData(
    0xec90,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `flagBanner`.
  static const IconData tour = IconData(
    0xe622,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `slidersHorizontal`.
  static const IconData tune = IconData(
    0xe434,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `tray`.
  static const IconData unarchive = IconData(
    0xe4aa,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `arrowUUpLeft`.
  static const IconData undo = IconData(
    0xe08a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `caretUpDown`.
  static const IconData unfoldMore = IconData(
    0xe140,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `syringe`.
  static const IconData vaccines = IconData(
    0xe968,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `shieldCheck`.
  static const IconData verifiedUser = IconData(
    0xe40c,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `rows`.
  static const IconData viewAgenda = IconData(
    0xe5a2,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `eye`.
  static const IconData visibility = IconData(
    0xe220,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `eyeSlash`.
  static const IconData visibilityOff = IconData(
    0xe224,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `warning`.
  static const IconData warningAmber = IconData(
    0xe4e0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `waves`.
  static const IconData water = IconData(
    0xe6de,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `drop`.
  static const IconData waterDrop = IconData(
    0xe210,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `sun`.
  static const IconData wbSunny = IconData(
    0xe472,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `sunHorizon`.
  static const IconData wbTwilight = IconData(
    0xe5b6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clockCounterClockwise`.
  static const IconData settingsBackupRestore = IconData(
    0xe1a0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `clockCounterClockwise`.
  static const IconData historyToggleOff = IconData(
    0xe1a0,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `prohibit`.
  static const IconData block = IconData(
    0xe3de,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `minus`.
  static const IconData remove = IconData(
    0xe32a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `textAa`.
  static const IconData formatSize = IconData(
    0xe6ee,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  // Filled glyphs for Home's app icons (same codepoints, Fill weight).
  static const IconData checklistFill = IconData(
    0xeadc,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData medicationFill = IconData(
    0xe570,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData waterDropFill = IconData(
    0xe210,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData timerFill = IconData(
    0xe492,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData walletFill = IconData(
    0xe68a,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData luggageFill = IconData(
    0xe9b0,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData lockFill = IconData(
    0xe2fa,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const IconData sparkleFill = IconData(
    0xe6a2,
    fontFamily: _fill,
    fontPackage: _pkg,
  );

  /// Phosphor regular `youtubeLogo`.
  static const IconData youtube = IconData(
    0xe4fc,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `spotifyLogo`.
  static const IconData spotify = IconData(
    0xe66e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapPin`.
  static const IconData mapPin = IconData(
    0xe316,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `envelopeSimple`.
  static const IconData envelope = IconData(
    0xe218,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `appWindow`.
  static const IconData appWindow = IconData(
    0xe5da,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `musicNotes`.
  static const IconData musicNotes = IconData(
    0xe340,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `chatCircleText`.
  static const IconData chatText = IconData(
    0xe16e,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `airplaneTilt`.
  static const IconData flight = IconData(
    0xe5d6,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `bus`.
  static const IconData bus = IconData(
    0xe106,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `taxi`.
  static const IconData taxi = IconData(
    0xe902,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `train`.
  static const IconData train = IconData(
    0xe496,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `filePdf`.
  static const IconData filePdf = IconData(
    0xe702,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `mapTrifold`.
  static const IconData mapFold = IconData(
    0xe31a,
    fontFamily: _reg,
    fontPackage: _pkg,
  );

  /// Phosphor regular `ticket`.
  static const IconData ticket = IconData(
    0xe490,
    fontFamily: _reg,
    fontPackage: _pkg,
  );
}
