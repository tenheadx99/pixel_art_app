import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'l10n/app_localizations.dart';
import 'config/app_constants.dart';
import 'config/app_config.dart';
import 'config/flavor.dart';
import 'firebase_options.dart';
import 'data/services/remote_config_service.dart';
import 'data/services/economy_config_service.dart';
import 'data/services/local_storage_service.dart';
import 'data/services/database_service.dart';
import 'data/services/ad_service.dart';
import 'data/services/iap_service.dart';
import 'data/services/screenshot_service.dart';
import 'data/services/pixel_converter_service.dart';
import 'data/services/remote_catalog_service.dart';
import 'data/services/daily_pixel_service.dart';
import 'data/services/sound_service.dart';
import 'data/services/notification_service.dart';
import 'data/services/deep_link_service.dart';
import 'data/services/achievement_service.dart';
import 'data/services/app_config_service.dart';
import 'data/services/social_links_service.dart';
import 'data/services/analytics_service.dart';
import 'data/services/auth_service.dart';
import 'data/models/pixel_art.dart';
import 'providers/app_settings_provider.dart';
import 'providers/auth_provider.dart';
import 'ui/widgets/pixel_grid.dart';
import 'providers/coloring_provider.dart';
import 'providers/gallery_provider.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme/app_style.dart';

// Re-exported: isVersionOlder predates config/version_utils.dart and existing
// callers/tests import it from here.
export 'config/version_utils.dart' show isVersionOlder;

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// True once Firebase has been initialized in [bootstrapApp] so the per-app
/// bootstrap can skip re-initializing it (a second init throws duplicate-app).
bool _firebaseReady = false;

Future<void> main() async {
  // Catch async errors outside the Flutter framework and route them to
  // Crashlytics (when available); the body's own try/catch keeps boot resilient.
  runZonedGuarded(
    () async {
      await bootstrapApp();
    },
    (error, stack) {
      if (_firebaseReady) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      }
    },
  );
}

/// Shared entrypoint logic used by every flavor's `main_*.dart`. The active
/// flavor is resolved from the `FLAVOR` dart-define via [currentFlavor].
Future<void> bootstrapApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Apply per-flavor monetization toggles before Firebase/ad/IAP init.
  final flavor = FlavorConfig.current;
  AppConfig.disableAds = !flavor.adsEnabled;
  AppConfig.disableIap = !flavor.iapEnabled;
  AppConfig.disableFullScreenAds = !flavor.fullScreenAdsEnabled;
  AppConfig.disableBannerAds = !flavor.bannerAdsEnabled;

  // Warm the fragment shader before any grid paints; without this the
  // first frame falls back to a whole-grid CPU bake. Fire-and-forget —
  // PixelGrid retries on its own if this hasn't finished (or failed).
  if (flavor.cellStyle == CellRenderStyle.gem) {
    PixelGrid.preloadGemShader();
  } else if (flavor.cellStyle == CellRenderStyle.crossStitch) {
    PixelGrid.preloadCrossStitchShader();
  } else if (flavor.cellStyle == CellRenderStyle.flat) {
    PixelGrid.preloadFlatShader();
  } else if (flavor.cellStyle == CellRenderStyle.voxel) {
    PixelGrid.preloadVoxelShader();
  } else if (flavor.cellStyle == CellRenderStyle.brick) {
    PixelGrid.preloadBrickShader();
  } else if (flavor.cellStyle == CellRenderStyle.bead) {
    PixelGrid.preloadBeadShader();
  } else if (flavor.cellStyle == CellRenderStyle.glow) {
    PixelGrid.preloadGlowShader();
  } else if (flavor.cellStyle == CellRenderStyle.mosaic) {
    PixelGrid.preloadMosaicShader();
  } else if (flavor.cellStyle == CellRenderStyle.sticker) {
    PixelGrid.preloadStickerShader();
  } else if (flavor.cellStyle == CellRenderStyle.quilt) {
    PixelGrid.preloadQuiltShader();
  } else if (flavor.cellStyle == CellRenderStyle.knit) {
    PixelGrid.preloadKnitShader();
  }

  // Initialize Firebase early so Crashlytics can capture errors from the very
  // start. Guarded so a Firebase misconfig never blocks core gameplay.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    _firebaseReady = true;
    // Cap Firestore offline persistence cache at 50 MB to prevent unbounded
    // disk growth on long-lived installs.
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: 50 * 1024 * 1024,
      );
    } catch (_) {}
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    final crashlytics = FirebaseCrashlytics.instance;
    // Framework (build/layout/paint) errors → Crashlytics.
    FlutterError.onError = crashlytics.recordFlutterFatalError;
    // Uncaught errors on the platform dispatcher → Crashlytics.
    WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
      crashlytics.recordError(error, stack, fatal: true);
      return true;
    };
  } catch (e, st) {
    FlutterError.presentError(
      FlutterErrorDetails(exception: e, stack: st, library: 'bootstrap'),
    );
  }

  await _updatePreferredOrientations();
  runApp(const AppBootstrap());
}

