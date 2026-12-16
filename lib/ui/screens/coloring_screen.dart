import 'dart:io';
import 'dart:math';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/app_config.dart';
import '../../config/flavor.dart';
import '../../config/app_constants.dart';
import '../../data/models/pixel_art.dart';
import '../../data/models/split_art.dart';
import '../../data/models/user_artwork.dart';
import '../../providers/coloring_provider.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/gallery_provider.dart';
import 'part_selection_screen.dart';
import 'paywall_screen.dart';
import '../../data/services/ad_service.dart';
import '../../data/services/analytics_service.dart';
import '../../data/services/database_service.dart';
import '../../data/services/local_storage_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/cloud_sync_service.dart';
import '../../data/services/remote_config_service.dart';
import '../../data/services/review_service.dart';
import '../../data/services/screenshot_service.dart';
import '../../data/services/timelapse_service.dart';
import '../../data/services/sound_service.dart';
import '../../ui/theme/app_style.dart';
import '../responsive.dart';
import '../../ui/widgets/ad_banner.dart';
import '../../ui/widgets/pixel_grid.dart';
import '../../ui/widgets/number_palette.dart';
import '../../ui/widgets/number_toolbar.dart';
import '../../ui/widgets/confetti_overlay.dart';
import '../../ui/widgets/next_cell_pulse.dart';
import '../../ui/widgets/coin_fly.dart';
import '../../ui/widgets/fill_effects_overlay.dart';
import '../../ui/widgets/fill_grow_controller.dart';
import '../../ui/widgets/rolling_count.dart';
import '../../ui/widgets/transitions.dart';
import '../../ui/widgets/diamond_shop_sheet.dart';
import '../widgets/story_card_sheet.dart';
import '../../ui/widgets/rating_dialog.dart';
import '../../ui/widgets/art_preview_painter.dart';
import '../../ui/widgets/magnifier_loupe.dart';
import '../../ui/widgets/before_after_slider.dart';
import '../widgets/combo_meter_badge.dart';
import '../widgets/zen_overdrive_vignette.dart';

class ColoringScreen extends StatefulWidget {
  final PixelArt art;

  const ColoringScreen({super.key, required this.art});

  @override
  State<ColoringScreen> createState() => _ColoringScreenState();
}

