import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

/// The semantic icon vocabulary used throughout CraftSky.
///
/// Keep package-specific choices here so features describe meaning rather than
/// a glyph style. Regular icons are the default; fill marks selected state
/// and event badges.
abstract final class CraftskyIcons {
  static const IconData add = PhosphorIconsRegular.plus;
  static const IconData addAccount = PhosphorIconsRegular.userPlus;
  static const IconData addPeople = PhosphorIconsRegular.userPlus;
  static const IconData addPhoto = PhosphorIconsRegular.cameraPlus;
  static const IconData adjustments = PhosphorIconsRegular.slidersHorizontal;
  static const IconData altText = PhosphorIconsRegular.textT;
  static const IconData appearance = PhosphorIconsRegular.circleHalf;
  static const IconData back = PhosphorIconsRegular.arrowLeft;
  static const IconData block = PhosphorIconsRegular.prohibit;
  static const IconData brokenImage = PhosphorIconsRegular.imageBroken;
  static const IconData businessIdentity =
      PhosphorIconsRegular.identificationBadge;
  static const IconData camera = PhosphorIconsRegular.camera;
  static const IconData check = PhosphorIconsRegular.check;
  static const IconData chooseImage = PhosphorIconsRegular.imageSquare;
  static const IconData clear = PhosphorIconsFill.xCircle;
  static const IconData clearCache = PhosphorIconsRegular.broom;
  static const IconData close = PhosphorIconsRegular.x;
  static const IconData collapse = PhosphorIconsRegular.caretUp;
  static const IconData comment = PhosphorIconsRegular.chatCircle;
  static const IconData copy = PhosphorIconsRegular.copy;
  static const IconData darkTheme = PhosphorIconsRegular.moon;
  static const IconData date = PhosphorIconsRegular.calendarBlank;
  static const IconData delete = PhosphorIconsRegular.trash;
  static const IconData deleteForever = PhosphorIconsRegular.trash;
  static const IconData document = PhosphorIconsRegular.fileText;
  static const IconData draft = PhosphorIconsRegular.note;
  static const IconData drafts = PhosphorIconsRegular.notePencil;
  static const IconData draftsSelected = PhosphorIconsFill.notePencil;
  static const IconData edit = PhosphorIconsRegular.pencilSimple;
  static const IconData email = PhosphorIconsRegular.envelope;
  static const IconData error = PhosphorIconsRegular.warningCircle;
  static const IconData eventAvailable = PhosphorIconsRegular.calendarCheck;
  static const IconData eventDatePicker = PhosphorIconsRegular.calendarDots;
  static const IconData events = PhosphorIconsRegular.calendar;
  static const IconData eventUnavailable = PhosphorIconsRegular.calendarX;
  static const IconData expand = PhosphorIconsRegular.caretDown;
  static const IconData extendedNetwork = PhosphorIconsRegular.graph;
  static const IconData externalLink = PhosphorIconsRegular.arrowSquareOut;
  static const IconData fileVideo = PhosphorIconsRegular.fileVideo;
  static const IconData filter = PhosphorIconsRegular.funnelSimple;
  static const IconData findPeople = PhosphorIconsRegular.userFocus;
  static const IconData folder = PhosphorIconsRegular.folder;
  static const IconData follow = PhosphorIconsRegular.userPlus;
  static const IconData fullscreen = PhosphorIconsRegular.cornersOut;
  static const IconData fullscreenExit = PhosphorIconsRegular.cornersIn;
  static const IconData help = PhosphorIconsRegular.question;
  static const IconData history = PhosphorIconsRegular.clockCounterClockwise;
  static const IconData home = PhosphorIconsRegular.house;
  static const IconData homeSelected = PhosphorIconsFill.house;
  static const IconData image = PhosphorIconsRegular.image;
  static const IconData imageUnavailable = PhosphorIconsRegular.imageBroken;
  static const IconData importCollection = PhosphorIconsRegular.stack;
  static const IconData info = PhosphorIconsRegular.info;
  static const IconData language = PhosphorIconsRegular.globe;
  static const IconData lightTheme = PhosphorIconsRegular.sun;
  static const IconData like = PhosphorIconsRegular.heart;
  static const IconData liked = PhosphorIconsFill.heart;
  static const IconData link = PhosphorIconsRegular.link;
  static const IconData lock = PhosphorIconsRegular.lock;
  static const IconData logout = PhosphorIconsRegular.signOut;
  static const IconData menu = PhosphorIconsRegular.list;
  static const IconData mention = PhosphorIconsRegular.at;
  static const IconData more = PhosphorIconsRegular.dotsThree;
  static const IconData shareCard = PhosphorIconsRegular.qrCode;
  static const IconData moveDown = PhosphorIconsRegular.arrowDown;
  static const IconData moveToFolder = PhosphorIconsRegular.folderOpen;
  static const IconData moveUp = PhosphorIconsRegular.arrowUp;
  static const IconData muted = PhosphorIconsRegular.speakerSlash;
  static const IconData newFolder = PhosphorIconsRegular.folderPlus;
  static const IconData next = PhosphorIconsRegular.caretRight;
  static const IconData notification = PhosphorIconsRegular.bellSimple;
  static const IconData notifications = PhosphorIconsRegular.bell;
  static const IconData notificationsOff = PhosphorIconsRegular.bellSlash;
  static const IconData notificationsSelected = PhosphorIconsFill.bell;
  static const IconData offline = PhosphorIconsRegular.cloudSlash;
  static const IconData openFile = PhosphorIconsRegular.fileArrowUp;
  static const IconData palette = PhosphorIconsRegular.palette;
  static const IconData pattern = PhosphorIconsRegular.bookOpenText;
  static const IconData people = PhosphorIconsRegular.users;
  static const IconData pin = PhosphorIconsRegular.pushPin;
  static const IconData pinned = PhosphorIconsFill.pushPin;
  static const IconData play = PhosphorIconsFill.playCircle;
  static const IconData video = PhosphorIconsRegular.videoCamera;
  static const IconData previous = PhosphorIconsRegular.caretLeft;
  static const IconData privacy = PhosphorIconsRegular.shieldCheck;
  static const IconData privacySettings = PhosphorIconsRegular.lockKey;
  static const IconData errorReporting = PhosphorIconsRegular.bug;
  static const IconData profile = PhosphorIconsRegular.user;
  static const IconData profileSelected = PhosphorIconsFill.user;
  static const IconData projectCount = PhosphorIconsRegular.notebook;
  static const IconData projectPost = PhosphorIconsRegular.notebook;
  static const IconData projectUpdate = PhosphorIconsRegular.listPlus;
  static const IconData projects = PhosphorIconsRegular.notebook;
  static const IconData projectsSelected = PhosphorIconsFill.notebook;
  static const IconData publish = PhosphorIconsRegular.uploadSimple;
  static const IconData quote = PhosphorIconsRegular.quotes;
  static const IconData reaction = PhosphorIconsRegular.smiley;
  static const IconData refresh = PhosphorIconsRegular.arrowsClockwise;
  static const IconData reorder = PhosphorIconsRegular.dotsSixVertical;
  static const IconData reply = PhosphorIconsRegular.arrowBendUpLeft;
  static const IconData repost = PhosphorIconsRegular.repeat;
  static const IconData report = PhosphorIconsRegular.flag;
  static const IconData saved = PhosphorIconsFill.bookmark;
  static const IconData savedSection = PhosphorIconsRegular.bookmarks;
  static const IconData savedSectionSelected = PhosphorIconsFill.bookmarks;
  static const IconData schedule = PhosphorIconsRegular.clock;
  static const IconData scheduleSelected = PhosphorIconsFill.clock;
  static const IconData search = PhosphorIconsRegular.magnifyingGlass;
  static const IconData searchSelected = PhosphorIconsFill.magnifyingGlass;
  static const IconData selectedOption = PhosphorIconsRegular.checkSquare;
  static const IconData send = PhosphorIconsRegular.paperPlaneTilt;
  static const IconData sendFilled = PhosphorIconsFill.paperPlaneTilt;
  static const IconData settings = PhosphorIconsRegular.gear;
  static const IconData settingsSelected = PhosphorIconsFill.gear;
  static const IconData share = PhosphorIconsRegular.shareNetwork;
  static const IconData sponsored = PhosphorIconsRegular.currencyDollar;
  static const IconData storefront = PhosphorIconsRegular.storefront;
  static const IconData systemTheme = PhosphorIconsRegular.sunDim;
  static const IconData textPost = PhosphorIconsRegular.textAlignLeft;
  static const IconData ticket = PhosphorIconsRegular.ticket;
  static const IconData translate = PhosphorIconsRegular.translate;
  static const IconData trending = PhosphorIconsRegular.trendUp;
  static const IconData unlink = PhosphorIconsRegular.linkBreak;
  static const IconData unmuted = PhosphorIconsRegular.speakerHigh;
  static const IconData unsaved = PhosphorIconsRegular.bookmark;
  static const IconData unselectedOption = PhosphorIconsRegular.square;
  static const IconData upcoming = PhosphorIconsRegular.calendar;
  static const IconData verifiedAccount = PhosphorIconsRegular.sealCheck;
  static const IconData warning = PhosphorIconsRegular.warning;