bool? _lastLargeScreenOrientation;

/// Allows all orientations on tablets and unfolded foldables (`shortestSide >= 600`),
/// while keeping compact phones locked to portrait.
Future<void> _updatePreferredOrientations() async {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return;
  final view = views.first;
  final dpr = view.devicePixelRatio > 0 ? view.devicePixelRatio : 1.0;
  final isLargeScreen = (view.physicalSize / dpr).shortestSide >= 600.0;
  if (_lastLargeScreenOrientation == isLargeScreen) return;
  _lastLargeScreenOrientation = isLargeScreen;

  await SystemChrome.setPreferredOrientations(
    isLargeScreen
        ? DeviceOrientation.values
        : const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
  );
}

class AppDependencies {
  final LocalStorageService localStorageService;
  final DatabaseService databaseService;
  final IAPService iapService;
  final ScreenshotService screenshotService;
  final SoundService soundService;
  final RemoteCatalogService remoteCatalogService;
  final DailyPixelService dailyPixelService;

  const AppDependencies({
    required this.localStorageService,
    required this.databaseService,
    required this.iapService,
    required this.screenshotService,
    required this.soundService,
    required this.remoteCatalogService,
    required this.dailyPixelService,
  });

  void dispose() {
    iapService.dispose();
    soundService.dispose();
  }
}