class _ColoringScreenState extends State<ColoringScreen>
    with TickerProviderStateMixin {
  double _cellSize = AppConfig.defaultCellSize;
  final TransformationController _transformController =
      TransformationController();
  final GlobalKey _repaintKey = GlobalKey();
  final GlobalKey<FillEffectsOverlayState> _fxKey = GlobalKey();
  // Per-cell "grow in" animation for tapped cells (strokes snap for perf).
  late final FillGrowController _growController = FillGrowController(
    widget.art.gridWidth,
  );
  late final AnimationController _growTicker;
  // Last cell painted (for the section-complete burst) and the highest combo
  // callout already shown this streak (so "Combo xN!" fires once per threshold).
  int _lastFillRow = 0;
  int _lastFillCol = 0;
  int _comboThresholdShown = 0;
  bool _isInOverdrive = false;
  bool _hasAwardedOverdriveBonus = false;
  Timer? _overdriveIdleTimer;
  late AnimationController _confettiController;
  late AnimationController _replayController;
  late AnimationController _gridFadeController;
  late AnimationController _zoomAnimController;
  // Section-complete shimmer sweep across the gem board (shader-driven).
  // Idles at 1.0 (= inactive in the shader); forward(from: 0) runs one sweep.
  late AnimationController _shimmerController;
  // Staged entrance for the completion HUD: scrim → card → trophy → content.
  // Idles at 1.0 (fully shown); forward(from: 0) plays the entrance.
  late AnimationController _hudController;
  late AnimationController _pulseController;
  late AnimationController _bombShakeController;
  Matrix4Tween? _zoomTween;
  List<(int, int)> _replayActions = [];
  int _replayIndex = 0;
  double _replaySpeed = 1.0;
  List<List<int>>? _savedGridState;
  bool _wasComplete = false;
  bool _sharingGif = false;
  // Completion HUD ("level complete" dialog). Starts dismissed so reopening an
  // already-finished artwork shows the artwork (with a reopen button) rather
  // than popping the dialog; a fresh completion flips it open.
  bool _hudDismissed = true;
  // Diamonds awarded for finishing this artwork (0 if it had already paid out);
  // shown in the completion HUD.
  int _lastDiamondAward = 0;
  // XP awarded for finishing this artwork; rolled up in the completion HUD.
  int _lastXpAward = 0;
  // Prevents replay tick race conditions while actively scrubbing.
  bool _isSeeking = false;
  bool _sidePanelOnLeft = false;
  bool get _isReplaying =>
      _replayController.isAnimating || _replayActions.isNotEmpty;
  // True once the player has watched an ad to double this completion's reward,
  // so the offer is shown only once per finish.
  bool _rewardDoubled = false;
  // Guard so rating prompt is displayed at most once per artwork completion session.
  bool _ratingPromptShownThisArtwork = false;
  LevelUpResult? _lastLevelUp;
  ColoringProvider? _coloringProvider;
  AppSettingsProvider? _settings;
  AdService? _adService;
  LocalStorageService? _storageService;
  DatabaseService? _databaseService;
  SoundService? _soundService;
  GalleryProvider? _galleryProvider;
  Size _viewerSize = Size.zero;
  // Toggled per gesture: a single-finger swipe that begins over a non-selected
  // cell pans the canvas; otherwise the finger paints (swipe-to-fill).
  final ValueNotifier<bool> _canvasPanNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<({Offset position, int row, int col})?> _loupeNotifier =
      ValueNotifier(null);
  final ValueNotifier<Offset> _tiltNotifier = ValueNotifier<Offset>(
    Offset.zero,
  );
  final DateTime _sessionStart = DateTime.now();
  int? _lastSelectedNumber;
  Timer? _autoMoveTimer;

  // Cached during active drag strokes to prevent rebuilding the entire
  // top bar and palette dozens of times per second mid-swipe.
  Widget? _cachedTopBar;
  int _lastTopBarBuildMs = 0;
  Widget? _cachedBottomSection;
  int _lastBottomSectionBuildMs = 0;

  // Coin bursts fly to the top bar's diamond chip, which pulses on arrival.
  final GlobalKey _diamondChipKey = GlobalKey();
  bool _diamondChipPulse = false;

  void _pulseDiamondChip() {
    if (!mounted) return;
    setState(() => _diamondChipPulse = true);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _diamondChipPulse = false);
    });
  }

  /// A coin burst that arcs into the diamond chip and pulses it on arrival.
  void _coinBurstToChip() {
    showCoinBurst(
      context,
      target: centerOfKey(_diamondChipKey),
      onArrive: _pulseDiamondChip,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _adjustCellSize(notify: false);
  }

  @override
  void initState() {
    super.initState();
    _confettiController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    _confettiController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        final provider = _coloringProvider;
        if (provider != null &&
            provider.currentArt?.id == widget.art.id &&
            provider.isComplete &&
            _hudDismissed) {
          setState(() {
            _hudDismissed = false;
          });
          _hudController.forward(from: 0);
          _maybeShowRatingOnCompletion();
        }
      }
    });
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
      value: 1.0,
    );
    _hudController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _bombShakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _replayController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
    _replayController.addListener(_onReplayTick);
    _replayController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {});
      }
    });
    // Drives the per-cell grow-in repaint; repeats only while cells animate.
    _growTicker =
        AnimationController(vsync: this, duration: const Duration(seconds: 1))
          ..addListener(() {
            _growController.handleTick(DateTime.now().millisecondsSinceEpoch);
            if (_growController.isEmpty) _growTicker.stop();
          });
    _growController.onRingRevealed = (ringIndex, cells, totalRings) {
      if (!mounted) return;
      final isBomb = _growController.activeWaveType == WaveFillType.bomb;

      // 1. Sparkle flourishes on newly revealed ring cells
      if (_settings?.fillEffectsEnabled ?? true) {
        final sampleColor = cells.isNotEmpty
            ? (_coloringProvider?.cellFillColor(
                    cells.first.$1,
                    cells.first.$2,
                  ) ??
                  AppStyle.primary)
            : AppStyle.primary;
        _fxKey.currentState?.spawnRingSparkles(
          cells,
          sampleColor,
          maxSparkles: isBomb ? 2 : 3,
        );
      }

      // 2. Ascending melodic chime as the wave expands
      if (_settings?.soundsEnabled ?? true) {
        final shouldPlaySound =
            totalRings <= 6 ||
            ringIndex % 2 == 0 ||
            ringIndex == totalRings - 1;
        if (shouldPlaySound) {
          final ratio = totalRings > 1 ? (ringIndex / (totalRings - 1)) : 0.0;
          final chimeRate = (isBomb ? 0.82 : 0.94) + ratio * 0.48;
          final soundService =
              _soundService ?? (mounted ? context.read<SoundService>() : null);
          soundService?.playComboChime(rate: chimeRate);
        }
      }

      // 3. Tactile haptic feedback on wave progression
      if (_settings?.hapticsEnabled ?? true) {
        if (ringIndex == 0) {
          if (isBomb) {
            _coloringProvider?.bombHaptic();
          } else {
            HapticFeedback.mediumImpact();
          }
        } else {
          HapticFeedback.selectionClick();
        }
      }
    };
    _gridFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _zoomAnimController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 300),
        )..addListener(() {
          final tween = _zoomTween;
          if (tween == null) return;
          _transformController.value = tween.evaluate(
            CurvedAnimation(
              parent: _zoomAnimController,
              curve: Curves.easeOutCubic,
            ),
          );
        });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<ColoringProvider>();
      _storageService = context.read<LocalStorageService>();
      _databaseService = context.read<DatabaseService>();
      _galleryProvider = context.read<GalleryProvider>();
      final soundService = context.read<SoundService>();
      _soundService = soundService;
      _settings = context.read<AppSettingsProvider>()
        ..addListener(_onSettingsChanged);
      _adService = context.read<AdService>();

      // loadArt awaits any save still encoding on its worker isolate before
      // reading storage (quick exit-and-reopen must not restore stale
      // progress); everything below reads the freshly loaded state.
      try {
        await provider.loadArt(widget.art);
      } catch (e, stack) {
        debugPrint('Error loading artwork: $e\n$stack');
      }
      if (!mounted) return;
      _adjustCellSize();
      _transformController.value = Matrix4.identity();
      // Clear any carry-over from the previously opened artwork.
      _confettiController.reset();
      _wasComplete = provider.isComplete;
      _gridFadeController.value = _wasComplete ? 1.0 : 0.0;
      // Preload the session-exit interstitial and the "next artwork"
      // rewarded interstitial; the capping logic decides later what shows.
      if (!(_settings?.shouldRemoveAds ?? false)) {
        _adService!
          ..loadInterstitialAd()
          ..preloadRewardedInterstitial();
      }
      _coloringProvider = provider
        ..addListener(_onProviderChanged)
        ..onCellFilledCorrectly = () {
          if (_settings?.soundsEnabled ?? true) {
            soundService.playFlavorTap(
              style: FlavorConfig.current.cellStyle,
              userSoundType: _settings?.soundType,
              streak: provider.consecutiveFills,
            );
          }
          if (!provider.isStroking) {
            _scheduleAutoMoveToNextHintedCell();
          }
        }
        ..onSectionCompleted = () {
          if (_settings?.soundsEnabled ?? true) {
            soundService.playNumberClear();
          }
          if (_settings?.hapticsEnabled ?? true) {
            _playSectionCompletedHaptic();
          }
          // Celebrate a finished color with a bigger sparkle at the last cell
          // and one shimmer sweep across all placed gems.
          if (_settings?.fillEffectsEnabled ?? true) {
            final color =
                provider.cellFillColor(_lastFillRow, _lastFillCol) ??
                Colors.amber;
            _fxKey.currentState?.spawnBurst(_lastFillRow, _lastFillCol, color);
            _shimmerController.forward(from: 0);
          }
        }
        ..onCellFilledAt = _onCellFilledAt
        ..onWrongTap = (row, col) {
          // Break combo streak and exit Zen Overdrive mode immediately
          if (_isInOverdrive) {
            _isInOverdrive = false;
            _hasAwardedOverdriveBonus = false;
            _fxKey.currentState?.setOverdrive(false);
            _overdriveIdleTimer?.cancel();
            if (mounted) setState(() {});
          } else {
            _hasAwardedOverdriveBonus = false;
          }
          // Gentle "not this one": shake + soft thud (haptic fires in the
          // provider alongside the fill haptics).
          if (_settings?.fillEffectsEnabled ?? true) {
            _fxKey.currentState?.spawnWrong(row, col);
          }
          if (_settings?.soundsEnabled ?? true) {
            soundService.playWrongTap();
          }
        }
        ..onBombExploded = (row, col) {
          if (_settings?.hapticsEnabled ?? true) {
            provider.bombHaptic();
          }
        }
        ..onWaveFill = (centerRow, centerCol, rings, type) {
          _onWaveFill(centerRow, centerCol, rings, type);
        };
      _maybeShowLongPressTip();
      // Fire enter event after art is fully loaded so progress_pct is accurate.
      AnalyticsService().logArtworkEntered(
        artId: widget.art.id,
        category: widget.art.category,
        title: widget.art.name,
        flavor: currentFlavor.name,
        existingProgressPct: (provider.progress * 100).round(),
      );
      if (mounted) setState(() {});
    });
  }

  /// Spawns a joyful flourish at a just-filled cell. Single taps/hints get the
  /// full effect; mid-stroke fills get a throttled lighter version. Combo
  /// callouts fire once each time the streak crosses a threshold.
  void _onCellFilledAt(int row, int col) {
    if (!(_settings?.fillEffectsEnabled ?? true)) return;
    final provider = _coloringProvider;
    if (provider == null) return;
    _lastFillRow = row;
    _lastFillCol = col;
    final color = provider.cellFillColor(row, col) ?? AppStyle.primary;
    final combo = provider.consecutiveFills;
    final stroking = provider.isStroking;
    // The grid animates every fill itself now (gem: shader settle/glint;
    // flat: grow + afterglow), so the overlay never adds its own cell pop —
    // it would be double feedback. Strokes keep the throttled sparkle trail.
    _fxKey.currentState?.spawn(
      row,
      col,
      color,
      full: !stroking,
      combo: combo,
      pop: false,
    );

    // Register every fill's timestamp: it drives the tap grow and afterglow
    // on the flat grid, and the shader's settle/glint/wave-stagger in gem
    // mode. Stroke registration is safe now — stroke rebuilds are coalesced
    // per frame and the registry is capped, unlike the per-cell rebuild storm
    // that originally forced strokes to snap.
    _growController.add(row, col, DateTime.now().millisecondsSinceEpoch);
    if (!_growTicker.isAnimating) _growTicker.repeat();

    // Combo callouts: fire once per crossed threshold; reset when the streak
    // drops back below what we last announced.
    if (combo < _comboThresholdShown) {
      _comboThresholdShown = 0;
      _hasAwardedOverdriveBonus = false;
    }
    for (final threshold in AppConstants.comboThresholds) {
      if (combo >= threshold && threshold > _comboThresholdShown) {
        _comboThresholdShown = threshold;
        _fxKey.currentState?.spawnComboText(row, col, combo);
        // Escalating chime + buzz: each tier one step higher/stronger.
        final tier = AppConstants.comboThresholds.indexOf(threshold);
        if (_settings?.soundsEnabled ?? true) {
          context.read<SoundService>().playComboChime(rate: 1.0 + tier * 0.12);
        }
        if (_settings?.hapticsEnabled ?? true) {
          provider.comboHaptic(tier);
        }
      }
    }

    // Zen Overdrive (triggered at combo >= 30):
    // Shimmering chromatic edge vignette, upgraded prismatic particle sparkles,
    // bonus diamonds reward (+5 Diamonds), and heavy dopamine sound/haptic.
    if (combo >= AppConstants.zenOverdriveComboThreshold) {
      final wasOverdrive = _isInOverdrive;
      _isInOverdrive = true;
      _fxKey.currentState?.setOverdrive(true);
      _resetOverdriveIdleTimer();

      if (!wasOverdrive) {
        // Triumphant entry fanfare & micro-dopamine currency grant
        if (!_hasAwardedOverdriveBonus) {
          _hasAwardedOverdriveBonus = true;
          _fxKey.currentState?.spawnOverdriveBanner(
            row,
            col,
            bonusDiamonds: AppConstants.zenOverdriveBonusDiamonds,
          );
          context.read<AppSettingsProvider>().addDiamonds(
            AppConstants.zenOverdriveBonusDiamonds,
            source: 'zen_overdrive',
          );
        }
        if (_settings?.soundsEnabled ?? true) {
          context.read<SoundService>().playComboChime(rate: 1.6);
        }
        if (_settings?.hapticsEnabled ?? true) {
          HapticFeedback.heavyImpact();
        }
        if (mounted) setState(() {});
      }
    } else if (_isInOverdrive) {
      _isInOverdrive = false;
      _fxKey.currentState?.setOverdrive(false);
      _overdriveIdleTimer?.cancel();
      if (mounted) setState(() {});
    }
  }

  void _resetOverdriveIdleTimer() {
    _overdriveIdleTimer?.cancel();
    _overdriveIdleTimer = Timer(const Duration(milliseconds: 4500), () {
      if (mounted && _isInOverdrive) {
        setState(() {
          _isInOverdrive = false;
          _fxKey.currentState?.setOverdrive(false);
        });
      }
    });
  }

  /// Triggers a dynamic wave animation across the grid when Bomb or Fill is used.
  void _onWaveFill(
    int centerRow,
    int centerCol,
    List<List<(int r, int c)>> rings,
    WaveFillType type,
  ) {
    if (rings.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final isBomb = type == WaveFillType.bomb;
    final delay = isBomb
        ? AppConstants.bombWaveRingDelayMs
        : AppConstants.wandWaveRingDelayMs;

    _growController.addWave(rings, nowMs, ringDelayMs: delay, type: type);
    if (!_growTicker.isAnimating) _growTicker.repeat();

    if (_settings?.fillEffectsEnabled ?? true) {
      final color =
          _coloringProvider?.cellFillColor(centerRow, centerCol) ??
          (isBomb ? const Color(0xFFFF5252) : AppStyle.primary);
      if (isBomb) {
        _fxKey.currentState?.spawnBombExplosion(centerRow, centerCol, color);
        _bombShakeController.forward(from: 0.0);
      } else {
        _fxKey.currentState?.spawnRingSparkles(
          rings.first,
          color,
          maxSparkles: 4,
        );
      }
    }

    if (_settings?.soundsEnabled ?? true) {
      final soundService =
          _soundService ?? (mounted ? context.read<SoundService>() : null);
      if (isBomb) {
        soundService?.playComboChime(rate: 0.76);
      } else {
        soundService?.playBubblePop();
      }
    }
  }

  /// Reacts to provider events: achievement unlocks and the
  /// incomplete -> complete transition (grid fade + interstitial preload).
  void _onProviderChanged() {
    final provider = _coloringProvider;
    if (provider == null || !mounted) return;

    final settings =
        _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
    if (settings == null) return;

    final unlocked = provider.lastUnlockedAchievement;
    if (unlocked != null) {
      provider.clearLastUnlockedAchievement();
      // Award achievement diamonds silently without showing a popup dialog.
      settings.addDiamonds(AppConstants.diamondsPerAchievement);
    }

    _checkMilestones(provider, settings);

    if (provider.selectedNumber != _lastSelectedNumber) {
      final prevNumber = _lastSelectedNumber;
      _lastSelectedNumber = provider.selectedNumber;
      if (prevNumber != null && !provider.isComplete && !provider.isStroking) {
        _scheduleAutoMoveToNextHintedCell(
          delay: const Duration(milliseconds: 120),
        );
      }
    }

    if (provider.isComplete && !_wasComplete) {
      _wasComplete = true;
      if (settings.hapticsEnabled) {
        provider.victoryHaptic();
      }
      _saveArtwork(context, provider);

      void startCelebration() {
        if (!mounted) return;
        final gallery =
            _galleryProvider ??
            (mounted ? context.read<GalleryProvider>() : null);
        if (gallery == null) return;
        if (!gallery.isCompleted(widget.art.id)) {
          gallery.markCompleted(widget.art.id);
        }
        final isDaily = gallery.dailyArt?.id == widget.art.id;
        final awarded = settings.awardCompletionDiamonds(
          widget.art.id,
          isDaily: isDaily,
        );
        // Award XP for the finished piece and track lifetime cells; a level-up
        // celebrates after the completion HUD appears.
        final cells = provider.filledCellCount;
        settings.addLifetimeCells(cells);
        final xpEarned =
            cells * AppConstants.xpPerCell + AppConstants.xpPerCompletion;
        final levelUp = settings.addXp(xpEarned);
        if (levelUp.leveledUp) {
          _lastLevelUp = levelUp;
        } else {
          _lastLevelUp = null;
        }
        setState(() {
          _lastDiamondAward = awarded;
          _lastXpAward = xpEarned;
          _rewardDoubled = false;
          _hudDismissed = true;
        });
        _gridFadeController.forward();
        if (_settings?.soundsEnabled ?? true) {
          context.read<SoundService>().playComboChime(rate: 1.25);
        }
        _confettiController.forward(from: 0);

        // Auto-sync completed artwork, newly earned diamonds, streak, and XP to Firestore
        try {
          final uid = AuthService().uid;
          if (uid != null) {
            final storage =
                _storageService ??
                (mounted ? context.read<LocalStorageService>() : null);
            if (storage != null) {
              CloudSyncService().syncUserData(
                userId: uid,
                storage: storage,
                settingsProvider: settings,
                galleryProvider: gallery,
              );
            }
          }
        } catch (_) {}
      }

      // First ensure artwork is shown completely on screen (fitted), then start celebration animation.
      final isZoomed = !_transformController.value.isIdentity();
      if (isZoomed) {
        _animateZoomTo(Matrix4.identity(), onComplete: startCelebration);
      } else {
        startCelebration();
      }
    } else if (!provider.isComplete && _wasComplete) {
      _wasComplete = false;
      _gridFadeController.value = 0;
    }
  }

  /// Grants the mid-progress milestone gifts (30% → a bomb, 65% → diamonds) the
  /// first time each threshold is reached. Rewards land with lightweight,
  /// non-blocking feedback (a brief snackbar, plus a coin burst for diamonds) —
  /// no modal dialog, so coloring is never interrupted. 100% is celebrated by
  /// the completion HUD.
  void _checkMilestones(
    ColoringProvider provider,
    AppSettingsProvider settings,
  ) {
    if (provider.claimMilestone(30)) {
      provider.addBombs(AppConstants.milestone30Bomb);
      AnalyticsService().logMilestoneClaimed(
        artId: widget.art.id,
        percent: 30,
        title: widget.art.name,
      );
      // Same visual payoff class as the 65% milestone — a burst at the last
      // painted cell — so the first milestone doesn't feel like a mere toast.
      _fxKey.currentState?.spawnBurst(
        _lastFillRow,
        _lastFillCol,
        const Color(0xFFFF9D2E),
      );
      _showInfoSnack(
        'Milestone reached · +${AppConstants.milestone30Bomb} Bomb',
      );
    }
    if (provider.claimMilestone(65)) {
      settings.addDiamonds(AppConstants.milestone65Diamonds);
      AnalyticsService().logMilestoneClaimed(
        artId: widget.art.id,
        percent: 65,
        title: widget.art.name,
      );
      _coinBurstToChip();
      _showInfoSnack(
        'Milestone reached · +${AppConstants.milestone65Diamonds} 💎',
      );
    }
  }

  /// Wand credits from IAP land in storage via AppSettingsProvider; pull them
  /// into the live provider so the toolbar count updates immediately.
  void _onSettingsChanged() {
    _coloringProvider?.syncWandsFromStorage();
  }

  /// Surfaces the otherwise-hidden long-press color preview, once ever.
  void _maybeShowLongPressTip() {
    final storage =
        _storageService ??
        (mounted ? context.read<LocalStorageService>() : null);
    if (storage == null) return;
    const key = 'tip_longpress_shown';
    if (storage.getBool(key)) return;
    storage.setBool(key, true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) {
        _showInfoSnack('Tip: long-press any cell to preview its color');
      }
    });
  }

  int get _sessionProgressPct =>
      ((_coloringProvider?.progress ?? 0) * 100).round();

  /// Leaving a coloring session is the one interruption point users accept.
  /// AdService applies the caps (min session length or progress, cooldown,
  /// session/day ceilings, first session, recent rewarded); this just reports
  /// the session.
  void _maybeShowExitInterstitial() {
    final adService = _adService;
    if (adService == null || (_settings?.shouldRemoveAds ?? true)) return;
    final session = DateTime.now().difference(_sessionStart);
    if (adService.canShowSessionInterstitial(
      session,
      progressPct: _sessionProgressPct,
    )) {
      adService.showInterstitialAd();
    }
  }

  /// "Next artwork" ad slot: prefer a rewarded interstitial (+diamonds,
  /// opt-out, higher eCPM) over the plain exit interstitial — it converts the
  /// tax into a gift. Falls back to the interstitial when no rewarded
  /// interstitial is configured/loaded; both share the same pacing pool.
  void _maybeShowNextArtAd() {
    final adService = _adService;
    final settings = _settings;
    if (adService == null || (settings?.shouldRemoveAds ?? true)) return;
    final session = DateTime.now().difference(_sessionStart);
    if (adService.canShowRewardedInterstitial(
      session,
      progressPct: _sessionProgressPct,
    )) {
      final amount = RemoteConfigService().nextArtRewardDiamonds;
      adService.showRewardedInterstitialAd(
        placement: 'next_art',
        onRewarded: () => settings?.addDiamonds(amount),
      );
    } else {
      _maybeShowExitInterstitial();
    }
  }

  bool _useSidePanelLayout(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 760 && size.width > size.height;
  }

  double _sidePanelWidth(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final hinge = Responsive.hingeBounds(context);
    if (hinge != null && hinge.height > hinge.width) {
      return (screenWidth - hinge.right).clamp(240.0, 460.0);
    }
    return screenWidth >= 1100 ? 320.0 : 264.0;
  }

  void _adjustCellSize({bool notify = true}) {
    final screenSize = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final useSidePanel = _useSidePanelLayout(context);
    final availableWidth = useSidePanel
        ? screenSize.width - _sidePanelWidth(context) - 24
        : screenSize.width - 20;
    // Top bar (~75) + compact bottom (~165) in portrait; single-row top header
    // bar (~56) above canvas in landscape side-panel mode.
    final availableHeight =
        screenSize.height - pad.top - pad.bottom - (useSidePanel ? 76 : 175);
    if (availableWidth <= 0 ||
        availableHeight <= 0 ||
        widget.art.gridWidth <= 0 ||
        widget.art.gridHeight <= 0) {
      return;
    }
    final fromW = availableWidth / widget.art.gridWidth;
    final fromH = availableHeight / widget.art.gridHeight;
    final cell = fromW < fromH ? fromW : fromH;
    var nextCellSize = cell.clamp(AppConfig.minCellSize, AppConfig.maxCellSize);
    if (!nextCellSize.isFinite) nextCellSize = AppConfig.defaultCellSize;
    if (_cellSize == nextCellSize) return;
    _cellSize = nextCellSize;
    if (notify && mounted) setState(() {});
  }

  @override
  void dispose() {
    final provider = _coloringProvider;
    // Only detach the shared-provider callbacks if this screen still owns it.
    // "Next Artwork" uses pushReplacement, which rebinds these to the new
    // screen BEFORE this old one is disposed — clearing them unconditionally
    // would kill the next artwork's fill effects / sound / section haptics.
    // (The per-instance listener is always safe to remove.)
    if (provider != null && provider.currentArt?.id == widget.art.id) {
      final sessionSeconds = DateTime.now().difference(_sessionStart).inSeconds;
      final progressPct = (provider.progress * 100).round();
      // Core retention signal: how long the session ran, how far it got,
      // and whether the artwork was finished.
      AnalyticsService().logSessionEnd(
        artId: widget.art.id,
        title: widget.art.name,
        seconds: sessionSeconds,
        progressPct: progressPct,
        completed: provider.isComplete,
        flavor: currentFlavor.name,
        exitReason: provider.isComplete ? 'completed' : 'back',
      );
      AnalyticsService().logArtworkExited(
        artId: widget.art.id,
        title: widget.art.name,
        seconds: sessionSeconds,
        progressPct: progressPct,
        exitReason: provider.isComplete ? 'completed' : 'back',
        flavor: currentFlavor.name,
      );
      provider.onCellFilledCorrectly = null;
      provider.onSectionCompleted = null;
      provider.onCellFilledAt = null;
      provider.onWrongTap = null;
      provider.onBombExploded = null;
      provider.onWaveFill = null;
    }
    if (_savedGridState != null) {
      _coloringProvider?.restoreGridState(_savedGridState!);
      _savedGridState = null;
    }
    _autoMoveTimer?.cancel();
    _overdriveIdleTimer?.cancel();
    _coloringProvider?.setReplaying(false);
    // Flush any pending debounced autosave so the last few strokes before
    // leaving are never lost (e.g. a quick back-press after painting).
    _coloringProvider?.saveProgress();
    _soundService?.stopAmbient();
    _coloringProvider?.removeListener(_onProviderChanged);
    _settings?.removeListener(_onSettingsChanged);
    _transformController.dispose();
    _confettiController.dispose();
    _replayController.dispose();
    _gridFadeController.dispose();
    _zoomAnimController.dispose();
    _shimmerController.dispose();
    _hudController.dispose();
    _pulseController.dispose();
    _bombShakeController.dispose();
    _growTicker.dispose();
    _growController.dispose();
    _canvasPanNotifier.dispose();
    _loupeNotifier.dispose();
    _tiltNotifier.dispose();
    _MiniMapPainter.releaseCache();
    super.dispose();
  }

  void _playSectionCompletedHaptic() async {
    await HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 100));
    await HapticFeedback.lightImpact();
  }

  void _animateZoomTo(Matrix4 target, {VoidCallback? onComplete}) {
    _zoomTween = Matrix4Tween(
      begin: _transformController.value.clone(),
      end: target,
    );
    if (onComplete != null) {
      late AnimationStatusListener listener;
      listener = (status) {
        if (status == AnimationStatus.completed) {
          _zoomAnimController.removeStatusListener(listener);
          onComplete();
        }
      };
      _zoomAnimController.addStatusListener(listener);
    }
    _zoomAnimController.forward(from: 0);
  }

  /// Zooms by [factor] keeping the viewport center fixed. A factor of 0
  /// resets to the fitted view.
  void _zoomBy(double factor) {
    if (_viewerSize == Size.zero) return;
    if (factor == 0) {
      _animateZoomTo(Matrix4.identity());
      return;
    }
    final current = _transformController.value.getMaxScaleOnAxis();
    final next = (current * factor)
        .clamp(1.0, max(4.0, 28.0 / _cellSize))
        .toDouble();
    final center = Offset(_viewerSize.width / 2, _viewerSize.height / 2);
    final scene = _transformController.toScene(center);
    _animateZoomTo(
      Matrix4.identity()
        ..translateByDouble(
          center.dx - next * scene.dx,
          center.dy - next * scene.dy,
          0,
          1,
        )
        ..scaleByDouble(next, next, next, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild scoping: the root deliberately does NOT listen to the coloring
    // provider — every fill used to rebuild the entire screen (toolbar,
    // palette list, banner, viewer shell) per tap. Instead, each region that
    // genuinely changes per fill wraps itself in a scoped ListenableBuilder,
    // and the static shells (gradient, InteractiveViewer, effect overlays,
    // confetti) are built once. Settings changes are rare, so a plain watch
    // is fine for them.
    final provider = context.read<ColoringProvider>();
    final settings = context.watch<AppSettingsProvider>();

    final statusBarHeight = MediaQuery.of(context).padding.top;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final flavor = FlavorConfig.current;
    final useSidePanel = _useSidePanelLayout(context);

    return PopScope(
      canPop: !_isReplaying,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          if (_savedGridState != null) {
            provider.restoreGridState(_savedGridState!);
            _savedGridState = null;
          }
          provider.setReplaying(false);
          provider.saveProgress();
          if (provider.isComplete) {
            _saveArtwork(context, provider);
          }
          _maybeShowExitInterstitial();
        } else if (_isReplaying) {
          _replayController.stop();
          _replayController.reset();
          _finishReplay();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [const Color(0xFF14141F), const Color(0xFF0F0F16)]
                    : [const Color(0xFFF9F9FB), const Color(0xFFECEFF1)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Builder(
              builder: (context) {
                final topBarWidget = ListenableBuilder(
                  listenable: provider,
                  builder: (context, _) {
                    final isComplete =
                        provider.currentArt?.id == widget.art.id &&
                        provider.isComplete;
                    final now = DateTime.now().millisecondsSinceEpoch;
                    if (provider.isStroking &&
                        _cachedTopBar != null &&
                        now - _lastTopBarBuildMs < 250) {
                      return AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: 0.18,
                        child: IgnorePointer(child: _cachedTopBar!),
                      );
                    }
                    _lastTopBarBuildMs = now;
                    _cachedTopBar = _buildTopBar(context, provider, isComplete);
                    return AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: provider.isStroking ? 0.18 : 1.0,
                      child: IgnorePointer(
                        ignoring: provider.isStroking,
                        child: _cachedTopBar!,
                      ),
                    );
                  },
                );

                final canvasStack = Stack(
                  children: [
                    _buildGrid(provider, settings),

                    // Breathing highlight on the next fillable cell — its own tiny
                    // layer so the animation never repaints the grid.
                    ListenableBuilder(
                      listenable: provider,
                      builder: (context, _) {
                        final show =
                            provider.currentArt?.id == widget.art.id &&
                            !provider.isComplete &&
                            !provider.isEraseMode &&
                            !_isReplaying;
                        return Positioned.fill(
                          child: NextCellPulse(
                            transformController: _transformController,
                            cellSize: _cellSize,
                            viewerSize: _viewerSize,
                            gridWidth: widget.art.gridWidth,
                            gridHeight: widget.art.gridHeight,
                            cell: show ? provider.nextFillable : null,
                          ),
                        );
                      },
                    ),

                    // Joyful fill effects, layered directly above the grid and
                    // glued to cells via the shared transform.
                    if (settings.fillEffectsEnabled)
                      Positioned.fill(
                        child: FillEffectsOverlay(
                          key: _fxKey,
                          transformController: _transformController,
                          cellSize: _cellSize,
                          viewerSize: _viewerSize,
                          gridWidth: widget.art.gridWidth,
                          gridHeight: widget.art.gridHeight,
                          tiltNotifier: _tiltNotifier,
                          particleStyle: settings.particleStyle,
                        ),
                      ),

                    // Glowing chromatic edge vignette active during Zen Overdrive mode
                    Positioned.fill(
                      child: ZenOverdriveVignette(active: _isInOverdrive),
                    ),

                    // 1. Top Bar (Overlay in portrait/compact mode only; sits above
                    // the canvas in side-panel mode so it never overlaps the art).
                    if (!useSidePanel)
                      Positioned(
                        top: statusBarHeight + 6,
                        left: 12,
                        right: 12,
                        child: topBarWidget,
                      ),

                    // 2. Mini Preview in Top Left (portrait/compact mode; lives inside
                    // the side panel on wide landscape screens).
                    if (!useSidePanel)
                      Positioned(
                        top: statusBarHeight + 74,
                        left: 12,
                        child: ListenableBuilder(
                          listenable: provider,
                          builder: (context, _) {
                            if (provider.currentArt?.id != widget.art.id ||
                                _isReplaying) {
                              return const SizedBox.shrink();
                            }
                            return AnimatedOpacity(
                              duration: const Duration(milliseconds: 200),
                              opacity: provider.isStroking ? 0.18 : 1.0,
                              child: IgnorePointer(
                                ignoring: provider.isStroking,
                                child: _buildMiniMap(provider, isDark),
                              ),
                            );
                          },
                        ),
                      ),

                    // 3. Floating HUD Combo Meter Badge
                    Positioned(
                      top: useSidePanel ? 12 : statusBarHeight + 74,
                      right: 12,
                      child: ListenableBuilder(
                        listenable: provider,
                        builder: (context, _) {
                          if (provider.currentArt?.id != widget.art.id ||
                              _isReplaying) {
                            return const SizedBox.shrink();
                          }
                          return ComboMeterBadge(
                            combo: provider.consecutiveFills,
                            isOverdrive: _isInOverdrive,
                          );
                        },
                      ),
                    ),

                    ListenableBuilder(
                      listenable: provider,
                      builder: (context, _) {
                        if (_isReplaying) return const SizedBox.shrink();
                        return _buildModePill(provider);
                      },
                    ),

                    // 3. Floating Magnifier Loupe above touch point while painting
                    ValueListenableBuilder<
                      ({Offset position, int row, int col})?
                    >(
                      valueListenable: _loupeNotifier,
                      builder: (context, loupeData, _) {
                        if (loupeData == null ||
                            !settings.magnifierEnabled ||
                            _isReplaying ||
                            provider.isComplete) {
                          return const SizedBox.shrink();
                        }
                        return MagnifierLoupe(
                          art: widget.art,
                          filledGrid: provider.filledGrid,
                          filledColors: provider.filledColors,
                          selectedNumber: provider.selectedNumber,
                          touchPosition: loupeData.position,
                          targetRow: loupeData.row,
                          targetCol: loupeData.col,
                          isDark: isDark,
                          primaryColor: flavor.primary,
                        );
                      },
                    ),

                    ConfettiOverlay(
                      animation: _confettiController,
                      seed: widget.art.id.hashCode,
                    ),

                    // 4. Bottom Section: the toolbar/palette/banner while there's
                    // still something to color. Once complete it gives way to the
                    // completion HUD (and a reopen button when that's dismissed).
                    ListenableBuilder(
                      listenable: provider,
                      builder: (context, _) {
                        // The provider is app-scoped and loadArt runs post-frame, so
                        // the first frame still carries the PREVIOUS artwork's
                        // state. Never let stale completion trigger confetti or the
                        // completion UI for this art.
                        final isComplete =
                            provider.currentArt?.id == widget.art.id &&
                            provider.isComplete;
                        if (_replayController.isAnimating ||
                            _replayActions.isNotEmpty) {
                          return _buildReplayControls();
                        }
                        if (!isComplete) {
                          if (useSidePanel) {
                            return const SizedBox.shrink();
                          }
                          final now = DateTime.now().millisecondsSinceEpoch;
                          if (provider.isStroking &&
                              _cachedBottomSection != null &&
                              now - _lastBottomSectionBuildMs < 250) {
                            return _cachedBottomSection!;
                          }
                          _lastBottomSectionBuildMs = now;
                          _cachedBottomSection = Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: _buildBottomSection(
                              context,
                              provider,
                              settings,
                            ),
                          );
                          return _cachedBottomSection!;
                        }
                        if (_confettiController.isAnimating) {
                          return const SizedBox.shrink();
                        }
                        return _hudDismissed
                            ? _buildReopenOptionsButton()
                            : _buildCompletionHud(provider);
                      },
                    ),
                  ],
                );

                if (!useSidePanel) return canvasStack;

                final mainPane = Expanded(
                  child: Column(
                    children: [
                      SafeArea(
                        bottom: false,
                        left: !_sidePanelOnLeft,
                        right: _sidePanelOnLeft,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
                          child: topBarWidget,
                        ),
                      ),
                      Expanded(child: canvasStack),
                    ],
                  ),
                );

                final sidePanel = ListenableBuilder(
                  listenable: provider,
                  builder: (context, _) {
                    final isComplete =
                        provider.currentArt?.id == widget.art.id &&
                        provider.isComplete;
                    if (isComplete ||
                        _isReplaying ||
                        _replayController.isAnimating ||
                        _replayActions.isNotEmpty) {
                      return const SizedBox.shrink();
                    }
                    return _buildSidePanel(context, provider, settings);
                  },
                );

                return Row(
                  children: _sidePanelOnLeft
                      ? [sidePanel, mainPane]
                      : [mainPane, sidePanel],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMiniMap(ColoringProvider provider, bool isDark) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: isDark ? Colors.black.withAlpha(120) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(30) : const Color(0xFF80DEEA),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(15),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        // The aspect box keeps non-square (portrait/landscape) artworks from
        // stretching to fill the square minimap chrome.
        child: Center(
          child: AspectRatio(
            aspectRatio: widget.art.gridWidth / widget.art.gridHeight,
            // Two layers so a pinch/pan frame repaints only the viewport
            // rectangle: the base map (every cell) repaints only when fill
            // state actually changes (fillVersion), behind its own
            // RepaintBoundary.
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _MiniMapPainter(
                      art: widget.art,
                      filledGrid: provider.filledGrid,
                      filledColors: provider.filledColors,
                      fillVersion: provider.fillVersion,
                      changesSince: provider.changesSince,
                      isStroking: provider.isStroking,
                    ),
                  ),
                ),
                ValueListenableBuilder<Matrix4>(
                  valueListenable: _transformController,
                  builder: (context, transform, _) {
                    final viewportRect = _calculateViewportRect(
                      transform,
                      _viewerSize,
                      _cellSize,
                      widget.art,
                    );
                    return CustomPaint(
                      painter: _MiniMapViewportPainter(
                        viewportRect: viewportRect,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Offers a rewarded ad that doubles this completion's diamond payout (adds
  /// the base award a second time). Fires once per finish.
  void _watchAdToDouble(int baseAward) {
    final adService =
        _adService ?? (mounted ? context.read<AdService>() : null);
    final settings =
        _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
    if (adService == null || settings == null) return;
    void grant() {
      settings.addDiamonds(baseAward);
      if (mounted) {
        setState(() {
          _lastDiamondAward = _lastDiamondAward * 2;
          _rewardDoubled = true;
        });
      }
      _coinBurstToChip();
      _showInfoSnack('Reward doubled! +$baseAward diamonds');
      try {
        final uid = AuthService().uid;
        if (uid != null) {
          final storage =
              _storageService ??
              (mounted ? context.read<LocalStorageService>() : null);
          if (storage != null) {
            CloudSyncService().syncUserData(
              userId: uid,
              storage: storage,
              settingsProvider: settings,
            );
          }
        }
      } catch (_) {}
    }

    if (AppConfig.disableAds || !AppConfig.showAds) {
      grant(); // Simulated ad in dev/no-ads builds.
      return;
    }
    adService.showRewardedAd(
      placement: 'double_reward',
      onRewarded: grant,
      onUnavailable: () =>
          _showInfoSnack('No ad available right now — try again later.'),
    );
  }

  /// Clear feedback that a destructive/special mode is active — the toolbar
  /// label alone is easy to miss.
  Widget _buildModePill(ColoringProvider provider) {
    final active =
        provider.isEraseMode ||
        provider.isMagicWandMode ||
        provider.isBombMode ||
        provider.brushSize > 1;
    final Color color;
    final IconData icon;
    final String text;
    if (provider.isEraseMode) {
      color = const Color(0xFFFF6B6B);
      icon = Icons.cleaning_services;
      text = 'Eraser on';
    } else if (provider.isBombMode) {
      color = Colors.black87;
      icon = Icons.bolt;
      text = 'Bomb mode: tap an area to explode';
    } else if (provider.isMagicWandMode) {
      color = const Color(0xFF9C27B0);
      icon = Icons.auto_fix_high_rounded;
      text = 'Magic wand: tap an area';
    } else {
      color = const Color(0xFFE91E63);
      icon = Icons.grid_view_rounded;
      text = 'Multi-cell mode (3x3)';
    }
    final statusBarHeight = MediaQuery.of(context).padding.top;
    return Positioned(
      top: statusBarHeight + 104,
      left: 0,
      right: 0,
      child: Center(
        // Pop in/out (and morph between modes) instead of snapping.
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(scale: anim, child: child),
          ),
          child: !active
              ? const SizedBox.shrink(key: ValueKey('pill-off'))
              : Container(
                  key: ValueKey(text),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  /// True when this canvas holds one tile of a split artwork rather than a
  /// standalone piece.
  bool get _isPart => SplitArt.isPartId(widget.art.id);

  /// Suggests another piece to color right after finishing one. For a split
  /// part that's the next unfinished sibling tile; when none remain, pop back
  /// to the part picker so it can play the merge reveal.
  void _openNextArt() {
    final gallery =
        _galleryProvider ?? (mounted ? context.read<GalleryProvider>() : null);
    if (gallery == null) return;
    if (_isPart) {
      final parentId = SplitArt.parentIdOf(widget.art.id);
      final partIndex = SplitArt.partIndexOf(widget.art.id) ?? 0;
      PixelArt? parent;
      for (final a in gallery.catalog) {
        if (a.id == parentId) {
          parent = a;
          break;
        }
      }
      // validSplit mirrors the guard every other partOf call site has —
      // partOf's own checks are asserts, which compile out in release.
      if (parent != null && SplitArt.validSplit(parent)) {
        for (int step = 1; step < parent.partCount; step++) {
          final i = (partIndex + step) % parent.partCount;
          if (gallery.partProgressPercent(parent, i) < 100) {
            _maybeShowNextArtAd();
            Navigator.pushReplacement(
              context,
              fadeThroughRoute(
                ColoringScreen(art: SplitArt.partOf(parent, i)),
                name: 'coloring',
              ),
            );
            return;
          }
        }
      }
      Navigator.pop(context);
      return;
    }
    final settings =
        _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
    if (settings == null) return;
    final candidates = gallery.catalog
        .where(
          (a) =>
              a.id != widget.art.id &&
              !gallery.isCompleted(a.id) &&
              gallery.isUnlocked(a, settings.isProUser),
        )
        .toList();
    if (candidates.isEmpty) {
      _showInfoSnack('You have completed everything — amazing!');
      return;
    }
    final next = candidates.firstWhere(
      (a) => a.category == widget.art.category,
      orElse: () => candidates.first,
    );
    // pushReplacement bypasses PopScope, so cover this exit path too.
    _maybeShowNextArtAd();
    // Keep remote artworks playable even if their Firestore doc vanishes.
    gallery.noteArtworkOpened(next);
    if (next.isSplit && SplitArt.validSplit(next)) {
      Navigator.pushReplacement(
        context,
        fadeThroughRoute(
          PartSelectionScreen(parent: next),
          name: 'part_selection',
        ),
      );
      return;
    }
    Navigator.pushReplacement(
      context,
      fadeThroughRoute(ColoringScreen(art: next), name: 'coloring'),
    );
  }

  /// The "level complete" HUD: a centered card over a dimmed scrim with the
  /// celebration summary plus Replay / Share / Share GIF / Next actions.
  /// A slice of the HUD entrance timeline.
  Animation<double> _hudStage(
    double begin,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) {
    return CurvedAnimation(
      parent: _hudController,
      curve: Interval(begin, end, curve: curve),
    );
  }

  /// Fade + rise for HUD content rows, staggered by [slot].
  Widget _hudReveal(int slot, Widget child) {
    final anim = _hudStage(
      (0.35 + slot * 0.07).clamp(0.0, 0.9),
      (0.60 + slot * 0.07).clamp(0.0, 1.0),
    );
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.2),
          end: Offset.zero,
        ).animate(anim),
        child: child,
      ),
    );
  }

  Widget _buildCompletionHud(ColoringProvider provider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF2A2440);
    final subColor = isDark ? Colors.white70 : Colors.black54;
    return Positioned.fill(
      // Staged entrance: the scrim settles first, the card scales in over it,
      // then the trophy pops and the content rows rise one after another.
      child: FadeTransition(
        opacity: _hudStage(0, 0.3, Curves.easeOut),
        child: Container(
          color: Colors.black.withAlpha(150),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                child: ScaleTransition(
                  scale: Tween<double>(
                    begin: 0.9,
                    end: 1.0,
                  ).animate(_hudStage(0.1, 0.5, Curves.easeOutBack)),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        constraints: const BoxConstraints(maxWidth: 460),
                        margin: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 16,
                        ),
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: isDark
                                ? [
                                    const Color(0xFF2A2440),
                                    const Color(0xFF1B1830),
                                  ]
                                : [Colors.white, const Color(0xFFF3F0FF)],
                          ),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: AppStyle.primary.withAlpha(80),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(80),
                              blurRadius: 30,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScaleTransition(
                              scale: Tween<double>(begin: 0.3, end: 1.0)
                                  .animate(
                                    _hudStage(0.3, 0.85, Curves.elasticOut),
                                  ),
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFFFFD24C),
                                      Color(0xFFFF9D2E),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(
                                        0xFFFF9D2E,
                                      ).withAlpha(140),
                                      blurRadius: 22,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.emoji_events_rounded,
                                  color: Colors.white,
                                  size: 38,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Masterpiece Complete!',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.art.name,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: subColor,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _hudReveal(
                              0,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: AppStyle.primary.withAlpha(
                                    isDark ? 45 : 22,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.celebration_rounded,
                                      color: AppStyle.primary,
                                      size: 15,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _completionStats(provider),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: titleColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Consolidated Reward & Level Card (diamonds awarded, XP earned, or level up)
                            if (_lastDiamondAward > 0 ||
                                _lastXpAward > 0 ||
                                _lastLevelUp != null) ...[
                              const SizedBox(height: 12),
                              _hudReveal(
                                1,
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 13,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: isDark
                                          ? [
                                              const Color(0xFF2E2242),
                                              const Color(0xFF1E172C),
                                            ]
                                          : [
                                              const Color(0xFFFFFDF5),
                                              const Color(0xFFFFF6DF),
                                            ],
                                    ),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: const Color(
                                        0xFFFFB300,
                                      ).withAlpha(isDark ? 100 : 150),
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(
                                          0xFFFF9D2E,
                                        ).withAlpha(isDark ? 40 : 50),
                                        blurRadius: 14,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_lastLevelUp != null) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [
                                                Color(0xFFB14CFF),
                                                Color(0xFF7A2BE2),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(
                                                  0xFF7A2BE2,
                                                ).withAlpha(80),
                                                blurRadius: 8,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.military_tech_rounded,
                                                color: Color(0xFFFFD24C),
                                                size: 16,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                'LEVEL ${_lastLevelUp!.newLevel} REACHED! 🎉',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w900,
                                                  color: Colors.white,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                              if (_lastLevelUp!
                                                      .diamondsAwarded >
                                                  0) ...[
                                                const SizedBox(width: 6),
                                                Text(
                                                  '+${_lastLevelUp!.diamondsAwarded} 💎',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFFFE08A),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                      ],
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          if (_lastDiamondAward > 0)
                                            Flexible(
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(7),
                                                    decoration:
                                                        const BoxDecoration(
                                                          shape:
                                                              BoxShape.circle,
                                                          gradient:
                                                              LinearGradient(
                                                                colors: [
                                                                  Color(
                                                                    0xFFFFD24C,
                                                                  ),
                                                                  Color(
                                                                    0xFFFF9D2E,
                                                                  ),
                                                                ],
                                                              ),
                                                        ),
                                                    child: const Icon(
                                                      Icons.diamond_rounded,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        'DIAMONDS',
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          letterSpacing: 0.8,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFFFD24C,
                                                                )
                                                              : const Color(
                                                                  0xFFB76E00,
                                                                ),
                                                        ),
                                                      ),
                                                      RollingCount(
                                                        _lastDiamondAward,
                                                        prefix: '+',
                                                        style: TextStyle(
                                                          fontSize: 18,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: isDark
                                                              ? Colors.white
                                                              : const Color(
                                                                  0xFF4A2C00,
                                                                ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          if (_lastDiamondAward > 0 &&
                                              _lastXpAward > 0)
                                            Container(
                                              height: 32,
                                              width: 1.2,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                  ),
                                              color: isDark
                                                  ? Colors.white24
                                                  : Colors.black12,
                                            ),
                                          if (_lastXpAward > 0)
                                            Flexible(
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(7),
                                                    decoration:
                                                        const BoxDecoration(
                                                          shape:
                                                              BoxShape.circle,
                                                          gradient:
                                                              LinearGradient(
                                                                colors: [
                                                                  Color(
                                                                    0xFF8C7CFF,
                                                                  ),
                                                                  Color(
                                                                    0xFF6C5CE7,
                                                                  ),
                                                                ],
                                                              ),
                                                        ),
                                                    child: const Icon(
                                                      Icons.bolt_rounded,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        'EXPERIENCE',
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          letterSpacing: 0.8,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFA29BFE,
                                                                )
                                                              : const Color(
                                                                  0xFF5A4BC7,
                                                                ),
                                                        ),
                                                      ),
                                                      RollingCount(
                                                        _lastXpAward,
                                                        prefix: '+',
                                                        suffix: ' XP',
                                                        style: TextStyle(
                                                          fontSize: 18,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: isDark
                                                              ? Colors.white
                                                              : const Color(
                                                                  0xFF2E2460,
                                                                ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            // HERO 2× DIAMOND BUTTON (Rewarded Video Ad - Revenue Generator)
                            if (_lastDiamondAward > 0 &&
                                !(_settings?.isProUser ?? false)) ...[
                              const SizedBox(height: 12),
                              _hudReveal(
                                2,
                                !_rewardDoubled
                                    ? ScaleTransition(
                                        scale:
                                            Tween<double>(
                                              begin: 0.98,
                                              end: 1.025,
                                            ).animate(
                                              CurvedAnimation(
                                                parent: _pulseController,
                                                curve: Curves.easeInOut,
                                              ),
                                            ),
                                        child: Container(
                                          width: double.infinity,
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFFFFB300),
                                                Color(0xFFFF7043),
                                                Color(0xFFFF3D00),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(
                                                  0xFFFF7043,
                                                ).withAlpha(160),
                                                blurRadius: 18,
                                                spreadRadius: 1,
                                                offset: const Offset(0, 5),
                                              ),
                                            ],
                                          ),
                                          child: Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              onTap: () => _watchAdToDouble(
                                                _lastDiamondAward,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              splashColor: Colors.white24,
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 12,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            8,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.white,
                                                        shape: BoxShape.circle,
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black
                                                                .withAlpha(40),
                                                            blurRadius: 6,
                                                            offset:
                                                                const Offset(
                                                                  0,
                                                                  2,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      child: const Icon(
                                                        Icons
                                                            .play_arrow_rounded,
                                                        color: Color(
                                                          0xFFFF5722,
                                                        ),
                                                        size: 22,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Text(
                                                            'CLAIM 2× DIAMONDS',
                                                            style: TextStyle(
                                                              fontSize: 14.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w900,
                                                              color:
                                                                  Colors.white,
                                                              letterSpacing:
                                                                  0.4,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            height: 1,
                                                          ),
                                                          Text(
                                                            'Watch short video → Double to +${_lastDiamondAward * 2} 💎',
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color: Color(
                                                                    0xFFFFF3E0,
                                                                  ),
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 4,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withAlpha(45),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              10,
                                                            ),
                                                        border: Border.all(
                                                          color: Colors.white
                                                              .withAlpha(120),
                                                          width: 1,
                                                        ),
                                                      ),
                                                      child: const Text(
                                                        '2×',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    : Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(
                                            0xFF00B894,
                                          ).withAlpha(isDark ? 45 : 25),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          border: Border.all(
                                            color: const Color(
                                              0xFF00B894,
                                            ).withAlpha(140),
                                            width: 1.2,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            const Icon(
                                              Icons.check_circle_rounded,
                                              color: Color(0xFF00B894),
                                              size: 18,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              'Reward Doubled! (+$_lastDiamondAward 💎 Claimed)',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF00B894),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            // Smart "Up Next" Recommendation Card
                            _hudReveal(
                              3,
                              _isPart
                                  ? SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: _openNextArt,
                                        icon: const Icon(
                                          Icons.skip_next_rounded,
                                          size: 22,
                                        ),
                                        label: const Text('Next Part'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppStyle.primary,
                                          foregroundColor: Colors.white,
                                          elevation: 3,
                                          shadowColor: AppStyle.primary
                                              .withAlpha(120),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 13,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : _buildUpNextCard(isDark),
                            ),
                            const SizedBox(height: 12),
                            // Sleek Action Buttons (Replay, Palette, Story Card, Share, Share GIF)
                            _hudReveal(
                              4,
                              Row(
                                children: [
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.replay_rounded,
                                      label: 'Replay',
                                      onTap: () => _startTimeLapse(provider),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.palette_outlined,
                                      label: 'Palette',
                                      onTap: () =>
                                          _openPaletteThemesSheet(provider),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.compare_rounded,
                                      label: 'Compare',
                                      onTap: () => BeforeAfterSlider.showSheet(
                                        context,
                                        art: widget.art,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.auto_awesome_rounded,
                                      label: 'Story',
                                      onTap: () =>
                                          _openStoryCardSheet(provider),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.image_rounded,
                                      label: 'Share',
                                      onTap: () => _sharePng(provider),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _HudAction(
                                      icon: Icons.movie_rounded,
                                      label: _sharingGif ? '…' : 'GIF',
                                      onTap: _sharingGif
                                          ? null
                                          : () => _shareTimelapse(provider),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            // Pro / Plus Plan Upsell Link (for non-pro users)
                            if (!(_settings?.isProUser ?? false) &&
                                RemoteConfigService()
                                    .premiumArtworksEnabled) ...[
                              const SizedBox(height: 12),
                              _hudReveal(
                                5,
                                Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        fadeThroughRoute(
                                          const PaywallScreen(
                                            source: 'completion_dialog',
                                          ),
                                          name: 'paywall',
                                        ),
                                      );
                                    },
                                    borderRadius: BorderRadius.circular(20),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(
                                                0xFF33204E,
                                              ).withAlpha(120)
                                            : const Color(0xFFF3E8FF),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: const Color(
                                            0xFF9C27B0,
                                          ).withAlpha(80),
                                          width: 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const Icon(
                                            Icons.workspace_premium_rounded,
                                            size: 16,
                                            color: Color(0xFFFFB300),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Remove ads & unlock all with Pro',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? const Color(0xFFE1BEE7)
                                                  : const Color(0xFF6A1B9A),
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: isDark
                                                ? const Color(0xFFE1BEE7)
                                                : const Color(0xFF6A1B9A),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Top Right Cross (Close / X) Button
                      Positioned(
                        top: 10,
                        right: 38,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () {
                              setState(() => _hudDismissed = true);
                              _maybeShowRatingOnCompletion();
                            },
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withAlpha(30)
                                    : Colors.black.withAlpha(20),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Rich "Up Next" recommendation card shown in the completion HUD. Uses the
  /// smart recommendation engine to pick the best next artwork based on
  /// category, difficulty, and in-progress state.
  Widget _buildUpNextCard(bool isDark) {
    final gallery =
        _galleryProvider ?? (mounted ? context.read<GalleryProvider>() : null);
    final settings =
        _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
    if (gallery == null || settings == null) {
      return const SizedBox.shrink();
    }
    final recommended = gallery.recommendNextArt(
      widget.art,
      settings.isProUser,
    );
    if (recommended == null) {
      // All artworks completed — show a congratulations fallback
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF2E2242).withAlpha(180)
              : const Color(0xFFF3F0FF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppStyle.primary.withAlpha(60)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.emoji_events_rounded, color: AppStyle.primary, size: 20),
            const SizedBox(width: 8),
            Text(
              'You completed everything — amazing!',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ],
        ),
      );
    }

    final progress = gallery.artProgressPercent(recommended);
    final isResume = progress > 0 && progress < 100;
    final difficulty = GalleryProvider.difficultyLabel(recommended);
    final estMinutes = GalleryProvider.estimatedMinutes(recommended);
    final titleColor = isDark ? Colors.white : const Color(0xFF2A2440);
    final subColor = isDark ? Colors.white60 : Colors.black54;

    return GestureDetector(
      onTap: _openNextArt,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF2E2242), const Color(0xFF1E1830)]
                : [const Color(0xFFF8F5FF), const Color(0xFFEDE7FF)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: AppStyle.primary.withAlpha(isDark ? 80 : 50),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: AppStyle.primary.withAlpha(isDark ? 40 : 25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header label
            Row(
              children: [
                Icon(
                  isResume
                      ? Icons.play_circle_rounded
                      : Icons.auto_awesome_rounded,
                  color: AppStyle.primary,
                  size: 14,
                ),
                const SizedBox(width: 5),
                Text(
                  isResume ? 'CONTINUE WHERE YOU LEFT OFF' : 'UP NEXT FOR YOU',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: AppStyle.primary,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: AppStyle.primary,
                  size: 16,
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Artwork preview row
            Row(
              children: [
                // Mini preview thumbnail
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withAlpha(20)
                          : Colors.black.withAlpha(10),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(isDark ? 60 : 20),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CustomPaint(
                      painter: ArtPreviewPainter(
                        art: recommended,
                        isCompleted: true,
                      ),
                      size: const Size(60, 60),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Artwork details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recommended.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Category + metadata badges
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _UpNextBadge(
                            icon: Icons.palette_rounded,
                            label: recommended.category,
                            isDark: isDark,
                          ),
                          _UpNextBadge(
                            icon: Icons.speed_rounded,
                            label: difficulty,
                            isDark: isDark,
                          ),
                          _UpNextBadge(
                            icon: Icons.timer_outlined,
                            label: '~$estMinutes min',
                            isDark: isDark,
                          ),
                          _UpNextBadge(
                            icon: Icons.color_lens_rounded,
                            label: '${recommended.colorCount} colors',
                            isDark: isDark,
                          ),
                        ],
                      ),
                      // Progress bar for in-progress artworks
                      if (isResume) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progress / 100,
                                  minHeight: 4,
                                  backgroundColor: isDark
                                      ? Colors.white.withAlpha(25)
                                      : Colors.black.withAlpha(15),
                                  valueColor: AlwaysStoppedAnimation(
                                    AppStyle.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$progress%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Floating buttons shown once the HUD is dismissed so the completion options
  /// and before-and-after comparison remain one tap away while the user admires the finished artwork.
  Widget _buildReopenOptionsButton() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Positioned(
      right: 16,
      bottom: 16 + MediaQuery.of(context).padding.bottom,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            heroTag: 'fab_compare_${widget.art.id}',
            onPressed: () =>
                BeforeAfterSlider.showSheet(context, art: widget.art),
            backgroundColor: isDark ? const Color(0xFF2C254A) : Colors.white,
            foregroundColor: const Color(0xFF6C5CE7),
            tooltip: 'Before & After',
            child: const Icon(Icons.compare_rounded),
          ),
          const SizedBox(width: 10),
          FloatingActionButton.extended(
            heroTag: 'fab_options_${widget.art.id}',
            onPressed: () {
              setState(() => _hudDismissed = false);
              _hudController.forward(from: 0);
            },
            backgroundColor: AppStyle.primary,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.emoji_events_rounded),
            label: const Text('Options'),
          ),
        ],
      ),
    );
  }

  /// Opens the in-canvas shop: spend earned diamonds on hints and tools.
  void _showShop(ColoringProvider provider, AppSettingsProvider settings) {
    DiamondShopSheet.show(context);
  }

  void _maybeShowRatingOnCompletion() {
    if (_ratingPromptShownThisArtwork) return;
    final storage =
        _storageService ??
        (mounted ? context.read<LocalStorageService>() : null);
    final gallery =
        _galleryProvider ?? (mounted ? context.read<GalleryProvider>() : null);
    if (storage == null || gallery == null) return;
    final completedCount = gallery.completedIds.contains(widget.art.id)
        ? gallery.completedIds.length
        : gallery.completedIds.length + 1;
    if (ReviewService().shouldShowOnCompletion(
      storage: storage,
      completedCount: completedCount,
    )) {
      _ratingPromptShownThisArtwork = true;
      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        showRatingDialog(context, storage: storage);
      });
    }
  }

  /// One-line celebration summary, e.g. "248 cells · 8 colors · 12 min".
  String _completionStats(ColoringProvider provider) {
    final cells = provider.filledCellCount;
    final colors = widget.art.colorCount;
    final mins = DateTime.now().difference(_sessionStart).inMinutes;
    final timePart = mins < 1 ? 'under a min' : '$mins min';
    return '$cells cells · $colors colors · $timePart';
  }

  /// Opens the 9:16 vertical Story & WhatsApp Status Card preview sheet.
  Future<void> _openStoryCardSheet(ColoringProvider provider) async {
    try {
      final storageService = context.read<LocalStorageService>();
      final screenshotService = ScreenshotService(storageService);
      final pngBytes = await screenshotService.captureAsPng(_repaintKey);
      if (pngBytes == null || !mounted) return;

      final duration = DateTime.now().difference(_sessionStart);
      await StoryCardSheet.show(
        context,
        art: widget.art,
        artworkPngBytes: pngBytes,
        completionDuration: duration,
        completionDate: DateTime.now(),
      );
    } catch (_) {
      _showInfoSnack('Could not prepare story card.');
    }
  }

  void _openPaletteThemesSheet(ColoringProvider provider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themes = [
      (
        'original',
        'Original',
        'Default artist colors',
        [
          const Color(0xFFFF5252),
          const Color(0xFFFFD700),
          const Color(0xFF4CAF50),
          const Color(0xFF2196F3),
        ],
      ),
      (
        'pastel',
        'Pastel Dreams',
        'Soft, dreamy pastel tones',
        [
          const Color(0xFFFFB3BA),
          const Color(0xFFFFDFBA),
          const Color(0xFFBAFFC9),
          const Color(0xFFBAE1FF),
        ],
      ),
      (
        'cyberpunk',
        'Cyberpunk Neon',
        'Electric synthwave glow',
        [
          const Color(0xFFFF007F),
          const Color(0xFF00F0FF),
          const Color(0xFFB000FF),
          const Color(0xFFFFE600),
        ],
      ),
      (
        'sepia',
        'Vintage Sepia',
        'Nostalgic warm monochromatic',
        [
          const Color(0xFF3E2723),
          const Color(0xFF8D6E63),
          const Color(0xFFD7CCC8),
          const Color(0xFFFFF8E1),
        ],
      ),
      (
        'twilight',
        'Moonlight Twilight',
        'Deep midnight blues & cyan',
        [
          const Color(0xFF0D1B2A),
          const Color(0xFF1B263B),
          const Color(0xFF415A77),
          const Color(0xFF00E5FF),
        ],
      ),
      (
        'monochrome',
        'Retro 8-Bit',
        'Classic Gameboy monochrome',
        [
          const Color(0xFF1B1B1B),
          const Color(0xFF5A5A5A),
          const Color(0xFFA5A5A5),
          const Color(0xFFEBEBEB),
        ],
      ),
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1E1E2C) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withAlpha(80),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(
                        Icons.palette_rounded,
                        color: Color(0xFF6C5CE7),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Artwork Palette Styles',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF222222),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Transform your artwork with alternate aesthetic palettes:',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: themes.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 8),
                      itemBuilder: (ctx, index) {
                        final t = themes[index];
                        final isSelected = provider.activePaletteTheme == t.$1;
                        return Material(
                          color: isSelected
                              ? (const Color(
                                  0xFF6C5CE7,
                                ).withAlpha(isDark ? 50 : 25))
                              : (isDark
                                    ? Colors.white.withAlpha(8)
                                    : Colors.black.withAlpha(5)),
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              provider.applyPaletteTheme(t.$1);
                              setSheetState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          t.$2,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: isSelected
                                                ? FontWeight.bold
                                                : FontWeight.w600,
                                            color: isSelected
                                                ? const Color(0xFF6C5CE7)
                                                : (isDark
                                                      ? Colors.white
                                                      : Colors.black87),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          t.$3,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark
                                                ? Colors.white54
                                                : Colors.black54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Row(
                                    children: t.$4.map((swatch) {
                                      return Container(
                                        width: 16,
                                        height: 16,
                                        margin: const EdgeInsets.only(left: 4),
                                        decoration: BoxDecoration(
                                          color: swatch,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isDark
                                                ? Colors.white24
                                                : Colors.black12,
                                            width: 1,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isSelected)
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      color: Color(0xFF6C5CE7),
                                      size: 20,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _sharePng(ColoringProvider provider) async {
    try {
      final storageService = context.read<LocalStorageService>();
      final screenshotService = ScreenshotService(storageService);
      final pngBytes = await screenshotService.captureAsPng(_repaintKey);
      if (pngBytes == null) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/pixely_${widget.art.id}.png');
      await file.writeAsBytes(pngBytes);
      AnalyticsService().logArtworkShared(
        artId: widget.art.id,
        format: 'png',
        title: widget.art.name,
        flavor: currentFlavor.name,
      );
      final flavor = FlavorConfig.current;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text:
            'I just finished "${widget.art.name}" in ${flavor.appName}! 🎨\nPaint it here: ${flavor.artworkShareUrl(widget.art.id)}',
      );
    } catch (_) {
      // Full storage / no share handler must not crash the celebration HUD.
      _showInfoSnack('Could not share right now.');
    }
  }

  Future<void> _shareTimelapse(ColoringProvider provider) async {
    if (provider.timeLapse.isEmpty) {
      _showInfoSnack('No painting history to replay for this artwork.');
      return;
    }
    setState(() => _sharingGif = true);
    try {
      final bytes = await TimelapseService.renderGif(
        art: widget.art,
        actions: provider.timeLapse,
      );
      if (bytes == null) {
        _showInfoSnack('Could not render the time-lapse.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/pixely_${widget.art.id}_timelapse.gif');
      await file.writeAsBytes(bytes);
      AnalyticsService().logArtworkShared(
        artId: widget.art.id,
        format: 'gif',
        title: widget.art.name,
        flavor: currentFlavor.name,
      );
      final flavor = FlavorConfig.current;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/gif')],
        text:
            'Watch me paint "${widget.art.name}" in ${flavor.appName}! 🎨\nPaint it here: ${flavor.artworkShareUrl(widget.art.id)}',
      );
    } catch (_) {
      // renderGif rethrows isolate failures (e.g. OOM on huge grids) and the
      // file/share steps can throw too; fail soft instead of crashing.
      _showInfoSnack('Could not render the time-lapse.');
    } finally {
      if (mounted) setState(() => _sharingGif = false);
    }
  }

  void _showInfoSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _setReplaySpeed(double speed) {
    if (_replaySpeed == speed) return;
    final currentProgress = _replayController.value;
    _replaySpeed = speed;
    if (_replayActions.isNotEmpty) {
      final baseMs = max(1000, _replayActions.length * 30);
      final newMs = (baseMs / speed).round();
      _replayController.duration = Duration(milliseconds: newMs);
      if (_replayController.isAnimating) {
        _replayController.forward(from: currentProgress);
      }
    }
    if (mounted) setState(() {});
  }

  void _startTimeLapse(ColoringProvider provider) {
    if (_replayController.isAnimating) {
      _replayController.stop();
      _replayController.reset();
      _finishReplay();
      return;
    }
    final art = provider.currentArt;
    if (art == null) return;

    List<(int, int)> actions = List.from(provider.timeLapse);
    if (actions.isEmpty) {
      final grid = provider.getGridState();
      for (int r = 0; r < art.gridHeight; r++) {
        for (int c = 0; c < art.gridWidth; c++) {
          if (grid[r][c] != 0) {
            actions.add((r, c));
          }
        }
      }
    }
    if (actions.isEmpty) return;

    _replayActions = actions;
    _replayIndex = 0;
    _savedGridState = provider.getGridState();
    provider.setReplaying(true);
    provider.restoreGridState(
      List.generate(art.gridHeight, (_) => List.filled(art.gridWidth, 0)),
    );
    final baseMs = max(1000, _replayActions.length * 30);
    _replayController.duration = Duration(
      milliseconds: (baseMs / _replaySpeed).round(),
    );
    AnalyticsService().logReplayWatched(artId: widget.art.id);
    _replayController.forward(from: 0);
    setState(() {});
  }

  void _seekReplay(double progress) {
    if (_replayActions.isEmpty) return;
    final provider = context.read<ColoringProvider>();
    final art = provider.currentArt;
    if (art == null) return;

    _isSeeking = true;
    final clampedProgress = progress.clamp(0.0, 1.0);
    final target = (clampedProgress * _replayActions.length).floor();

    if (target < _replayIndex) {
      provider.restoreGridState(
        List.generate(art.gridHeight, (_) => List.filled(art.gridWidth, 0)),
      );
      _replayIndex = 0;
    }

    while (_replayIndex < target && _replayIndex < _replayActions.length) {
      final (r, c) = _replayActions[_replayIndex];
      provider.timeLapseStep(r, c);
      _replayIndex++;
    }

    _replayController.value = clampedProgress;
    _isSeeking = false;
    if (mounted) setState(() {});
  }

  Widget _buildReplayControls() {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      bottom: 16 + bottomInset,
      left: 14,
      right: 14,
      child: AnimatedBuilder(
        animation: _replayController,
        builder: (context, _) {
          final progress = _replayController.value.clamp(0.0, 1.0);
          final percent = (progress * 100).round();
          final isDone = progress >= 0.999;
          final isPlaying = _replayController.isAnimating;
          final totalCells = _replayActions.length;

          return Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: const Color(0xF2161426),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withAlpha(35), width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(120),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header row: Badge, Progress text, and Exit button
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppStyle.primary.withAlpha(45),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppStyle.primary.withAlpha(90),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(
                            Icons.timelapse_rounded,
                            size: 13,
                            color: Color(0xFFD6BBFB),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'TIMELAPSE',
                            style: TextStyle(
                              color: Color(0xFFD6BBFB),
                              fontWeight: FontWeight.w900,
                              fontSize: 10,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$percent%  •  $_replayIndex / $totalCells cells',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        _replayController.stop();
                        _replayController.reset();
                        _finishReplay();
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(20),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          color: Colors.white70,
                          size: 17,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                // Timeline Scrubber Slider
                SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4.5,
                    activeTrackColor: AppStyle.primary,
                    inactiveTrackColor: Colors.white.withAlpha(30),
                    thumbColor: Colors.white,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6.5,
                      elevation: 2,
                    ),
                    overlayColor: AppStyle.primary.withAlpha(40),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                  ),
                  child: Slider(
                    value: progress,
                    onChanged: (val) => _seekReplay(val),
                    onChangeStart: (_) {
                      if (_replayController.isAnimating) {
                        _replayController.stop();
                      }
                    },
                  ),
                ),
                // Bottom control actions: Play/Pause/Restart & Speed Selectors
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () {
                        if (_replayController.isAnimating) {
                          _replayController.stop();
                        } else {
                          if (isDone) {
                            _seekReplay(0);
                            _replayController.forward(from: 0);
                          } else {
                            _replayController.forward();
                          }
                        }
                        if (mounted) setState(() {});
                      },
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF8C7CFF), Color(0xFF6C5CE7)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF6C5CE7).withAlpha(90),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isDone
                                  ? Icons.replay_rounded
                                  : isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isDone
                                  ? 'Restart'
                                  : isPlaying
                                  ? 'Pause'
                                  : 'Play',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildSpeedChip(1.0, '1x'),
                        const SizedBox(width: 5),
                        _buildSpeedChip(2.0, '2x'),
                        const SizedBox(width: 5),
                        _buildSpeedChip(4.0, '4x'),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSpeedChip(double speed, String label) {
    final isSelected = _replaySpeed == speed;
    return InkWell(
      onTap: () => _setReplaySpeed(speed),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppStyle.primary : Colors.white.withAlpha(20),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppStyle.primary : Colors.white.withAlpha(40),
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
            fontSize: 11.5,
          ),
        ),
      ),
    );
  }

  void _onReplayTick() {
    if (_isSeeking || _replayActions.isEmpty) return;
    final provider = context.read<ColoringProvider>();
    final target = (_replayController.value * _replayActions.length).floor();
    while (_replayIndex < target && _replayIndex < _replayActions.length) {
      final (r, c) = _replayActions[_replayIndex];
      provider.timeLapseStep(r, c);
      // A sparse sparkle trail keeps the replay lively without flooding the
      // effects pool (which caps at a few dozen live effects anyway).
      if (_replayIndex % 24 == 0 && (_settings?.fillEffectsEnabled ?? true)) {
        final color = provider.cellFillColor(r, c) ?? AppStyle.primary;
        _fxKey.currentState?.spawn(r, c, color, full: false, pop: false);
      }
      _replayIndex++;
    }
  }

  void _finishReplay() {
    final provider = context.read<ColoringProvider>();
    provider.setReplaying(false);
    if (_savedGridState != null) {
      provider.restoreGridState(_savedGridState!);
      _savedGridState = null;
    }
    _replayActions = [];
    // Replay was launched from the HUD; close the show with one shimmer sweep
    // across the finished board, then bring the HUD back with its entrance.
    if (mounted) {
      _shimmerController.forward(from: 0);
      setState(() => _hudDismissed = false);
      _hudController.forward(from: 0);
    }
  }

  Widget _buildTopBar(
    BuildContext context,
    ColoringProvider provider,
    bool isComplete,
  ) {
    final settings = _settings ?? context.read<AppSettingsProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final circleBg = isDark ? const Color(0xFF232530) : Colors.white;
    final circleBorder = isDark
        ? Colors.white.withAlpha(25)
        : Colors.black.withAlpha(15);
    final iconColor = isDark ? Colors.white : Colors.black87;
    final useSidePanel = _useSidePanelLayout(context);

    final diamondChip = GestureDetector(
      onTap: () => _showShop(provider, settings),
      child: AnimatedScale(
        scale: _diamondChipPulse ? 1.15 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: Container(
          key: _diamondChipKey,
          margin: useSidePanel ? EdgeInsets.zero : const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 3.5,
          ),
          decoration: BoxDecoration(
            color: circleBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? Colors.white.withAlpha(30)
                  : const Color(0xFFBBDEFB),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(12),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.storefront_rounded,
                color: Color(0xFF1E88E5),
                size: 16,
              ),
              const SizedBox(width: 5),
              RollingCount(
                settings.diamondsAvailable,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.diamond_rounded,
                color: Color(0xFFFF9800),
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // 1. Top Right Diamond / Store Pill (stacked in portrait; inline in side-panel mode)
        if (!useSidePanel) diamondChip,

        // 2. Control Row: Circular Back | Centered Progress Bar with Gifts | Music | Fit/Diamonds
        Row(
          children: [
            // Circular Back Button
            GestureDetector(
              onTap: () {
                if (_isReplaying) {
                  _replayController.stop();
                  _replayController.reset();
                  _finishReplay();
                  return;
                }
                Navigator.pop(context);
              },
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: circleBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: circleBorder, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(12),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: iconColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),

            // Progress bar with gift milestones and %
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _useSidePanelLayout(context) ? 440 : 520,
                  ),
                  child: _ProgressGiftsBar(
                    progress: provider.progress,
                    isStroking: provider.isStroking,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),

            // Ambient sound / music toggle (compact)
            GestureDetector(
              onTap: () => _showAmbientControls(context, settings),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: circleBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: circleBorder, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(10),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    settings.ambientTrack != 'none'
                        ? Icons.music_note_rounded
                        : Icons.music_off_rounded,
                    size: 17,
                    color: settings.ambientTrack != 'none'
                        ? AppStyle.primary
                        : (isDark ? Colors.white60 : Colors.black45),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),

            if (useSidePanel)
              diamondChip
            else
              // Circular Fit / Expand Button (portrait only; side panel has zoom strip)
              GestureDetector(
                onTap: () => _zoomBy(0),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: circleBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: circleBorder, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(12),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Icon(
                      Icons.crop_free_rounded,
                      size: 20,
                      color: iconColor,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _showAmbientControls(
    BuildContext context,
    AppSettingsProvider settings,
  ) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Consumer<AppSettingsProvider>(
          builder: (ctx, settings, _) {
            final soundService = ctx.read<SoundService>();
            final tracks = [
              {'key': 'none', 'label': 'Off 🔇'},
              {'key': 'rain', 'label': 'Soft Rain 🌧️'},
              {'key': 'ocean', 'label': 'Gentle Waves 🌊'},
              {'key': 'zen', 'label': 'Zen Chimes 🧘'},
            ];

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Ambient Soundscape',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: tracks.map((t) {
                        final key = t['key']!;
                        final label = t['label']!;
                        final isSelected = settings.ambientTrack == key;
                        return ChoiceChip(
                          label: Text(label),
                          selected: isSelected,
                          onSelected: (selected) {
                            if (selected) {
                              settings.setAmbientTrack(key);
                              soundService.playAmbient(key);
                            }
                          },
                        );
                      }).toList(),
                    ),
                    if (settings.ambientTrack != 'none') ...[
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          const Icon(Icons.volume_down, size: 20),
                          Expanded(
                            child: Slider(
                              value: settings.ambientVolume,
                              min: 0.0,
                              max: 1.0,
                              onChanged: (val) {
                                settings.setAmbientVolume(val);
                                soundService.setAmbientVolume(val);
                              },
                            ),
                          ),
                          const Icon(Icons.volume_up, size: 20),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildGrid(ColoringProvider provider, AppSettingsProvider settings) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewerSize = Size(constraints.maxWidth, constraints.maxHeight);
        // Two fingers always pan and pinch-zoom. Single-finger panning is
        // turned on only for the duration of a swipe that began over a
        // non-selected cell; otherwise the finger paints (swipe-to-fill).
        return ValueListenableBuilder<bool>(
          valueListenable: _canvasPanNotifier,
          builder: (context, panEnabled, child) {
            return InteractiveViewer(
              transformationController: _transformController,
              panEnabled: panEnabled,
              minScale: 1.0,
              // Large grids fit the screen with tiny cells; allow zooming until a
              // cell is ~28px so every artwork stays comfortably tappable.
              maxScale: max(4.0, 28.0 / _cellSize),
              boundaryMargin: EdgeInsets.all(
                max(_viewerSize.width, _viewerSize.height),
              ),
              child: child!,
            );
          },
          child: Center(
            child: AnimatedBuilder(
              animation: _bombShakeController,
              builder: (context, child) {
                final t = _bombShakeController.value;
                if (t <= 0.0 || t >= 1.0) return child!;
                final decay = 1.0 - t;
                final dx = sin(t * pi * 8) * 4.5 * decay;
                final dy = cos(t * pi * 6) * 3.5 * decay;
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: child,
                );
              },
              child: RepaintBoundary(
                key: _repaintKey,
                child: ListenableBuilder(
                  listenable: provider,
                  builder: (context, _) {
                    // App-scoped provider: don't render the previous artwork's
                    // state before loadArt (post-frame) swaps it.
                    if (provider.currentArt?.id != widget.art.id) {
                      return Hero(
                        tag: 'art_canvas_${widget.art.id}',
                        child: SizedBox(
                          width: widget.art.gridWidth * _cellSize,
                          height: widget.art.gridHeight * _cellSize,
                          child: const Center(
                            child: SizedBox(
                              width: 24,
                              height: 28,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                      );
                    }
                    return Hero(
                      tag: 'art_canvas_${widget.art.id}',
                      child: PixelGrid(
                        provider: provider,
                        readOnly: _isReplaying,
                        cellSize: _cellSize,
                        brushSize: provider.brushSize,
                        isEraseMode: provider.isEraseMode,
                        colorblindMode: settings.colorblindMode,
                        gridFade: _gridFadeController,
                        transform: _transformController,
                        fillGrow: _growController,
                        sectionShimmer: _shimmerController,
                        tiltNotifier: _tiltNotifier,
                        onCellTap: _isReplaying
                            ? null
                            : (row, col) => provider.tryFillCell(row, col),
                        onCellLongPress: _isReplaying
                            ? null
                            : (row, col) {
                                provider.eyedropperHaptic();
                                _showColorPreview(context, provider, row, col);
                              },
                        onCellDragStart: _isReplaying
                            ? null
                            : () {
                                if (!provider.isMagicWandMode) {
                                  provider.beginStroke();
                                }
                              },
                        onCellDrag: _isReplaying ? null : provider.strokeFill,
                        onCellDragEnd: _isReplaying
                            ? null
                            : () {
                                provider.endStroke();
                                _scheduleAutoMoveToNextHintedCell(
                                  delay: const Duration(milliseconds: 40),
                                );
                              },
                        onCellDragCancel: _isReplaying
                            ? null
                            : provider.cancelStroke,
                        onPointerHoverOrDrag: (pos, row, col) {
                          if (!settings.magnifierEnabled || _isReplaying) {
                            if (_loupeNotifier.value != null) {
                              _loupeNotifier.value = null;
                            }
                            return;
                          }
                          if (pos == null || row == null || col == null) {
                            _loupeNotifier.value = null;
                          } else {
                            _loupeNotifier.value = (
                              position: pos,
                              row: row,
                              col: col,
                            );
                          }
                        },
                        onRequestCanvasPan: (enabled) {
                          _canvasPanNotifier.value = enabled;
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showColorPreview(
    BuildContext context,
    ColoringProvider provider,
    int row,
    int col,
  ) {
    final art = provider.currentArt;
    if (art == null) return;
    final num = art.grid[row][col];
    if (num == 0) return;
    final color = provider.filledColors[num] ?? AppStyle.numberToColor(num);
    final isFilled = provider.filledGrid[row][col] > 0;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(20),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.black.withAlpha(30)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Number $num',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              isFilled ? 'Already filled' : 'Tap to fill this color',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          if (!isFilled)
            ElevatedButton(
              onPressed: () {
                provider.selectNumber(num);
                Navigator.pop(ctx);
              },
              child: const Text('Select'),
            ),
        ],
      ),
    );
  }

  Widget _buildSidePanel(
    BuildContext context,
    ColoringProvider provider,
    AppSettingsProvider settings,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final panelWidth = _sidePanelWidth(context);
    final dividerColor = isDark
        ? Colors.white.withAlpha(18)
        : Colors.black.withAlpha(10);
    final borderColor = isDark
        ? Colors.white.withAlpha(20)
        : Colors.black.withAlpha(12);
    final art = provider.currentArt;
    final remainingColors = art == null
        ? 0
        : art.sortedNumbers
              .where((n) => provider.fillPercentForNumber(n) < 1.0)
              .length;
    final selectedNumber = provider.selectedNumber;
    final selectedColor = art?.colorForNumber(selectedNumber) ??
        AppStyle.numberToColor(selectedNumber);

    return Container(
      width: panelWidth,
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF161720).withAlpha(235)
            : Colors.white.withAlpha(235),
        border: Border(
          left: _sidePanelOnLeft
              ? BorderSide.none
              : BorderSide(color: borderColor, width: 1),
          right: _sidePanelOnLeft
              ? BorderSide(color: borderColor, width: 1)
              : BorderSide.none,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(12),
            blurRadius: 12,
            offset: Offset(_sidePanelOnLeft ? 2 : -2, 0),
          ),
        ],
      ),
      child: SafeArea(
        left: _sidePanelOnLeft,
        right: !_sidePanelOnLeft,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
              child: NumberToolbar(
                provider: provider,
                settings: settings,
                onHint: () => _useHint(provider, settings),
              ),
            ),
            Divider(height: 1, color: dividerColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 4),
              child: Row(
                children: [
                  Text(
                    'Colors',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (remainingColors > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppStyle.primary.withAlpha(isDark ? 45 : 22),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$remainingColors left',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppStyle.primary,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Tooltip(
                    message: _sidePanelOnLeft
                        ? 'Move panel to right'
                        : 'Move panel to left',
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _sidePanelOnLeft = !_sidePanelOnLeft);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.swap_horiz_rounded,
                          size: 18,
                          color: isDark ? Colors.white54 : Colors.black45,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (art != null && selectedNumber > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withAlpha(10)
                        : const Color(0xFFF4F5FA),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withAlpha(18)
                          : Colors.black.withAlpha(12),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: selectedColor,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '$selectedNumber',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: selectedColor.computeLuminance() > 0.45
                                  ? const Color(0xFF1E1E24)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Color #$selectedNumber',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _locateNextCellForNumber(selectedNumber, force: true);
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppStyle.primary.withAlpha(isDark ? 55 : 24),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.my_location_rounded,
                                size: 13,
                                color: AppStyle.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Find',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppStyle.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: NumberPalette(
                provider: provider,
                gridColumns: panelWidth >= 300 ? 4 : 3,
                onNumberTapped: (number) => _locateNextCellForNumber(number),
                onNumberReTapped: (number) {
                  provider.cycleNextFillable();
                  _locateNextCellForNumber(number, force: true);
                },
              ),
            ),
            Divider(height: 1, color: dividerColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Row(
                children: [
                  if (art != null && art.id == widget.art.id)
                    _buildMiniMap(provider, isDark),
                  const Spacer(),
                  _SideZoomButton(
                    icon: Icons.remove_rounded,
                    isDark: isDark,
                    onTap: () => _zoomBy(1 / 1.35),
                  ),
                  const SizedBox(width: 8),
                  _SideZoomButton(
                    icon: Icons.crop_free_rounded,
                    isDark: isDark,
                    onTap: () => _zoomBy(0),
                  ),
                  const SizedBox(width: 8),
                  _SideZoomButton(
                    icon: Icons.add_rounded,
                    isDark: isDark,
                    onTap: () => _zoomBy(1.35),
                  ),
                ],
              ),
            ),
            if (!settings.shouldRemoveAds && panelWidth >= 320)
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 4),
                child: AdBanner(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSection(
    BuildContext context,
    ColoringProvider provider,
    AppSettingsProvider settings,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Floating Tools Row (Transparent background over canvas)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: NumberToolbar(
            provider: provider,
            settings: settings,
            onHint: () => _useHint(provider, settings),
          ),
        ),

        // 2. Palette & Ad Banner (Semi-transparent background container - 60% opacity)
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF161720).withAlpha(153)
                  : Colors.white.withAlpha(153),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? Colors.white.withAlpha(20)
                      : Colors.black.withAlpha(10),
                  width: 1,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(8),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NumberPalette(
                    provider: provider,
                    onNumberTapped: (number) =>
                        _locateNextCellForNumber(number),
                    onNumberReTapped: (number) {
                      provider.cycleNextFillable();
                      _locateNextCellForNumber(number, force: true);
                    },
                  ),
                  // The coloring screen is where users spend their time — the banner
                  // lives here for free users.
                  if (!settings.shouldRemoveAds)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: AdBanner(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Whether the cell at [row], [col] is currently visible in the unobstructed viewport area.
  bool _isCellVisibleOnScreen(int row, int col) {
    if (_viewerSize == Size.zero) return false;
    final art = widget.art;
    final gridLeft = (_viewerSize.width - art.gridWidth * _cellSize) / 2;
    final gridTop = (_viewerSize.height - art.gridHeight * _cellSize) / 2;
    final cx = gridLeft + (col + 0.5) * _cellSize;
    final cy = gridTop + (row + 0.5) * _cellSize;

    final matrix = _transformController.value;
    final screenCenter = MatrixUtils.transformPoint(matrix, Offset(cx, cy));

    final mediaQuery = MediaQuery.maybeOf(context);
    final topSafe = (mediaQuery?.padding.top ?? 24.0) + 70.0;
    final useSidePanel = _useSidePanelLayout(context);
    final bottomSafe =
        _viewerSize.height -
        ((mediaQuery?.padding.bottom ?? 16.0) +
            (useSidePanel
                ? 24.0
                : ((_settings?.shouldRemoveAds ?? false) ? 115.0 : 175.0)));
    const horizontalSafe = 24.0;

    final safeArea = Rect.fromLTRB(
      horizontalSafe,
      topSafe,
      _viewerSize.width - horizontalSafe,
      bottomSafe,
    );

    return safeArea.contains(screenCenter);
  }

  /// Uses a hint to fill one correct cell and zooms the viewport to it.
  void _useHint(ColoringProvider provider, AppSettingsProvider settings) {
    if (settings.hintsAvailable <= 0) return;
    final target = provider.applyHint();
    if (target == null) {
      _showInfoSnack('All cells completed! ✨');
      return;
    }
    settings.useHint();
    AnalyticsService().logBoosterUsed(
      type: 'hint',
      remaining: settings.hintsAvailable,
    );
    _zoomToCell(target.$1, target.$2);
    _showInfoSnack('Hint used! 💡');
  }

  /// Locates and smooth-zooms to the next unfilled cell of [number] if it is off-screen,
  /// or when [force] is true.
  void _locateNextCellForNumber(int number, {bool force = false}) {
    final provider = _coloringProvider;
    if (provider == null) return;
    final target = provider.nextFillable;
    if (target != null) {
      final settings =
          _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
      if (settings == null) return;
      if (force ||
          (settings.autoMoveEnabled &&
              !_isCellVisibleOnScreen(target.$1, target.$2))) {
        _zoomToCell(target.$1, target.$2);
        _showInfoSnack('Focusing on #$number 📍');
      }
    } else {
      _showInfoSnack('#$number is already completed! ✨');
    }
  }

  void _zoomToCell(int row, int col, {double? targetScale}) {
    if (_viewerSize == Size.zero) return;
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    final maxScale = max(4.0, 28.0 / _cellSize);
    final scale = (targetScale ?? (currentScale >= 2.0 ? currentScale : 2.5))
        .clamp(1.0, maxScale);
    final art = widget.art;
    final gridLeft = (_viewerSize.width - art.gridWidth * _cellSize) / 2;
    final gridTop = (_viewerSize.height - art.gridHeight * _cellSize) / 2;
    final cx = gridLeft + (col + 0.5) * _cellSize;
    final cy = gridTop + (row + 0.5) * _cellSize;
    _animateZoomTo(
      Matrix4.identity()
        ..translateByDouble(
          _viewerSize.width / 2 - scale * cx,
          _viewerSize.height / 2 - scale * cy,
          0,
          1,
        )
        ..scaleByDouble(scale, scale, scale, 1),
    );
  }

  void _scheduleAutoMoveToNextHintedCell({
    Duration delay = const Duration(milliseconds: 100),
  }) {
    _autoMoveTimer?.cancel();
    _autoMoveTimer = Timer(delay, () {
      if (!mounted) return;
      final settings =
          _settings ?? (mounted ? context.read<AppSettingsProvider>() : null);
      if (settings == null || !settings.autoMoveEnabled) return;

      final provider = _coloringProvider;
      if (provider == null || provider.isComplete || provider.isStroking) {
        return;
      }
      final next = provider.nextFillable;
      if (next != null) {
        if (!_isCellVisibleOnScreen(next.$1, next.$2)) {
          _zoomToCell(next.$1, next.$2);
        }
      }
    });
  }

  Future<void> _saveArtwork(
    BuildContext context,
    ColoringProvider provider,
  ) async {
    if (_isPart) {
      // Parts never export their own PNG — the merged parent is saved by
      // PartSelectionScreen once every tile is done. Flush the save first:
      // markCompleted's all-parts check reads the _pct pref written there.
      await provider.saveProgress();
      final gallery =
          _galleryProvider ??
          (context.mounted ? context.read<GalleryProvider>() : null);
      if (gallery != null && provider.isComplete) {
        gallery.markCompleted(widget.art.id);
      }
      return;
    }
    final storageService =
        _storageService ??
        (context.mounted ? context.read<LocalStorageService>() : null);
    final databaseService =
        _databaseService ??
        (context.mounted ? context.read<DatabaseService>() : null);
    if (storageService == null || databaseService == null) return;
    final screenshotService = ScreenshotService(storageService);
    // This runs unawaited on every artwork completion; a full disk or a
    // capture failure must degrade like the null early-returns, not become an
    // uncaught async error.
    try {
      final pngBytes = await screenshotService.captureAsPng(_repaintKey);
      if (pngBytes == null) return;
      final path = await screenshotService.saveArtwork(
        pngBytes,
        widget.art.name,
      );
      if (path == null) return;
      try {
        final existingArtworks = await databaseService.getSavedArtworks();
        final old = existingArtworks
            .where((m) => m['pixel_art_id'] == widget.art.id)
            .firstOrNull;
        final oldPath = old?['file_path'] as String?;
        if (oldPath != null && oldPath.isNotEmpty && oldPath != path) {
          final oldFileName = oldPath.split('/').last;
          await storageService.deleteFile(oldFileName);
        }
      } catch (_) {}

      await databaseService.saveArtwork(
        UserArtwork(
          id: widget.art.id,
          pixelArtId: widget.art.id,
          name: widget.art.name,
          filePath: path,
          dateCreated: DateTime.now(),
          completionPercent: (provider.progress * 100).round(),
        ).toJson(),
      );
    } catch (_) {
      return;
    }
    if (context.mounted) {
      if (provider.isComplete) {
        context.read<GalleryProvider>().markCompleted(widget.art.id);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 12),
              Text('Artwork saved!'),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor: const Color(0xFF00B894),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}

/// A square icon+label action tile used inside the completion HUD. Renders
/// dimmed and non-interactive when [onTap] is null (e.g. GIF still rendering).
class _HudAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _HudAction({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onTap != null;
    final fg = enabled
        ? (isDark ? Colors.white70 : const Color(0xFF4A4458))
        : (isDark ? Colors.white30 : Colors.black26);
    final bg = enabled
        ? (isDark ? Colors.white.withAlpha(16) : Colors.black.withAlpha(10))
        : (isDark ? Colors.white10 : Colors.black12);
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isDark
                ? Colors.white.withAlpha(22)
                : Colors.black.withAlpha(18),
            width: 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: fg, size: 21),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: fg,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact metadata badge used in the "Up Next" recommendation card.
class _UpNextBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;

  const _UpNextBadge({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withAlpha(14) : Colors.black.withAlpha(8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark
              ? Colors.white.withAlpha(18)
              : Colors.black.withAlpha(10),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: isDark ? Colors.white54 : Colors.black45),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }
}

/// A shop row that plays a satisfying buy animation — the icon pops and a
/// green check sweeps in — when [onPurchase] reports a successful purchase.

Rect _calculateViewportRect(
  Matrix4 transform,
  Size viewerSize,
  double cellSize,
  PixelArt art,
) {
  if (viewerSize == Size.zero || art.gridWidth <= 0 || art.gridHeight <= 0) {
    return const Rect.fromLTRB(0, 0, 1, 1);
  }
  final scale = transform.getMaxScaleOnAxis();
  final tx = transform.entry(0, 3);
  final ty = transform.entry(1, 3);

  final canvasWidth = art.gridWidth * cellSize;
  final canvasHeight = art.gridHeight * cellSize;

  // The grid sits Center-ed inside the viewer, so its origin in child
  // coordinates is offset by the letterbox margins — subtract them or the
  // minimap viewport drifts (obvious on portrait art, where height is the
  // binding fit axis and the horizontal margin is large).
  final gridLeft = max(0.0, (viewerSize.width - canvasWidth) / 2);
  final gridTop = max(0.0, (viewerSize.height - canvasHeight) / 2);

  final left = (-tx / scale - gridLeft).clamp(0.0, canvasWidth);
  final top = (-ty / scale - gridTop).clamp(0.0, canvasHeight);
  final right = ((viewerSize.width - tx) / scale - gridLeft).clamp(
    0.0,
    canvasWidth,
  );
  final bottom = ((viewerSize.height - ty) / scale - gridTop).clamp(
    0.0,
    canvasHeight,
  );

  return Rect.fromLTRB(
    left / canvasWidth,
    top / canvasHeight,
    right / canvasWidth,
    bottom / canvasHeight,
  );
}

class _MiniMapPainter extends CustomPainter {
  final PixelArt art;
  final List<List<int>> filledGrid;
  final Map<int, Color> filledColors;

  /// Monotonic fill-state counter from the provider. The grid list is mutated
  /// in place, so comparing it by reference never detects changes — the
  /// version both fixes that staleness and lets zoom/pan frames skip this
  /// (whole-grid) repaint entirely.
  final int fillVersion;

  /// The provider's dirty-cell journal query; lets the baked map patch only
  /// the changed texels instead of re-rasterizing the whole grid per fill.
  final List<(int, int)>? Function(int sinceVersion)? changesSince;

  /// Whether the user is actively dragging/stroking across cells.
  final bool isStroking;

  _MiniMapPainter({
    required this.art,
    required this.filledGrid,
    required this.filledColors,
    required this.fillVersion,
    this.changesSince,
    this.isStroking = false,
  });

  // One texel per cell, baked once and patched incrementally — repainting all
  // W×H rects on every fill made stroke frames O(grid). Static so the cache
  // outlives painter instances (recreated per provider notify); keyed on art
  // id + fillVersion.
  static ui.Image? _cachedImage;
  static String _cachedArtId = '';
  static int _cachedFillVersion = -1;
  static int _lastStrokeBakeMs = 0;

  /// Frees the baked map; called from the coloring screen's dispose.
  static void releaseCache() {
    _cachedImage?.dispose();
    _cachedImage = null;
    _cachedArtId = '';
    _cachedFillVersion = -1;
    _lastStrokeBakeMs = 0;
  }

  Color _texelColor(int r, int c) {
    final val = art.grid[r][c];
    if (val <= 0) return const Color(0x00000000);
    final artColor = art.colorForNumber(val) ?? AppStyle.numberToColor(val);
    final isFilled =
        r < filledGrid.length &&
        c < filledGrid[r].length &&
        filledGrid[r][c] > 0;
    if (isFilled) return filledColors[val] ?? artColor;
    return Color.lerp(const Color(0xFFEEEEEE), artColor, 0.45)!;
  }

  void _updateImageIfNeeded(int width, int height) {
    if (_cachedImage != null &&
        _cachedArtId == art.id &&
        _cachedFillVersion == fillVersion) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (isStroking && _cachedImage != null && _cachedArtId == art.id) {
      // Throttle texture rasterization during active drag strokes to at most once per 350ms,
      // saving dozens of synchronous toImageSync calls per second.
      if (now - _lastStrokeBakeMs < 350) {
        return;
      }
    }
    _lastStrokeBakeMs = now;

    // Texels must stay exact — BlendMode.src replaces (an erase clears back
    // to the unfilled gray), and cell state is read fresh from the grid so
    // journal duplicates/ordering don't matter.
    final paint = Paint()
      ..isAntiAlias = false
      ..blendMode = BlendMode.src;

    final prior = _cachedImage;
    if (prior != null &&
        _cachedArtId == art.id &&
        prior.width == width &&
        prior.height == height) {
      final dirty = changesSince?.call(_cachedFillVersion);
      if (dirty != null) {
        final recorder = ui.PictureRecorder();
        final c = Canvas(recorder);
        c.drawImage(prior, Offset.zero, Paint()..isAntiAlias = false);
        for (final (r, col) in dirty) {
          if (r < 0 || r >= height || col < 0 || col >= width) continue;
          paint.color = _texelColor(r, col);
          c.drawRect(
            Rect.fromLTWH(col.toDouble(), r.toDouble(), 1.0, 1.0),
            paint,
          );
        }
        final picture = recorder.endRecording();
        _cachedImage = picture.toImageSync(width, height);
        picture.dispose();
        prior.dispose();
        _cachedFillVersion = fillVersion;
        return;
      }
    }

    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    for (var r = 0; r < height; r++) {
      for (var col = 0; col < width; col++) {
        final color = _texelColor(r, col);
        if (color.a == 0.0) continue;
        paint.color = color;
        c.drawRect(
          Rect.fromLTWH(col.toDouble(), r.toDouble(), 1.0, 1.0),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    prior?.dispose();
    _cachedImage = picture.toImageSync(width, height);
    picture.dispose();
    _cachedArtId = art.id;
    _cachedFillVersion = fillVersion;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (art.gridWidth <= 0 || art.gridHeight <= 0) return;
    _updateImageIfNeeded(art.gridWidth, art.gridHeight);
    final image = _cachedImage;
    if (image == null) return;
    // Bilinear scaling approximates the soft cell edges the anti-aliased
    // per-rect drawing produced at minimap scale.
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, art.gridWidth.toDouble(), art.gridHeight.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter oldDelegate) {
    if (oldDelegate.art != art) return true;
    if (oldDelegate.isStroking != isStroking) return true;
    if (oldDelegate.fillVersion == fillVersion) return false;
    if (isStroking && _cachedImage != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastStrokeBakeMs < 350) return false;
    }
    return true;
  }
}

class _MiniMapViewportPainter extends CustomPainter {
  final Rect viewportRect;

  _MiniMapViewportPainter({required this.viewportRect});

  static final Paint _vpPaint = Paint()
    ..color = Colors.cyan
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final vpRect = Rect.fromLTRB(
      viewportRect.left * size.width,
      viewportRect.top * size.height,
      viewportRect.right * size.width,
      viewportRect.bottom * size.height,
    );
    canvas.drawRect(vpRect, _vpPaint);
  }

  @override
  bool shouldRepaint(covariant _MiniMapViewportPainter oldDelegate) =>
      oldDelegate.viewportRect != viewportRect;
}

class _ProgressBarTrackPainter extends CustomPainter {
  final double progress;

  static final Paint _bgPaint = Paint()..color = Colors.grey.shade200;
  static final Paint _barPaint = Paint();
  static const List<Color> _gradientColors = [
    Color(0xFF81C784),
    Color(0xFF43A047),
  ];

  _ProgressBarTrackPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final r = Radius.circular(size.height / 2);
    final trackRRect = RRect.fromRectAndRadius(Offset.zero & size, r);
    canvas.drawRRect(trackRRect, _bgPaint);

    final fillWidth = size.width * progress.clamp(0.0, 1.0);
    if (fillWidth > 0) {
      final fillRect = Rect.fromLTWH(0, 0, fillWidth, size.height);
      _barPaint.shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, 0),
        _gradientColors,
      );
      canvas.save();
      canvas.clipRRect(trackRRect);
      canvas.drawRect(fillRect, _barPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressBarTrackPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _SideZoomButton extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;

  const _SideZoomButton({
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF232530) : const Color(0xFFF3F4F8),
          shape: BoxShape.circle,
          border: Border.all(
            color: isDark
                ? Colors.white.withAlpha(24)
                : Colors.black.withAlpha(14),
          ),
        ),
        child: Icon(
          icon,
          size: 19,
          color: isDark ? Colors.white : Colors.black87,
        ),
      ),
    );
  }
}

class _ProgressGiftsBar extends StatelessWidget {
  final double progress;
  final bool isStroking;

  const _ProgressGiftsBar({required this.progress, this.isStroking = false});

  Widget _buildGiftIcon(BuildContext context, int giftIndex, bool isUnlocked) {
    final Color color;
    if (giftIndex == 1) {
      color = const Color(0xFF00BCD4);
    } else if (giftIndex == 2) {
      color = const Color(0xFFFFB300);
    } else {
      color = const Color(0xFFE53935);
    }

    // Pop when a gift unlocks: quick scale bounce alongside the color change.
    return AnimatedScale(
      scale: isUnlocked ? 1.25 : 1.0,
      duration: const Duration(milliseconds: 450),
      curve: Curves.elasticOut,
      child: Icon(
        Icons.redeem_rounded,
        size: 18,
        color: isUnlocked ? color : color.withAlpha(100),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Moving LayoutBuilder outside the animation builder prevents layout passes
    // on every animation frame. When isStroking is true, duration is zero to
    // eliminate continuous ticker rebuilds during rapid swipe fills.
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = max(0.0, constraints.maxWidth - 46);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: progress.clamp(0.0, 1.0)),
          duration: isStroking
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, animated, _) {
            return Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 24,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 9,
                          height: 6,
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _ProgressBarTrackPainter(
                                progress: animated,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: (trackWidth * 0.30) - 8,
                          top: 3.5,
                          child: _buildGiftIcon(context, 1, animated >= 0.30),
                        ),
                        Positioned(
                          left: (trackWidth * 0.65) - 8,
                          top: 3.5,
                          child: _buildGiftIcon(context, 2, animated >= 0.65),
                        ),
                        Positioned(
                          left: trackWidth - 8,
                          top: 3.5,
                          child: _buildGiftIcon(context, 3, animated >= 1.0),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${(animated * 100).toStringAsFixed(1)}%',
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