  static const IconData accountSettings = PhosphorIconsRegular.userGear;
  static const IconData location = PhosphorIconsRegular.mapPin;
  static const IconData removeSaved = PhosphorIconsRegular.bookmarkSimple;
  static const IconData switchAccount = PhosphorIconsRegular.userSwitch;
}

/// Bold action glyphs for icons rendered inside buttons and tappable controls.
abstract final class CraftskyIconsBold {
  static const IconData add = PhosphorIconsBold.plus;
  static const IconData addAccount = PhosphorIconsBold.userPlus;
  static const IconData addPhoto = PhosphorIconsBold.cameraPlus;
  static const IconData adjustments = PhosphorIconsBold.slidersHorizontal;
  static const IconData back = PhosphorIconsBold.arrowLeft;
  static const IconData block = PhosphorIconsBold.prohibit;
  static const IconData camera = PhosphorIconsBold.camera;
  static const IconData chooseImage = PhosphorIconsBold.imageSquare;
  static const IconData clear = PhosphorIconsBold.xCircle;
  static const IconData clearCache = PhosphorIconsBold.broom;
  static const IconData close = PhosphorIconsBold.x;
  static const IconData collapse = PhosphorIconsBold.caretUp;
  static const IconData comment = PhosphorIconsBold.chatCircle;
  static const IconData copy = PhosphorIconsBold.copy;
  static const IconData delete = PhosphorIconsBold.trash;
  static const IconData deleteForever = PhosphorIconsBold.trash;
  static const IconData edit = PhosphorIconsBold.pencilSimple;
  static const IconData email = PhosphorIconsBold.envelope;
  static const IconData eventDatePicker = PhosphorIconsBold.calendarDots;
  static const IconData eventUnavailable = PhosphorIconsBold.calendarX;
  static const IconData expand = PhosphorIconsBold.caretDown;
  static const IconData externalLink = PhosphorIconsBold.arrowSquareOut;
  static const IconData filter = PhosphorIconsBold.funnelSimple;
  static const IconData fullscreen = PhosphorIconsBold.cornersOut;
  static const IconData fullscreenExit = PhosphorIconsBold.cornersIn;
  static const IconData home = PhosphorIconsBold.house;
  static const IconData image = PhosphorIconsBold.image;
  static const IconData like = PhosphorIconsBold.heart;
  static const IconData logout = PhosphorIconsBold.signOut;
  static const IconData menu = PhosphorIconsBold.list;
  static const IconData more = PhosphorIconsBold.dotsThree;
  static const IconData moveDown = PhosphorIconsBold.arrowDown;
  static const IconData moveToFolder = PhosphorIconsBold.folderOpen;
  static const IconData moveUp = PhosphorIconsBold.arrowUp;
  static const IconData muted = PhosphorIconsBold.speakerSlash;
  static const IconData newFolder = PhosphorIconsBold.folderPlus;
  static const IconData next = PhosphorIconsBold.caretRight;
  static const IconData openFile = PhosphorIconsBold.fileArrowUp;
  static const IconData pin = PhosphorIconsBold.pushPin;
  static const IconData play = PhosphorIconsBold.playCircle;
  static const IconData previous = PhosphorIconsBold.caretLeft;
  static const IconData projectPost = PhosphorIconsBold.notebook;
  static const IconData projectUpdate = PhosphorIconsBold.listPlus;
  static const IconData quote = PhosphorIconsBold.quotes;
  static const IconData refresh = PhosphorIconsBold.arrowsClockwise;
  static const IconData removeSaved = PhosphorIconsBold.bookmarkSimple;
  static const IconData reorder = PhosphorIconsBold.dotsSixVertical;
  static const IconData repost = PhosphorIconsBold.repeat;
  static const IconData report = PhosphorIconsBold.flag;
  static const IconData schedule = PhosphorIconsBold.clock;
  static const IconData send = PhosphorIconsBold.paperPlaneTilt;
  static const IconData settings = PhosphorIconsBold.gear;
  static const IconData share = PhosphorIconsBold.shareNetwork;