class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap>
    with WidgetsBindingObserver {
  AppDependencies? _dependencies;
  List<PixelArt> _preMadeArts = [];
  bool _ready = false;
  bool _bootstrapError = false;
  DateTime? _lastBackgroundedAt;
  DateTime? _lastCatalogFetchAt;
  static const Duration _catalogRefreshCooldown = Duration(minutes: 15);

  @override
  void initState() {
    super.initState();
    _lastCatalogFetchAt = DateTime.now();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  void _maybeRefreshCatalogOnResume() {
    final lastFetch = _lastCatalogFetchAt;
    final now = DateTime.now();
    if (lastFetch != null &&
        now.difference(lastFetch) < _catalogRefreshCooldown) {
      // Even when skipping the remote fetch, re-evaluate time-based metadata
      // (expired tagExpiresAt badges, seasonal windows) on foreground resume.
      final ctx = appNavigatorKey.currentContext;
      if (ctx != null) {
        try {
          ctx.read<GalleryProvider>().refreshEphemeralMetadata();
        } catch (_) {}
      }
      return; // Skip heavy remote fetch & JSON deserialization on quick app switches
    }
    _lastCatalogFetchAt = now;

    AppConfigService().refreshVersion();
    final remoteCatalog = _dependencies?.remoteCatalogService;
    if (remoteCatalog != null) {
      remoteCatalog.fetchCatalog(_preMadeArts).then((merged) async {
        try {
          final catalog = await remoteCatalog.withRestoredCachedArts(
            merged ?? _preMadeArts,
          );
          if (mounted && appNavigatorKey.currentContext != null) {
            final gallery = appNavigatorKey.currentContext!
                .read<GalleryProvider>();
            gallery.updateCatalog(
              catalog,
              retiredIds: remoteCatalog.retiredIds,
            );
          }
        } catch (_) {}
      });
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _updatePreferredOrientations();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _lastBackgroundedAt = DateTime.now();
      // Pause ambient audio playback so audio threads, decoder and CPU wake locks sleep.
      _dependencies?.soundService.pauseAmbientOnBackground();

      // Immediately flush any in-progress coloring progress to disk so background
      // termination (LMK) does not lose recent strokes.
      final currentCtx = appNavigatorKey.currentContext;
      if (currentCtx != null) {
        try {
          currentCtx.read<ColoringProvider>().saveProgress();
        } catch (_) {}
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final wasBackgroundedAt = _lastBackgroundedAt;
      _lastBackgroundedAt = null;

      _dependencies?.soundService.resumeAmbientOnForeground();

      if (_ready) {
        // Cooldown-throttled catalog check (at most once every 15 minutes) to ensure
        // resume from background to foreground remains instantaneous and smooth.
        _maybeRefreshCatalogOnResume();

        // Only show AppOpenAd if the app was backgrounded for at least 3 seconds,
        // and defer until post-frame so the Flutter SurfaceView is active and touches work.
        final backgroundDuration = wasBackgroundedAt != null
            ? DateTime.now().difference(wasBackgroundedAt)
            : Duration.zero;

        if (backgroundDuration.inSeconds >= 3) {
          final storage = _dependencies?.localStorageService;
          // Lifetime Pro, Remove Ads, or an unexpired Plus subscription all suppress the ad.
          final shouldRemoveAds =
              (storage?.getBool(AppConstants.proPrefKey) ?? false) ||
              (storage?.getBool(AppConstants.removeAdsPrefKey) ?? false) ||
              (storage?.getInt(AppConstants.plusExpiryPrefKey) ?? 0) >
                  DateTime.now().millisecondsSinceEpoch;

          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            AdService().showAppOpenAdIfAvailable(isProUser: shouldRemoveAds);
          });
        }
      }
    }
  }

  /// Wraps the real bootstrap with a timeout + catch so the splash always
  /// resolves: either into the app or a recoverable error screen (rather than
  /// freezing forever if a step hangs or a critical service throws).
  Future<void> _bootstrap() async {
    final splashStart = DateTime.now();
    try {
      await _runBootstrap(splashStart).timeout(const Duration(seconds: 30));
    } catch (e, st) {
      if (_firebaseReady) {
        FirebaseCrashlytics.instance.recordError(
          e,
          st,
          reason: 'bootstrap failed',
        );
      }
      if (!mounted) return;
      setState(() => _bootstrapError = true);
    }
  }

  Future<void> _runBootstrap(DateTime splashStart) async {
    final localStorageService = LocalStorageService();
    await localStorageService.init();

    // AdService persists its per-day interstitial cap through this.
    AdService().attachStorage(localStorageService);
    AppConfigService().attachStorage(localStorageService);
    RemoteConfigService().attachStorage(localStorageService);
    SocialLinksService().attachStorage(localStorageService);

    // Remote Config + Firestore ads config + dynamic app updates.
    // Run before AdService().initialize() so Firestore ad IDs are synced before
    // AdService preloads AppOpen / Rewarded ads.
    try {
      await Future.wait([
        AnalyticsService().init(flavorName: currentFlavor.name),
        RemoteConfigService().initialize(),
        EconomyConfigService().initialize(),
        AppConfigService().initialize(),
        SocialLinksService().initialize(storage: localStorageService),
        AchievementService().initialize(),
      ]).timeout(const Duration(seconds: 5));
    } catch (e) {
      // Remote Config/PackageInfo are non-critical; continue with defaults.
    }

    // UMP consent + Mobile Ads SDK init runs concurrently with local service
    // setup (Sound, Notifications, DeepLinks) after Firestore ad IDs are ready.
    final adInitFuture = AdService().initialize();

    final soundService = SoundService();
    await soundService.init();

    // Local reminders and live FCM push notifications with rich images.
    await NotificationService.instance.init();
    NotificationService.instance.initPushNotifications(currentFlavor.name);
    // Deep links and Android App Links
    DeepLinkService.instance.init();

    final deps = AppDependencies(
      localStorageService: localStorageService,
      databaseService: DatabaseService(),
      iapService: IAPService(),
      screenshotService: ScreenshotService(localStorageService),
      soundService: soundService,
      remoteCatalogService: RemoteCatalogService(localStorageService),
      dailyPixelService: DailyPixelService(localStorageService),
    );

    try {
      await deps.iapService.initialize().timeout(const Duration(seconds: 4));
    } catch (_) {
      // Store/IAP unavailable or timed out; continue
    }

    final preMade = await PixelConverterService().loadPreMadeAssets();

    // First-ever session: no full-screen ads (AdService checks this flag).
    final hadFirstSession = localStorageService.getBool('had_first_session');
    localStorageService.setBool('had_first_session', true);

    // Initialize session state (returning Google/Email user)
    await AuthService().initialize();

    try {
      await adInitFuture.timeout(const Duration(seconds: 6));
    } catch (_) {
      // Ad init timed out or delayed; continue
    }

    AdService().isFirstSession = !hadFirstSession;
    if (AdService().isInitialized) {
      if (AppConfig.showAds && !AppConfig.disableAds) {
        AdService()
          ..loadAppOpenAd()
          // Warm the rewarded cache so the first watch-ad tap shows instantly.
          // Not gated by isFirstSession: rewarded ads are user-initiated.
          ..preloadRewardedAd();
      }
    }

    // Ensure splash entrance animation has time to settle smoothly so the
    // user experiences a clean, single splash screen without flickering.
    final elapsed = DateTime.now().difference(splashStart);
    const minSplashDuration = Duration(milliseconds: 1500);
    if (elapsed < minSplashDuration) {
      await Future.delayed(minSplashDuration - elapsed);
    }

    if (!mounted) return;
    setState(() {
      _dependencies = deps;
      _preMadeArts = preMade;
      _ready = true;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dependencies?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_bootstrapError) {
      return _AppShell(
        child: _BootstrapErrorScreen(
          onRetry: () {
            setState(() => _bootstrapError = false);
            _bootstrap();
          },
        ),
      );
    }

    if (!_ready || _dependencies == null) {
      return const _AppShell(
        child: SplashScreen(loadingMessage: 'Preparing Pixel Art...'),
      );
    }

    return MultiProvider(
      providers: [
        Provider<LocalStorageService>.value(
          value: _dependencies!.localStorageService,
        ),
        Provider<DatabaseService>.value(value: _dependencies!.databaseService),
        Provider<IAPService>.value(value: _dependencies!.iapService),
        Provider<AdService>.value(value: AdService()),
        Provider<SoundService>.value(value: _dependencies!.soundService),
        ChangeNotifierProvider<SocialLinksService>.value(
          value: SocialLinksService(),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(_dependencies!.localStorageService),
        ),
        ChangeNotifierProvider<AppSettingsProvider>(
          create: (_) {
            final provider = AppSettingsProvider(
              _dependencies!.localStorageService,
            );
            // Settings are loaded here; reminder sync / permission request
            // is deferred to the artwork listing screen (HomeScreen).
            provider.loadSettings();
            provider.listenToIAP(_dependencies!.iapService.purchaseStream);
            // Re-deliver past purchases (e.g. Pro after a reinstall); must
            // run after listenToIAP so the restored events are observed.
            _dependencies!.iapService.restorePurchases();
            return provider;
          },
        ),
        ChangeNotifierProvider<GalleryProvider>(
          create: (context) {
            final provider = GalleryProvider(
              _dependencies!.localStorageService,
              _dependencies!.databaseService,
              _dependencies!.remoteCatalogService,
              _dependencies!.dailyPixelService,
            );
            provider.loadCatalog(_preMadeArts);
            // Bundled art shows immediately; the admin-published Firestore
            // catalog (new artworks + overrides) merges in when the fetch
            // lands. Unchanged catalogs are served from Firestore's local
            // cache, so this is one doc read on most launches.
            final remoteCatalog = _dependencies!.remoteCatalogService;
            remoteCatalog.fetchCatalog(_preMadeArts).then((merged) async {
              // Runs on both outcomes: cached remote artworks the user has
              // progress on must survive a failed fetch (offline) too. The
              // catch keeps a surprise throw in this unawaited chain from
              // surfacing as a fatal uncaught async error — the bundled
              // catalog is already showing, so degrading silently is correct.
              try {
                final catalog = await remoteCatalog.withRestoredCachedArts(
                  merged ?? _preMadeArts,
                );
                provider.updateCatalog(
                  catalog,
                  retiredIds: remoteCatalog.retiredIds,
                );
                // Pin today's daily only once the merged catalog is in, so an
                // admin-scheduled remote artwork can actually be found.
                provider.resolveDailyArt();
              } catch (_) {}
            });
            return provider;
          },
        ),
        ChangeNotifierProvider<ColoringProvider>(
          create: (context) =>
              ColoringProvider(_dependencies!.localStorageService),
        ),
      ],
      child: const _AppShellWithDeps(),
    );
  }
}

/// Shown when bootstrap fails or times out, instead of an endless splash.
/// Offers a retry so a transient failure (e.g. cold start while offline) is
/// recoverable without a force-kill.
class _BootstrapErrorScreen extends StatelessWidget {
  final VoidCallback onRetry;

  const _BootstrapErrorScreen({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 56),
              const SizedBox(height: 16),
              Text(
                'Something went wrong while starting up.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Please check your connection and try again.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppShell extends StatelessWidget {
  final Widget child;

  const _AppShell({required this.child});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: FlavorConfig.current.appName,
      debugShowCheckedModeBanner: false,
      theme: AppStyle.lightTheme(),
      darkTheme: AppStyle.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );
  }
}

class _AppShellWithDeps extends StatelessWidget {
  const _AppShellWithDeps();

  @override
  Widget build(BuildContext context) {
    final storage = context.read<LocalStorageService>();
    final hasSeenOnboarding = storage.getBool('has_seen_onboarding');

    return Consumer<AppSettingsProvider>(
      builder: (context, settings, _) {
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          title: FlavorConfig.current.appName,
          debugShowCheckedModeBanner: false,
          themeMode: settings.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          theme: AppStyle.lightTheme(),
          darkTheme: AppStyle.darkTheme(),
          locale: settings.appLocale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [AnalyticsService().observer],
          home: hasSeenOnboarding
              ? const HomeScreen()
              : const OnboardingScreen(),
        );
      },
    );
  }
}