  /// The system share glyph follows the platform's familiar convention.
  static IconData shareForPlatform(TargetPlatform platform) =>
      platform == TargetPlatform.iOS ? CupertinoIcons.share : share;

  static const IconData switchAccount = PhosphorIconsBold.userSwitch;
  static const IconData textPost = PhosphorIconsBold.textAlignLeft;
  static const IconData ticket = PhosphorIconsBold.ticket;
  static const IconData unlink = PhosphorIconsBold.linkBreak;
  static const IconData unmuted = PhosphorIconsBold.speakerHigh;
  static const IconData unsaved = PhosphorIconsBold.bookmark;
  static const IconData verifiedAccount = PhosphorIconsBold.sealCheck;
}

/// Filled glyphs for compact notification event badges.
abstract final class CraftskyIconsFill {
  static const IconData like = PhosphorIconsFill.heart;
  static const IconData follow = PhosphorIconsFill.userPlus;
  static const IconData comment = PhosphorIconsFill.chatCircle;
  static const IconData mention = PhosphorIconsFill.at;
  static const IconData quote = PhosphorIconsFill.quotes;
  static const IconData repost = PhosphorIconsFill.repeat;
  static const IconData findPeople = PhosphorIconsFill.userFocus;
  static const IconData privacy = PhosphorIconsFill.shieldCheck;
  static const IconData notification = PhosphorIconsFill.bellSimple;
}
