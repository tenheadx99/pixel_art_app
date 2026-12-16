import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../motion.dart';
import '../widgets/entrance.dart';
import '../widgets/juicy_animations.dart';
import '../../data/services/analytics_service.dart';
import '../../l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import '../../providers/gallery_provider.dart';
import '../../providers/app_settings_provider.dart';
import '../../config/app_config.dart';
import '../../data/models/pixel_art.dart';
import '../../data/models/split_art.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/remote_config_service.dart';
import '../../data/services/update_service.dart';
import '../widgets/ad_banner.dart';
import '../widgets/native_ad_card.dart';
import '../widgets/art_preview_painter.dart';
import '../widgets/favorite_heart_button.dart';
import '../widgets/scroll_to_top_pill.dart';
import '../widgets/coin_fly.dart';
import '../widgets/pressable.dart';
import '../widgets/rolling_count.dart';
import '../widgets/festive_campaign_dialog.dart';
import '../widgets/reward_popup.dart';
import '../../data/services/local_storage_service.dart';
import '../widgets/diamond_shop_sheet.dart';
import '../widgets/in_app_update_card.dart';
import '../../data/services/economy_config_service.dart';
import '../widgets/transitions.dart';
import '../../data/services/ad_service.dart';
import '../../ui/theme/app_style.dart';
import '../responsive.dart';
import '../../ui/screens/coloring_screen.dart';
import '../../ui/screens/part_selection_screen.dart';
import '../../ui/screens/paywall_screen.dart';
import '../../ui/screens/profile_screen.dart';
import '../../ui/screens/artwork_list_screen.dart';
import '../../ui/screens/more_apps_screen.dart';
import '../widgets/pixel_art_card.dart';
import '../../config/flavor.dart';
import 'package:collection/collection.dart';
import '../../data/models/home_engagement_config.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  // Coin bursts fly to the header's diamond chip, which pulses on arrival.
  final GlobalKey _diamondChipKey = GlobalKey();
  bool _diamondChipPulse = false;
  String? _lastCheckedCampaignId;

  void _pulseDiamondChip() {
    if (!mounted) return;
    setState(() => _diamondChipPulse = true);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _diamondChipPulse = false);
    });
  }

  @override
  void initState() {
    super.initState();
    // Reminders deep-link to Daily Art. The flag may already be set from a
    // cold-start launch payload, or flip later when a reminder is tapped while
    // the app is running.
    final requested = NotificationService.instance.dailyArtRequested;
    requested.addListener(_handleDailyArtRequest);
    if (requested.value) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handleDailyArtRequest(),
      );
    }
    final pendingArt = NotificationService.instance.pendingArtworkId;
    pendingArt.addListener(_handlePendingArtwork);
    if (pendingArt.value != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handlePendingArtwork(),
      );
    }
    final pendingCat = NotificationService.instance.pendingCategory;
    pendingCat.addListener(_handlePendingCategory);
    if (pendingCat.value != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handlePendingCategory(),
      );
    }
    final pendingShop = NotificationService.instance.pendingShopRequested;
    pendingShop.addListener(_handlePendingShop);
    if (pendingShop.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handlePendingShop());
    }
    // Surface the 50 diamond welcome bonus for new users on first time launch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = context.read<AppSettingsProvider>();
      final welcomeAward = settings.checkAndClaimWelcomeBonus();
      if (welcomeAward > 0) {
        showRewardPopup(
          context,
          icon: Icons.diamond_rounded,
          title: 'Welcome Bonus!',
          subtitle: 'Enjoy 50 free diamonds to start your pixel art journey!',
          diamonds: welcomeAward,
          buttonLabel: 'Claim Bonus',
          badgeColors: const [Color(0xFFFFD24C), Color(0xFFFF9D2E)],
        );
      } else {
        final award = settings.maybeClaimDailyPlusStipend();
        if (award > 0) {
          showRewardPopup(
            context,
            icon: Icons.workspace_premium_rounded,
            title: 'VIP Daily Reward!',
            subtitle:
                'Thank you for being a Plus Member! Here is your daily VIP diamond stipend.',
            diamonds: award,
            buttonLabel: 'Claim VIP Diamonds',
            badgeColors: const [Color(0xFFFFD700), Color(0xFFFF9D2E)],
          );
        }
      }
      // Check for Google Play Flexible in-app updates
      AppUpdateService().checkForUpdate(context: context);
      // Sync reminders and request notification permission on artwork listing screen
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        settings.syncDailyReminders();
      });
      // Schedule streak-at-risk notification (7 PM if streak > 0 and not done today)
      final gallery = context.read<GalleryProvider>();
      NotificationService.instance.scheduleStreakAtRiskReminder(
        currentStreak: gallery.dailyStreak,
        todayCompleted: gallery.todayCompleted,
      );
      // Check if there is an active festive/seasonal campaign
      _checkFestiveCampaign();
    });
    // Listen to economy config updates (e.g. admin toggling shop status)
    EconomyConfigService().addListener(_onEconomyConfigChanged);
  }

  void _onEconomyConfigChanged() {
    if (mounted) setState(() {});
  }

  void _checkFestiveCampaign() {
    if (!mounted) return;
    final gallery = context.read<GalleryProvider>();
    final campaign = gallery.festiveCampaign;
    if (campaign == null || !campaign.isActiveNow) return;

    _lastCheckedCampaignId = campaign.campaignId;

    final storage = context.read<LocalStorageService>();
    final claimKey = 'festive_claimed_${campaign.campaignId}';
    if (storage.getBool(claimKey, defaultValue: false)) return;

    showFestiveCampaignDialog(
      context,
      campaign: campaign,
      onClaim: () {
        storage.setBool(claimKey, true);
        if (campaign.rewardDiamonds > 0) {
          final settings = context.read<AppSettingsProvider>();
          settings.addDiamonds(
            campaign.rewardDiamonds,
            source: 'festive_campaign_bonus',
          );
          _pulseDiamondChip();
        }
        if (campaign.targetType == 'category' &&
            campaign.targetId != null &&
            campaign.targetId!.isNotEmpty) {
          final cat = campaign.targetId!;
          if (gallery.categories.contains(cat)) {
            gallery.setCategory(cat);
          }
        }
      },
    );
  }

  void _handleDailyArtRequest() {
    final notifier = NotificationService.instance.dailyArtRequested;
    if (!notifier.value || !mounted) return;
    notifier.value = false;
    final art = context.read<GalleryProvider>().dailyArt;
    if (art != null) _openColoring(context, art);
  }

  void _handlePendingArtwork() {
    final notifier = NotificationService.instance.pendingArtworkId;
    final artId = notifier.value;
    if (artId == null || !mounted) return;
    notifier.value = null;
    final gallery = context.read<GalleryProvider>();
    final art = gallery.catalog.firstWhereOrNull((a) => a.id == artId);
    if (art != null) _openColoring(context, art);
  }

  void _handlePendingCategory() {
    final notifier = NotificationService.instance.pendingCategory;
    final category = notifier.value;
    if (category == null || !mounted) return;
    notifier.value = null;
    final gallery = context.read<GalleryProvider>();
    if (gallery.categories.contains(category)) {
      gallery.setCategory(category);
    }
  }

  void _handlePendingShop() {
    final notifier = NotificationService.instance.pendingShopRequested;
    if (!notifier.value || !mounted) return;
    notifier.value = false;
    DiamondShopSheet.show(context);
  }

  @override
  void dispose() {
    EconomyConfigService().removeListener(_onEconomyConfigChanged);
    NotificationService.instance.dailyArtRequested.removeListener(
      _handleDailyArtRequest,
    );
    NotificationService.instance.pendingArtworkId.removeListener(
      _handlePendingArtwork,
    );
    NotificationService.instance.pendingCategory.removeListener(
      _handlePendingCategory,
    );
    NotificationService.instance.pendingShopRequested.removeListener(
      _handlePendingShop,
    );
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<GalleryProvider, AppSettingsProvider>(
      builder: (context, gallery, settings, _) {
        gallery.checkAndGrantPlusMonthlyFreeze(settings.isPlusActive);

        final campaign = gallery.festiveCampaign;
        if (campaign != null &&
            campaign.isActiveNow &&
            _lastCheckedCampaignId != campaign.campaignId) {
          _lastCheckedCampaignId = campaign.campaignId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _checkFestiveCampaign();
          });
        }

        // Filter + sort once per rebuild; the getter recomputes on each call
        // and the grid delegate would otherwise hit it per item.
        final catalog = gallery.filteredCatalog;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final shouldExit = await _showExitConfirmationDialog(context);
            if (shouldExit && context.mounted) {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            body: CustomScrollView(
              controller: _scrollController,
              slivers: [
                _buildHeader(context, gallery, settings),
                const SliverToBoxAdapter(child: InAppUpdateCard()),
                if (gallery.dailyArt != null ||
                    gallery.inProgressArts.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      Responsive.isExpanded(context) ? 24 : 16,
                      12,
                      Responsive.isExpanded(context) ? 24 : 16,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Builder(
                        builder: (context) {
                          final dailyBanner = gallery.dailyArt == null
                              ? null
                              : _DailyPixelBanner(
                                  gallery: gallery,
                                  onPlay: () {
                                    AnalyticsService().logDailyPixelTapped(
                                      artId: gallery.dailyArt!.id,
                                      title: gallery.dailyArt!.name,
                                      completedToday:
                                          gallery.dailyCompletedToday,
                                    );
                                    _openColoring(context, gallery.dailyArt!);
                                  },
                                  showBonusClaim:
                                      _canEarnDiamondsViaAd &&
                                      !settings.dailyStreakBonusClaimedToday,
                                  bonusAmount:
                                      RemoteConfigService().dailyStreakAdBonus,
                                  onClaimBonus: _claimDailyStreakBonus,
                                );
                          final continueRow = gallery.inProgressArts.isEmpty
                              ? null
                              : _ContinueRow(
                                  gallery: gallery,
                                  onOpen: (art) {
                                    AnalyticsService().logContinueRowTapped(
                                      artId: art.id,
                                      title: art.name,
                                      progressPct: gallery.artProgressPercent(
                                        art,
                                      ),
                                    );
                                    _openColoring(context, art);
                                  },
                                );

                          if (Responsive.isExpanded(context)) {
                            if (dailyBanner != null && continueRow != null) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 5, child: dailyBanner),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 6, child: continueRow),
                                ],
                              );
                            }
                            if (dailyBanner != null) {
                              return Align(
                                alignment: Alignment.centerLeft,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 760,
                                  ),
                                  child: dailyBanner,
                                ),
                              );
                            }
                            return continueRow!;
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ?dailyBanner,
                              if (dailyBanner != null && continueRow != null)
                                const SizedBox(height: 16),
                              ?continueRow,
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                if (gallery.isLoading)
                  const _SkeletonGrid()
                else if (catalog.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyState(
                      gallery: gallery,
                      onClear: () {
                        _searchController.clear();
                        gallery.clearFilters();
                      },
                    ),
                  )
                else if (gallery.shouldShowShelves) ...[
                  SliverToBoxAdapter(
                    child: _ShelvesTopBar(
                      gallery: gallery,
                      totalCount: catalog.length,
                    ),
                  ),
                  ..._buildShelvesSlivers(gallery, settings, catalog),
                ] else ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    sliver: SliverToBoxAdapter(
                      child: _CategoryFilter(
                        gallery: gallery,
                        searchController: _searchController,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _ResultsCount(
                      gallery: gallery,
                      count: catalog.length,
                      onClear: () {
                        _searchController.clear();
                        gallery.clearFilters();
                      },
                    ),
                  ),
                  ..._buildCatalogSlivers(gallery, settings, catalog),
                ],
              ],
            ),
            // Camera/Gallery stay reachable via the header icons; the bottom
            // slot is dedicated to the banner ad (free users only).
            floatingActionButton: ScrollToTopPill(
              controller: _scrollController,
            ),
            bottomNavigationBar: settings.shouldRemoveAds
                ? null
                : const SafeArea(child: AdBanner()),
          ),
        );
      },
    );
  }

  /// Curated horizontal shelves view for the "All" tab when no narrowing filter
  /// is active. Replaces endless single-file vertical scrolling with thematic rows.
  List<Widget> _buildShelvesSlivers(
    GalleryProvider gallery,
    AppSettingsProvider settings,
    List<PixelArt> catalog,
  ) {
    final slivers = <Widget>[];

    final engagement = gallery.homeEngagement;
    if (engagement != null) {
      if (engagement.heroBannerEnabled) {
        slivers.add(
          SliverToBoxAdapter(child: _buildHeroBanner(engagement, gallery)),
        );
      }
      if (engagement.dailySpotlightEnabled) {
        final spotlightArt =
            engagement.dailySpotlightArtId != null &&
                engagement.dailySpotlightArtId!.isNotEmpty
            ? gallery.catalog.firstWhereOrNull(
                (a) => a.id == engagement.dailySpotlightArtId,
              )
            : gallery.catalog.firstWhereOrNull(
                (a) => !gallery.isCompleted(a.id),
              );
        if (spotlightArt != null) {
          slivers.add(
            SliverToBoxAdapter(
              child: _buildDailySpotlight(engagement, spotlightArt),
            ),
          );
        }
      }
      if (engagement.mysteryGiftBoxEnabled) {
        slivers.add(
          SliverToBoxAdapter(child: _buildMysteryGiftBox(engagement, settings)),
        );
      }
    }

    var shelfCount = 0;
    for (final shelf in gallery.activeShelves) {
      final items = gallery.itemsForShelf(shelf);
      if (items.isEmpty) continue;

      if (!settings.shouldRemoveAds && shelfCount > 0 && shelfCount % 3 == 0) {
        slivers.add(const SliverToBoxAdapter(child: NativeAdCard()));
      }

      void onSeeAll() async {
        await Navigator.push(
          context,
          fadeThroughRoute(
            ArtworkListScreen(
              title: shelf.title,
              category: shelf.type == 'category' ? shelf.category : null,
              artworks: items,
            ),
            name: 'artwork_list_${shelf.id}',
          ),
        );
        if (!mounted) return;
        gallery.refresh();
      }

      slivers.add(
        SliverToBoxAdapter(
          child: _ArtworkShelf(
            title: shelf.title,
            emoji: shelf.emoji,
            subtitle: shelf.subtitle ?? '${items.length} artworks',
            items: items,
            gallery: gallery,
            settings: settings,
            onTapArt: (art) => _openColoring(context, art),
            onFavorite: (art) => gallery.toggleFavorite(art.id),
            onSeeAll: onSeeAll,
          ),
        ),
      );
      shelfCount++;
    }

    // Bottom Switcher Banner to explore full grid
    slivers.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppStyle.primary.withAlpha(30),
                  AppStyle.primary.withAlpha(12),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppStyle.primary.withAlpha(40),
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppStyle.primary.withAlpha(35),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.grid_view_rounded,
                    color: AppStyle.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Want to view all at once?',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Browse in classic 2-column grid mode',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      fadeThroughRoute(
                        ArtworkListScreen(
                          title: 'All Artworks',
                          artworks: gallery.catalog,
                        ),
                        name: 'all_artworks',
                      ),
                    );
                    if (!mounted) return;
                    gallery.refresh();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppStyle.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  child: const Text(
                    'View All',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return slivers;
  }

  Widget _buildHeroBanner(
    HomeEngagementConfig engagement,
    GalleryProvider gallery,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _handleHeroBannerTap(engagement, gallery),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: engagement.gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: engagement.gradientColors.first.withAlpha(80),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          engagement.heroBannerBadge.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        engagement.heroBannerTitle,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        engagement.heroBannerSubtitle,
                        style: TextStyle(
                          color: Colors.white.withAlpha(225),
                          fontSize: 12,
                          height: 1.3,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(50),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleHeroBannerTap(
    HomeEngagementConfig engagement,
    GalleryProvider gallery,
  ) {
    final type = engagement.heroBannerTargetType.toLowerCase();
    final targetId = engagement.heroBannerTargetId?.trim();

    if (type == 'category' && targetId != null && targetId.isNotEmpty) {
      if (gallery.categories.contains(targetId)) {
        gallery.setCategory(targetId);
        final items = gallery.artworksForCategory(targetId);
        if (items.isNotEmpty) {
          Navigator.push(
            context,
            fadeThroughRoute(
              ArtworkListScreen(
                title: targetId,
                category: targetId,
                artworks: items,
              ),
              name: 'artwork_list_$targetId',
            ),
          );
          return;
        }
      }
    } else if (type == 'artwork' && targetId != null && targetId.isNotEmpty) {
      final art = gallery.catalog.firstWhereOrNull((a) => a.id == targetId);
      if (art != null) {
        _openColoring(context, art);
        return;
      }
    } else if (type == 'shelf' && targetId != null && targetId.isNotEmpty) {
      final shelf = gallery.activeShelves.firstWhereOrNull(
        (s) => s.id == targetId,
      );
      if (shelf != null) {
        final items = gallery.itemsForShelf(shelf);
        Navigator.push(
          context,
          fadeThroughRoute(
            ArtworkListScreen(
              title: shelf.title,
              category: shelf.type == 'category' ? shelf.category : null,
              artworks: items,
            ),
            name: 'artwork_list_${shelf.id}',
          ),
        );
        return;
      }
    } else if (type == 'shop') {
      DiamondShopSheet.show(context);
      return;
    }

    // Default Fallback: Open all artworks so tap ALWAYS does something delightful!
    Navigator.push(
      context,
      fadeThroughRoute(
        ArtworkListScreen(
          title: engagement.heroBannerTitle.isNotEmpty
              ? engagement.heroBannerTitle
              : 'Featured Artworks',
          artworks: gallery.catalog,
        ),
        name: 'hero_banner_artworks',
      ),
    );
  }

  Widget _buildDailySpotlight(HomeEngagementConfig engagement, PixelArt art) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Material(
        color: isDark ? const Color(0xFF2A2318) : const Color(0xFFFFF9EE),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openColoring(context, art),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFFFFB703).withAlpha(100),
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 52,
                    height: 52,
                    color: isDark ? Colors.black26 : Colors.white,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: art.gridWidth / art.gridHeight,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: ArtPreviewPainter(
                              art: art,
                              isCompleted: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Text('⭐', style: TextStyle(fontSize: 12)),
                          const SizedBox(width: 4),
                          Text(
                            engagement.dailySpotlightTitle.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFE68A00),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        art.name,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${art.category} · ${art.gridWidth}×${art.gridHeight} · ${art.difficulty}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFB703), Color(0xFFFB8500)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.palette_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Color',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMysteryGiftBox(
    HomeEngagementConfig engagement,
    AppSettingsProvider settings,
  ) {
    final storage = context.read<LocalStorageService>();
    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    final claimKey = 'mystery_gift_claimed_$todayStr';
    final isClaimed = storage.getBool(claimKey, defaultValue: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Material(
        color: isDark ? const Color(0xFF261D33) : const Color(0xFFF7F0FF),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (isClaimed) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    "You've already claimed today's Mystery Gift! Come back tomorrow 🎉",
                  ),
                  duration: Duration(seconds: 2),
                ),
              );
              return;
            }
            storage.setBool(claimKey, true);
            HapticFeedback.mediumImpact();
            final reward = engagement.mysteryGiftDiamonds;
            settings.addDiamonds(reward, source: 'mystery_gift_box');
            _pulseDiamondChip();
            setState(() {});
            showRewardPopup(
              context,
              icon: Icons.card_giftcard_rounded,
              title: 'Mystery Gift Claimed!',
              subtitle: 'Enjoy your daily surprise diamond bonus!',
              diamonds: reward,
              badgeColors: const [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFF8B5CF6).withAlpha(80),
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                IdleWiggleHop(
                  enabled: !isClaimed,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withAlpha(30),
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text('🎁', style: TextStyle(fontSize: 22)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Mystery Diamond Gift',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8B5CF6).withAlpha(40),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '+${engagement.mysteryGiftDiamonds} 💎',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF8B5CF6),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isClaimed
                            ? 'Claimed today! Come back tomorrow'
                            : 'Tap to open your daily gift box!',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isClaimed)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.green,
                    size: 22,
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Claim',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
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

  /// The catalog grid, split into segments with a full-row native ad between
  /// them: after the first 6 artworks (3 grid rows — never above the fold,
  /// never adjacent to the continue row) and then every 12. Free users only;
  /// NativeAdCard itself stays at zero height when native ads are
  /// unconfigured or killed via Remote Config, and the 18dp inter-segment
  /// padding then reads as the normal row gap.
  List<Widget> _buildCatalogSlivers(
    GalleryProvider gallery,
    AppSettingsProvider settings,
    List<PixelArt> catalog,
  ) {
    final crossAxisCount = Responsive.catalogColumns(
      MediaQuery.sizeOf(context).width,
    );
    SliverPadding gridSegment(int start, int end, {required bool last}) {
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(
          16,
          start == 0 ? 16 : 0,
          16,
          last ? 100 : 18,
        ),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 18,
            mainAxisSpacing: 18,
            childAspectRatio: 0.78,
          ),
          delegate: SliverChildBuilderDelegate((context, i) {
            final index = start + i;
            final art = catalog[index];
            final card = _PixelArtCard(
              art: art,
              index: index,
              isCompleted: gallery.isCompleted(art.id),
              isFavorite: gallery.isFavorite(art.id),
              isUnlocked: gallery.isUnlocked(art, settings.isProUser),
              progressPercent: gallery.artProgressPercent(art),
              onTap: () => _openColoring(context, art),
              onFavorite: () => gallery.toggleFavorite(art.id),
            );
            if (index < 8) {
              return StaggeredEntrance(
                key: ValueKey(
                  'grid_${gallery.selectedCategory}_${gallery.sortBy}_${gallery.searchQuery}_${gallery.favoritesOnly}_$index',
                ),
                slot: index,
                stepMs: 35,
                maxSlots: 8,
                child: card,
              );
            }
            return card;
          }, childCount: end - start),
        ),
      );
    }

    if (settings.shouldRemoveAds) {
      return [gridSegment(0, catalog.length, last: true)];
    }
    final slivers = <Widget>[];
    var start = 0;
    var segment = 6;
    while (start < catalog.length) {
      final end = start + segment < catalog.length
          ? start + segment
          : catalog.length;
      slivers.add(gridSegment(start, end, last: end == catalog.length));
      if (end < catalog.length) {
        slivers.add(const SliverToBoxAdapter(child: NativeAdCard()));
      }
      start = end;
      segment = 12;
    }
    return slivers;
  }

  Widget _buildHeader(
    BuildContext context,
    GalleryProvider gallery,
    AppSettingsProvider settings,
  ) {
    final topPadding = MediaQuery.of(context).padding.top;
    final isExpanded = Responsive.isExpanded(context);
    final headerHeight = topPadding + (isExpanded ? 132.0 : 192.0);

    Widget buildSearchField() {
      return Container(
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(40),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Builder(
          builder: (context) {
            if (_searchController.text != gallery.searchQuery) {
              _searchController.text = gallery.searchQuery;
            }
            return TextField(
              controller: _searchController,
              onChanged: (val) => gallery.setSearchQuery(val),
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: InputDecoration(
                hintText:
                    AppLocalizations.of(context)?.searchHint ??
                    'Search artworks...',
                hintStyle: TextStyle(
                  color: Colors.white.withAlpha(160),
                  fontSize: 13,
                ),
                prefixIcon: const Icon(
                  Icons.search,
                  color: Colors.white70,
                  size: 20,
                ),
                suffixIcon: gallery.searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white70,
                          size: 18,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          gallery.setSearchQuery('');
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            );
          },
        ),
      );
    }

    Widget buildSortButton() {
      return Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(40),
          borderRadius: BorderRadius.circular(14),
        ),
        child: DropdownButtonHideUnderline(
          child: Theme(
            data: Theme.of(context).copyWith(canvasColor: AppStyle.primary),
            child: DropdownButton<String>(
              value: gallery.sortBy,
              icon: const Icon(Icons.sort, color: Colors.white, size: 20),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
              onChanged: (val) {
                if (val != null) gallery.setSortBy(val);
              },
              items: const [
                DropdownMenuItem(
                  value: 'Default',
                  child: Text('Sort: Default'),
                ),
                DropdownMenuItem(
                  value: 'Difficulty (Easy)',
                  child: Text('Easy First'),
                ),
                DropdownMenuItem(
                  value: 'Difficulty (Hard)',
                  child: Text('Hard First'),
                ),
                DropdownMenuItem(
                  value: 'Colors (Few)',
                  child: Text('Few Colors'),
                ),
                DropdownMenuItem(
                  value: 'Colors (Many)',
                  child: Text('Many Colors'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    const toolbarH = 62.0;
    final actualCollapsedHeight = topPadding + toolbarH;

    return SliverAppBar(
      expandedHeight: headerHeight,
      toolbarHeight: toolbarH,
      collapsedHeight: toolbarH,
      pinned: true,
      floating: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          final currentHeight = constraints.maxHeight;
          final span = (headerHeight - actualCollapsedHeight).clamp(
            1.0,
            1000.0,
          );
          final collapseRatio = ((headerHeight - currentHeight) / span).clamp(
            0.0,
            1.0,
          );
          // Mutually exclusive fade ranges so expanded and collapsed headers
          // never overlap at intermediate scroll positions.
          final expandedOpacity = (1.0 - collapseRatio * 2.0).clamp(0.0, 1.0);
          final collapsedOpacity = ((collapseRatio - 0.55) / 0.45).clamp(
            0.0,
            1.0,
          );

          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: AppStyle.headerGradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(28 * (1.0 - collapseRatio * 0.5)),
                bottomRight: Radius.circular(28 * (1.0 - collapseRatio * 0.5)),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(28 * (1.0 - collapseRatio * 0.5)),
                bottomRight: Radius.circular(28 * (1.0 - collapseRatio * 0.5)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: -20 - (collapseRatio * 18),
                    right: -20,
                    child: Opacity(
                      opacity: expandedOpacity,
                      child: _buildDecoCircle(120, Colors.white.withAlpha(10)),
                    ),
                  ),
                  Positioned(
                    bottom: -30 + (collapseRatio * 14),
                    left: -30,
                    child: Opacity(
                      opacity: expandedOpacity,
                      child: _buildDecoCircle(100, Colors.white.withAlpha(8)),
                    ),
                  ),
                  if (expandedOpacity > 0.01)
                    Positioned(
                      top: topPadding + 12 - (collapseRatio * 16),
                      left: isExpanded ? 24 : 20,
                      right: isExpanded ? 24 : 20,
                      child: IgnorePointer(
                        ignoring: collapseRatio > 0.5,
                        child: Opacity(
                          opacity: expandedOpacity,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withAlpha(20),
                                          blurRadius: 10,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(16),
                                      child: Image.asset(
                                        FlavorConfig.current.appIconPath,
                                        width: 44,
                                        height: 44,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          FlavorConfig.current.appName,
                                          style: const TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                            letterSpacing: 0.5,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          FlavorConfig.current.splashTagline,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: Colors.white70,
                                            letterSpacing: 1.5,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isExpanded) ...[
                                    SizedBox(
                                      width: 300,
                                      child: buildSearchField(),
                                    ),
                                    const SizedBox(width: 10),
                                    buildSortButton(),
                                    const SizedBox(width: 10),
                                  ],
                                  _HeaderActionButtons(settings: settings),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (isExpanded)
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 640,
                                  ),
                                  child: _buildPlayerStrip(
                                    context,
                                    gallery,
                                    settings,
                                  ),
                                )
                              else ...[
                                _buildPlayerStrip(context, gallery, settings),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(child: buildSearchField()),
                                    const SizedBox(width: 10),
                                    buildSortButton(),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (collapsedOpacity > 0.01)
                    Positioned(
                      left: isExpanded ? 24 : 16,
                      right: isExpanded ? 24 : 16,
                      bottom: 10,
                      child: IgnorePointer(
                        ignoring: collapseRatio <= 0.5,
                        child: Opacity(
                          opacity: collapsedOpacity,
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.asset(
                                  FlavorConfig.current.appIconPath,
                                  width: 32,
                                  height: 32,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  FlavorConfig.current.appName,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(30),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.diamond_rounded,
                                      color: Color(0xFFFFD24C),
                                      size: 13,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${settings.diamondsAvailable}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _HeaderActionButtons(settings: settings),
                            ],
                          ),
                        ),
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

  Widget _buildDecoCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }

  /// Gamified header card: Level avatar, Streak, XP progress, and Diamond balance
  /// unified into a single sleek card.
  Widget _buildPlayerStrip(
    BuildContext context,
    GalleryProvider gallery,
    AppSettingsProvider settings,
  ) {
    final isShopEnabled = EconomyConfigService().isShopEnabled;
    final canEarn =
        _canEarnDiamondsViaAd && settings.freeDiamondClaimsRemaining > 0;

    return PressableScale(
      onTap: () {
        HapticFeedback.lightImpact();
        _openProfile(context);
      },
      scale: 0.98,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(25),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withAlpha(35), width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(20),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // 1. Level Avatar Badge
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFD24C), Color(0xFFFF9D2E)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF9D2E).withAlpha(120),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                '${settings.playerLevel}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // 2. Streak Flame Badge
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                _showStreakMilestoneDialog(context, gallery, settings);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.orange.withAlpha(45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.orange.withAlpha(120),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.local_fire_department,
                      color: Colors.orangeAccent,
                      size: 14,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '${gallery.dailyStreak}d',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            // 3. Level Title & XP Bar (WITHOUT "10 done")
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Level ${settings.playerLevel}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 10,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: settings.xpProgressInLevel),
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 5,
                        backgroundColor: Colors.white.withAlpha(45),
                        valueColor: const AlwaysStoppedAnimation(
                          Color(0xFFFFD24C),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // 4. Integrated Diamond Balance & Shop Action inside the Level Card
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                if (isShopEnabled) {
                  DiamondShopSheet.show(context);
                } else if (canEarn) {
                  _watchAdForDiamonds('home_free_diamonds');
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Diamond Shop is currently disabled by administrator.',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: RadialSparkleBurst(
                active: _diamondChipPulse,
                child: AnimatedScale(
                  scale: _diamondChipPulse ? 1.18 : 1.0,
                  duration: Motion.fast,
                  curve: Motion.reward,
                  child: Container(
                    key: _diamondChipKey,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFFD24C).withAlpha(120),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RollingCount(
                          settings.diamondsAvailable,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.diamond_rounded,
                          color: Color(0xFFFFD24C),
                          size: 15,
                        ),
                        if (isShopEnabled || canEarn) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFD24C),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              size: 10,
                              color: Colors.black87,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showStreakMilestoneDialog(
    BuildContext context,
    GalleryProvider gallery,
    AppSettingsProvider settings,
  ) {
    showDialog(
      context: context,
      builder: (ctx) {
        final streak = gallery.dailyStreak;
        final bestStreak = gallery.bestStreak;
        final activeDays = gallery.streakActiveDays;
        final todayDone = gallery.todayCompleted;
        final freezes = gallery.streakFreezes;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final now = DateTime.now();

        // Build 35-day calendar (5 weeks ending this week's Saturday)
        final todayWeekday = now.weekday; // 1=Mon, 7=Sun
        final startOfCalendar = now.subtract(
          Duration(days: todayWeekday - 1 + 28),
        ); // 5 weeks ago, Monday
        final dayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

        String dateKey(DateTime d) =>
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

        final milestones = [
          {
            'day': 3,
            'reward': '+2 Wands 🪄',
            'icon': Icons.auto_fix_high_rounded,
          },
          {'day': 7, 'reward': '+100 💎', 'icon': Icons.diamond_rounded},
          {'day': 14, 'reward': '+5 Bombs 💣', 'icon': Icons.flash_on_rounded},
          {
            'day': 30,
            'reward': 'Crown + 250 💎',
            'icon': Icons.workspace_premium_rounded,
          },
        ];

        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          backgroundColor: isDark ? const Color(0xFF1E1830) : Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Streak count header
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: streak > 0
                              ? [
                                  const Color(0xFFFF9D2E),
                                  const Color(0xFFFF4757),
                                ]
                              : [Colors.grey.shade400, Colors.grey.shade600],
                        ),
                        boxShadow: streak > 0
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFFF4757).withAlpha(100),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: const Icon(
                        Icons.local_fire_department_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$streak',
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w900,
                            height: 1,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF2A2440),
                          ),
                        ),
                        Text(
                          streak == 1 ? 'Day Streak' : 'Day Streak',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Best: $bestStreak',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFFFFD24C)
                                : const Color(0xFFB76E00),
                          ),
                        ),
                        if (freezes > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.ac_unit_rounded,
                                size: 12,
                                color: Color(0xFF64B5F6),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '$freezes freeze${freezes > 1 ? 's' : ''}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64B5F6),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),

                // Streak at risk warning
                if (!todayDone && streak > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(
                        0xFFFF4757,
                      ).withAlpha(isDark ? 30 : 18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFF4757).withAlpha(80),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Color(0xFFFF4757),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Complete any artwork today to keep your streak alive!',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFFFF8A8A)
                                  : const Color(0xFFCC2233),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // Calendar grid
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withAlpha(8)
                        : Colors.black.withAlpha(6),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withAlpha(12)
                          : Colors.black.withAlpha(8),
                    ),
                  ),
                  child: Column(
                    children: [
                      // Day labels row
                      Row(
                        children: dayLabels
                            .map(
                              (label) => Expanded(
                                child: Center(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white38
                                          : Colors.black38,
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 6),
                      // 5 weeks of days
                      ...List.generate(5, (week) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: List.generate(7, (day) {
                              final cellDate = startOfCalendar.add(
                                Duration(days: week * 7 + day),
                              );
                              final key = dateKey(cellDate);
                              final isActive = activeDays.contains(key);
                              final isToday = key == dateKey(now);
                              final isFuture = cellDate.isAfter(now);

                              return Expanded(
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: Container(
                                    margin: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isActive
                                          ? const Color(
                                              0xFFFF9D2E,
                                            ).withAlpha(isDark ? 40 : 25)
                                          : (isToday
                                                ? AppStyle.primary.withAlpha(
                                                    isDark ? 25 : 15,
                                                  )
                                                : Colors.transparent),
                                      border: isToday
                                          ? Border.all(
                                              color: isActive
                                                  ? const Color(0xFFFF9D2E)
                                                  : AppStyle.primary.withAlpha(
                                                      120,
                                                    ),
                                              width: 2,
                                            )
                                          : null,
                                    ),
                                    child: Center(
                                      child: isFuture
                                          ? Text(
                                              '${cellDate.day}',
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: isDark
                                                    ? Colors.white24
                                                    : Colors.black26,
                                              ),
                                            )
                                          : isActive
                                          ? const Icon(
                                              Icons
                                                  .local_fire_department_rounded,
                                              color: Color(0xFFFF9D2E),
                                              size: 18,
                                            )
                                          : Text(
                                              '${cellDate.day}',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w500,
                                                color: isDark
                                                    ? Colors.white38
                                                    : Colors.black38,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Milestone rewards
                ...milestones.map((m) {
                  final day = m['day'] as int;
                  final reward = m['reward'] as String;
                  final icon = m['icon'] as IconData;
                  final isReached = streak >= day;
                  final progress = (streak / day).clamp(0.0, 1.0);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isReached
                            ? const Color(
                                0xFFFF9D2E,
                              ).withAlpha(isDark ? 30 : 18)
                            : (isDark
                                  ? Colors.white.withAlpha(8)
                                  : Colors.black.withAlpha(5)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isReached
                              ? const Color(0xFFFF9D2E).withAlpha(100)
                              : (isDark
                                    ? Colors.white.withAlpha(14)
                                    : Colors.black.withAlpha(10)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isReached ? Icons.check_circle_rounded : icon,
                            color: isReached
                                ? const Color(0xFFFF9D2E)
                                : (isDark ? Colors.white38 : Colors.black38),
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Day $day',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (!isReached)
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 3,
                                  backgroundColor: isDark
                                      ? Colors.white.withAlpha(18)
                                      : Colors.black.withAlpha(12),
                                  valueColor: const AlwaysStoppedAnimation(
                                    Color(0xFFFF9D2E),
                                  ),
                                ),
                              ),
                            )
                          else
                            const Spacer(),
                          const SizedBox(width: 10),
                          Text(
                            reward,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isReached
                                  ? const Color(0xFFFF9D2E)
                                  : (isDark ? Colors.white54 : Colors.black45),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),

                const SizedBox(height: 14),

                // Close button
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      backgroundColor: isDark
                          ? Colors.white.withAlpha(10)
                          : Colors.black.withAlpha(6),
                    ),
                    child: Text(
                      todayDone ? 'Awesome! 🔥' : 'Keep Going!',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openProfile(BuildContext context) {
    Navigator.push(
      context,
      fadeThroughRoute(const ProfileScreen(), name: 'profile'),
    );
  }

  void _openColoring(BuildContext context, PixelArt art) {
    final gallery = context.read<GalleryProvider>();
    final settings = context.read<AppSettingsProvider>();
    if (!gallery.isUnlocked(art, settings.isProUser)) {
      _showLockedDialog(context, art);
      return;
    }
    // Keep remote artworks playable even if their Firestore doc vanishes.
    gallery.noteArtworkOpened(art);
    // Split artworks open on the part picker; each tile is then colored as
    // its own small canvas.
    if (art.isSplit && SplitArt.validSplit(art)) {
      Navigator.push(
        context,
        fadeThroughRoute(
          PartSelectionScreen(parent: art),
          name: 'part_selection',
        ),
      ).then((_) {
        if (context.mounted) context.read<GalleryProvider>().refresh();
      });
      return;
    }
    Navigator.push(
      context,
      fadeThroughRoute(ColoringScreen(art: art), name: 'coloring'),
    ).then((_) {
      // Progress badges and the continue row read prefs written while
      // coloring; refresh them on return.
      if (context.mounted) context.read<GalleryProvider>().refresh();
    });
  }

  /// Lets the user watch a rewarded ad to try [art] for this session — both
  /// a revenue source and a taste of premium content that feeds Pro sales.
  void _tryPremiumWithAd(PixelArt art) {
    final adService = context.read<AdService>();
    final messenger = ScaffoldMessenger.of(context);
    adService.showRewardedAd(
      placement: 'premium_try',
      onRewarded: () {
        if (!mounted) return;
        context.read<GalleryProvider>().unlockForSession(art.id);
        _openColoring(context, art);
      },
      onUnavailable: () => messenger.showSnackBar(
        const SnackBar(
          content: Text('No ad available right now — try again later.'),
          behavior: SnackBarBehavior.floating,
        ),
      ),
    );
  }

  /// Whether the diamond-earning rewarded affordances (home pill, streak
  /// bonus) should render: ads on for this flavor + Remote Config kill switch.
  bool get _canEarnDiamondsViaAd =>
      !AppConfig.disableAds &&
      AppConfig.showAds &&
      RemoteConfigService().freeDiamondsEnabled;

  /// Watch a rewarded ad for a capped daily diamond payout. Shares its daily
  /// claim pool with the coloring screen's shop tile.
  void _watchAdForDiamonds(String placement) {
    final settings = context.read<AppSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    void grant() {
      final amount = settings.claimFreeDiamonds();
      if (amount <= 0 || !mounted) return;
      showCoinBurst(
        context,
        target: centerOfKey(_diamondChipKey),
        onArrive: _pulseDiamondChip,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('+$amount diamonds!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    context.read<AdService>().showRewardedAd(
      placement: placement,
      onRewarded: grant,
      onUnavailable: () => messenger.showSnackBar(
        const SnackBar(
          content: Text('No ad available right now — try again later.'),
          behavior: SnackBarBehavior.floating,
        ),
      ),
    );
  }

  /// Once-a-day rewarded bonus for keeping the daily streak going, claimed
  /// from the daily banner after today's artwork is finished.
  void _claimDailyStreakBonus() {
    final settings = context.read<AppSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    void grant() {
      final amount = settings.claimDailyStreakBonus();
      if (amount <= 0 || !mounted) return;
      showRewardPopup(
        context,
        icon: Icons.local_fire_department,
        title: 'Streak Bonus!',
        subtitle: '${context.read<GalleryProvider>().dailyStreak} day streak',
        diamonds: amount,
      );
    }

    context.read<AdService>().showRewardedAd(
      placement: 'daily_streak_bonus',
      onRewarded: grant,
      onUnavailable: () => messenger.showSnackBar(
        const SnackBar(
          content: Text('No ad available right now — try again later.'),
          behavior: SnackBarBehavior.floating,
        ),
      ),
    );
  }

  Future<bool> _showExitConfirmationDialog(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _ExitConfirmationDialog(parentContext: context),
    );
    return result ?? false;
  }

  void _showLockedDialog(BuildContext context, PixelArt art) {
    final unlockCost = art.unlockDiamondCost;
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final titleColor = isDark ? Colors.white : const Color(0xFF2A2440);
        final subColor = isDark ? Colors.white70 : Colors.black54;
        // Consumer so the diamond balance / affordability stay live.
        return Consumer<AppSettingsProvider>(
          builder: (_, settings, _) {
            final diamonds = settings.diamondsAvailable;
            final canAfford = diamonds >= unlockCost;
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(horizontal: 32),
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? [const Color(0xFF2A2440), const Color(0xFF1B1830)]
                        : [Colors.white, const Color(0xFFF3F0FF)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: AppStyle.primary.withAlpha(70),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(70),
                      blurRadius: 30,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFB14CFF), Color(0xFF7A2BE2)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppStyle.primary.withAlpha(130),
                            blurRadius: 22,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Premium Artwork',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      art.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: subColor),
                    ),
                    if (RemoteConfigService().premiumArtworksEnabled) ...[
                      _ProBenefit(
                        icon: Icons.palette_outlined,
                        text: 'Unlock every premium artwork',
                        color: titleColor,
                      ),
                      _ProBenefit(
                        icon: Icons.block,
                        text: 'Remove all ads',
                        color: titleColor,
                      ),
                      _ProBenefit(
                        icon: Icons.favorite_outline,
                        text: 'Support future artwork packs',
                        color: titleColor,
                      ),
                      const SizedBox(height: 18),
                    ],
                    // Spend diamonds to unlock just this artwork, forever.
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: canAfford
                            ? () {
                                if (settings.useDiamonds(
                                  unlockCost,
                                  itemName: 'artwork_unlock',
                                  artId: art.id,
                                )) {
                                  HapticFeedback.mediumImpact();
                                  context
                                      .read<GalleryProvider>()
                                      .unlockWithDiamonds(
                                        art.id,
                                        cost: unlockCost,
                                      );
                                  Navigator.pop(ctx);
                                  _openColoring(context, art);
                                }
                              }
                            : null,
                        icon: const Icon(Icons.diamond_rounded, size: 18),
                        label: Text('Unlock this one · $unlockCost'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF9D2E),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Colors.grey.withAlpha(80),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        canAfford
                            ? 'You have $diamonds 💎'
                            : 'You have $diamonds 💎 · need ${unlockCost - diamonds} more',
                        style: TextStyle(fontSize: 11, color: subColor),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (RemoteConfigService().premiumArtworksEnabled) ...[
                      // Plus paywall — subscriptions + lifetime Pro in one place.
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              fadeThroughRoute(
                                const PaywallScreen(source: 'home'),
                                name: 'paywall',
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppStyle.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Text(
                            'Unlock everything with ${FlavorConfig.current.appName} Plus ✨',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.play_circle_outline, size: 18),
                          label: const Text('Try with Ad'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _tryPremiumWithAd(art);
                          },
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(
                            'Not now',
                            style: TextStyle(color: subColor),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ContinueRow extends StatelessWidget {
  final GalleryProvider gallery;
  final void Function(PixelArt art) onOpen;

  const _ContinueRow({required this.gallery, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final arts = gallery.inProgressArts;
    if (arts.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppStyle.primary, Color(0xFFA29BFE)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                l10n?.jumpBackIn ?? 'Jump back in',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppStyle.primary.withAlpha(isDark ? 40 : 20),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${arts.length}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppStyle.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 90,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: arts.length,
            itemBuilder: (context, index) {
              final art = arts[index];
              final pct = gallery.artProgressPercent(art);
              return _ContinueArtCard(
                art: art,
                pct: pct,
                isFirst: index == 0,
                onTap: () => onOpen(art),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ContinueArtCard extends StatelessWidget {
  final PixelArt art;
  final int pct;
  final bool isFirst;
  final VoidCallback onTap;

  const _ContinueArtCard({
    required this.art,
    required this.pct,
    this.isFirst = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    return Semantics(
      label: 'Continue artwork, $pct percent completed',
      button: true,
      child: PressableScale(
        onTap: onTap,
        child: Container(
          width: 216,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark
                  ? Colors.white.withAlpha(22)
                  : AppStyle.primary.withAlpha(35),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppStyle.primary.withAlpha(isDark ? 30 : 12),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              // Artwork visual preview with play overlay badge
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E1F2B)
                      : const Color(0xFFF3F4F8),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withAlpha(15)
                        : Colors.black.withAlpha(8),
                    width: 0.8,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: AspectRatio(
                            aspectRatio: art.gridWidth / art.gridHeight,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: ArtPreviewPainter(
                                  art: art,
                                  isCompleted: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 3,
                        right: 3,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: AppStyle.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppStyle.primary.withAlpha(90),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 11),
              // Right side progress & actions (without artwork name)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top: Resume pill & percentage
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        BreathingPulse(
                          enabled: isFirst,
                          maxScale: 1.06,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppStyle.primary.withAlpha(
                                isDark ? 40 : 25,
                              ),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.brush_rounded,
                                  size: 9.5,
                                  color: AppStyle.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  l10n?.resume ?? 'Resume',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppStyle.primary,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(
                              context,
                            ).textTheme.bodyMedium?.color,
                          ),
                        ),
                      ],
                    ),
                    // Middle: Animated progress indicator
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: pct / 100),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => LinearProgressIndicator(
                          value: v,
                          minHeight: 5,
                          backgroundColor: isDark
                              ? Colors.white.withAlpha(20)
                              : AppStyle.primary.withAlpha(25),
                          color: AppStyle.primary,
                        ),
                      ),
                    ),
                    // Bottom: Grid dimensions & Play affordance
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grid_on_rounded,
                              size: 10,
                              color: Theme.of(context).hintColor,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              art.isSplit
                                  ? '${art.partsX * art.partsY} parts'
                                  : '${art.gridWidth}×${art.gridHeight}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).hintColor,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n?.play ?? 'Play',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppStyle.primary,
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 13,
                              color: AppStyle.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DailyPixelBanner extends StatelessWidget {
  final GalleryProvider gallery;
  final VoidCallback onPlay;

  /// When true and today's daily is done, the trailing chip becomes a
  /// watch-ad streak-bonus claim instead of the static "Done" state.
  final bool showBonusClaim;
  final int bonusAmount;
  final VoidCallback? onClaimBonus;

  const _DailyPixelBanner({
    required this.gallery,
    required this.onPlay,
    this.showBonusClaim = false,
    this.bonusAmount = 0,
    this.onClaimBonus,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (gallery.canRepairStreak) {
      return PressableScale(
        onTap: () => _showStreakRepairSheet(
          context,
          gallery,
          context.read<AppSettingsProvider>(),
        ),
        scale: 0.98,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE53935), Color(0xFFC2185B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFE53935).withAlpha(40),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(40),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const _StreakHeartBreakAnimation(),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n?.streakLost ?? 'STREAK LOST • REPAIR WITHIN 48H',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n?.restoreStreakTitle(gallery.streakBrokenValue) ??
                          'Restore ${gallery.streakBrokenValue}-Day Streak!',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n?.restoreStreakSubtitle ??
                          'Tap to restore with 300 💎 or 1 Ad',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const _AnimatedRepairButton(),
            ],
          ),
        ),
      );
    }

    final art = gallery.dailyArt!;
    final done = gallery.dailyCompletedToday;
    final claimable = done && showBonusClaim && onClaimBonus != null;
    final now = DateTime.now();
    final remaining = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).difference(now);
    final hoursToNext = remaining.inHours;
    final minsToNext = remaining.inMinutes % 60;
    final settings = context.read<AppSettingsProvider>();

    return PressableScale(
      onTap: onPlay,
      scale: 0.98,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFF5E62), Color(0xFFFF9966)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF5E62).withAlpha(50),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 72,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(235),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: AspectRatio(
                  aspectRatio: art.gridWidth / art.gridHeight,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: ArtPreviewPainter(art: art, isCompleted: true),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top Row: DAILY PIXEL Tag + Freeze Count Pill
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(35),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          (l10n?.dailyPixel ?? 'Daily Pixel').toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Freeze count indicator / buy affordance
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showBuyFreezeDialog(context, gallery, settings);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(45),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.white.withAlpha(60),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('🧊', style: TextStyle(fontSize: 10)),
                              const SizedBox(width: 2),
                              Text(
                                '${gallery.streakFreezes}/2',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    art.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(45),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFFFD54F).withAlpha(140),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(20),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _BreathingFlame(active: !done),
                        const SizedBox(width: 5),
                        Text(
                          '${gallery.dailyStreak}d streak',
                          style: const TextStyle(
                            color: Color(0xFFFFD54F),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Text(
                            '•',
                            style: TextStyle(
                              color: Colors.white.withAlpha(160),
                              fontSize: 10,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            done
                                ? 'New in ${hoursToNext}h ${minsToNext}m'
                                : '⏳ ${hoursToNext}h left',
                            style: TextStyle(
                              color: Colors.white.withAlpha(230),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            PressableScale(
              // Intercepts the banner's onPlay tap when the bonus is claimable.
              onTap: claimable ? onClaimBonus : onPlay,
              scale: 0.95,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                // Play → Done → claim transitions pop instead of snapping.
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) =>
                      ScaleTransition(scale: anim, child: child),
                  child: Row(
                    key: ValueKey(
                      claimable ? 'claim' : (done ? 'done' : 'play'),
                    ),
                    mainAxisSize: MainAxisSize.min,
                    children: claimable
                        ? [
                            const Icon(
                              Icons.card_giftcard_rounded,
                              color: Color(0xFFFF5E62),
                              size: 18,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '+$bonusAmount',
                              style: const TextStyle(
                                color: Color(0xFFFF5E62),
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(width: 2),
                            const Icon(
                              Icons.diamond_rounded,
                              color: Color(0xFFFF5E62),
                              size: 14,
                            ),
                          ]
                        : [
                            Icon(
                              done
                                  ? Icons.check_circle
                                  : Icons.play_arrow_rounded,
                              color: const Color(0xFFFF5E62),
                              size: 18,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              done ? 'Done' : 'Play',
                              style: const TextStyle(
                                color: Color(0xFFFF5E62),
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Animated heart that beats twice intact, starts tearing from the middle
/// with a jagged fracture and glowing spark, splits apart into two jagged
/// halves, rests in heartbreak, and smoothly heals back together in a loop.
class _StreakHeartBreakAnimation extends StatefulWidget {
  const _StreakHeartBreakAnimation();

  @override
  State<_StreakHeartBreakAnimation> createState() =>
      _StreakHeartBreakAnimationState();
}

class _StreakHeartBreakAnimationState extends State<_StreakHeartBreakAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;

        double beatScale = 1.0;
        double tearProgress = 0.0;
        double shudder = 0.0;
        double separation = 0.0;
        double crackOpacity = 1.0;

        if (t < 0.28) {
          // Intact heartbeats
          if (t < 0.13) {
            final p = t / 0.13;
            beatScale = 1.0 + math.sin(p * math.pi) * 0.15;
          } else if (t >= 0.15 && t < 0.26) {
            final p = (t - 0.15) / 0.11;
            beatScale = 1.0 + math.sin(p * math.pi) * 0.11;
          }
        } else if (t < 0.48) {
          // Tearing down the middle with jitter
          final p = (t - 0.28) / 0.20;
          tearProgress = p.clamp(0.0, 1.0);
          shudder = math.sin(p * 8 * math.pi) * 1.5 * (1.0 - p);
        } else if (t < 0.68) {
          // Snapping apart
          tearProgress = 1.0;
          final p = (t - 0.48) / 0.20;
          separation = Curves.easeOutBack.transform(p);
        } else if (t < 0.85) {
          // Broken pause
          tearProgress = 1.0;
          separation = 1.0;
        } else {
          // Smooth healing
          tearProgress = 1.0;
          final p = (t - 0.85) / 0.15;
          separation = Curves.easeInOutCubic.transform(1.0 - p);
          crackOpacity = (1.0 - p).clamp(0.0, 1.0);
        }

        return Transform.scale(
          scale: beatScale,
          child: CustomPaint(
            size: const Size(38, 38),
            painter: _HeartBreakPainter(
              tearProgress: tearProgress,
              separation: separation,
              shudder: shudder,
              crackOpacity: crackOpacity,
            ),
          ),
        );
      },
    );
  }
}

class _HeartBreakPainter extends CustomPainter {
  final double tearProgress;
  final double separation;
  final double shudder;
  final double crackOpacity;

  _HeartBreakPainter({
    required this.tearProgress,
    required this.separation,
    required this.shudder,
    required this.crackOpacity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sx = w / 24.0;
    final sy = h / 24.0;

    // Center zigzag crack vertices along the 24x24 Material grid
    final zigzagPoints = [
      Offset(12.0 * sx, 5.09 * sy),
      Offset(10.3 * sx, 8.2 * sy),
      Offset(13.8 * sx, 11.5 * sy),
      Offset(10.5 * sx, 14.8 * sy),
      Offset(13.4 * sx, 17.8 * sy),
      Offset(12.0 * sx, 21.35 * sy),
    ];

    final leftPath = _buildHalf(size, isLeft: true, points: zigzagPoints);
    final rightPath = _buildHalf(size, isLeft: false, points: zigzagPoints);

    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Draw Left Half
    canvas.save();
    if (separation > 0.0 || shudder.abs() > 0.01) {
      final leftDx = -separation * (w * 0.12) + shudder;
      final leftDy = separation * (h * 0.03);
      final leftRot = -separation * 0.12;
      final leftPivot = Offset(7.0 * sx, 11.5 * sy);
      canvas.translate(leftPivot.dx + leftDx, leftPivot.dy + leftDy);
      canvas.rotate(leftRot);
      canvas.translate(-leftPivot.dx, -leftPivot.dy);
    }
    canvas.drawShadow(leftPath, Colors.black.withOpacity(0.25), 3, false);
    canvas.drawPath(leftPath, fillPaint);
    canvas.restore();

    // Draw Right Half
    canvas.save();
    if (separation > 0.0 || shudder.abs() > 0.01) {
      final rightDx = separation * (w * 0.12) + shudder;
      final rightDy = separation * (h * 0.04);
      final rightRot = separation * 0.14;
      final rightPivot = Offset(17.0 * sx, 11.5 * sy);
      canvas.translate(rightPivot.dx + rightDx, rightPivot.dy + rightDy);
      canvas.rotate(rightRot);
      canvas.translate(-rightPivot.dx, -rightPivot.dy);
    }
    canvas.drawShadow(rightPath, Colors.black.withOpacity(0.25), 3, false);
    canvas.drawPath(rightPath, fillPaint);
    canvas.restore();

    // Draw Tearing / Fracture Line down the middle
    if (tearProgress > 0.0 && crackOpacity > 0.0) {
      final crackPath = Path()
        ..moveTo(zigzagPoints.first.dx, zigzagPoints.first.dy);
      for (int i = 1; i < zigzagPoints.length; i++) {
        crackPath.lineTo(zigzagPoints[i].dx, zigzagPoints[i].dy);
      }

      final metrics = crackPath.computeMetrics().toList();
      if (metrics.isNotEmpty) {
        final metric = metrics.first;
        final currentLength = metric.length * tearProgress;
        final partialPath = metric.extractPath(0, currentLength);

        final crackPaint = Paint()
          ..color = const Color(0xFFC2185B).withOpacity(crackOpacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        canvas.save();
        if (shudder.abs() > 0.01) {
          canvas.translate(shudder, 0);
        }
        canvas.drawPath(partialPath, crackPaint);

        // Glowing tearing spark at the leading tear point
        if (tearProgress < 1.0) {
          final tangent = metric.getTangentForOffset(currentLength);
          if (tangent != null) {
            final sparkPaint = Paint()
              ..color = const Color(0xFFFFEB3B).withOpacity(crackOpacity)
              ..style = PaintingStyle.fill;
            canvas.drawCircle(tangent.position, 2.8, sparkPaint);

            final sparkGlow = Paint()
              ..color = Colors.white.withOpacity(0.7 * crackOpacity)
              ..style = PaintingStyle.fill;
            canvas.drawCircle(tangent.position, 1.4, sparkGlow);
          }
        }
        canvas.restore();
      }
    }
  }

  Path _buildHalf(
    Size size, {
    required bool isLeft,
    required List<Offset> points,
  }) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final path = Path();

    if (isLeft) {
      // Top cleft
      path.moveTo(points.first.dx, points.first.dy);

      // Curve 1: Cleft to Top-Left peak
      path.cubicTo(
        10.91 * sx,
        3.81 * sy,
        9.24 * sx,
        3.0 * sy,
        7.5 * sx,
        3.0 * sy,
      );

      // Curve 2: Top-Left peak to Outer-Left edge
      path.cubicTo(
        4.42 * sx,
        3.0 * sy,
        2.0 * sx,
        5.42 * sy,
        2.0 * sx,
        8.5 * sy,
      );

      // Curve 3: Outer-Left edge to Lower taper
      path.cubicTo(
        2.0 * sx,
        12.28 * sy,
        5.4 * sx,
        15.36 * sy,
        10.55 * sx,
        20.03 * sy,
      );

      // Bottom tip
      path.lineTo(points.last.dx, points.last.dy);

      // Zigzag back up
      for (int i = points.length - 2; i >= 0; i--) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      path.close();
    } else {
      // Top cleft
      path.moveTo(points.first.dx, points.first.dy);

      // Zigzag down
      for (int i = 1; i < points.length; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }

      // Lower taper
      path.lineTo(13.45 * sx, 20.03 * sy);

      // Curve 1: Lower taper to Outer-Right edge
      path.cubicTo(
        18.6 * sx,
        15.36 * sy,
        22.0 * sx,
        12.28 * sy,
        22.0 * sx,
        8.5 * sy,
      );

      // Curve 2: Outer-Right edge to Top-Right peak
      path.cubicTo(
        22.0 * sx,
        5.42 * sy,
        19.58 * sx,
        3.0 * sy,
        16.5 * sx,
        3.0 * sy,
      );

      // Curve 3: Top-Right peak to Top cleft
      path.cubicTo(
        14.76 * sx,
        3.0 * sy,
        13.09 * sx,
        3.81 * sy,
        points.first.dx,
        points.first.dy,
      );
      path.close();
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _HeartBreakPainter oldDelegate) {
    return oldDelegate.tearProgress != tearProgress ||
        oldDelegate.separation != separation ||
        oldDelegate.shudder != shudder ||
        oldDelegate.crackOpacity != crackOpacity;
  }
}

/// Eye-catching animated repair button with a wiggling wrench tool and
/// glowing breathing pulse.
class _AnimatedRepairButton extends StatefulWidget {
  const _AnimatedRepairButton();

  @override
  State<_AnimatedRepairButton> createState() => _AnimatedRepairButtonState();
}

class _AnimatedRepairButtonState extends State<_AnimatedRepairButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;

        // Wrench tool wiggle: rotates playfully in [0.15 .. 0.50]
        double wrenchRotation = 0.0;
        if (t >= 0.15 && t < 0.50) {
          final p = (t - 0.15) / 0.35;
          wrenchRotation = math.sin(p * 4 * math.pi) * (1.0 - p * 0.5) * 0.32;
        }

        // Button breathing scale & glowing halo in [0.10 .. 0.50]
        double buttonScale = 1.0;
        double glowPulse = 0.0;
        if (t >= 0.10 && t < 0.50) {
          final p = (t - 0.10) / 0.40;
          glowPulse = math.sin(p * math.pi);
          buttonScale = 1.0 + glowPulse * 0.06;
        }

        return Transform.scale(
          scale: buttonScale,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.white.withOpacity(
                    (0.3 + 0.35 * glowPulse).clamp(0.0, 1.0),
                  ),
                  blurRadius: 6 + 6 * glowPulse,
                  spreadRadius: 0.8 * glowPulse,
                  offset: const Offset(0, 2),
                ),
                BoxShadow(
                  color: const Color(0xFFC2185B).withOpacity(0.2),
                  blurRadius: 4,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.rotate(
                  angle: wrenchRotation,
                  child: const Icon(
                    Icons.build_rounded,
                    color: Color(0xFFE53935),
                    size: 16,
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  'Repair',
                  style: TextStyle(
                    color: Color(0xFFE53935),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

void _showStreakRepairSheet(
  BuildContext context,
  GalleryProvider gallery,
  AppSettingsProvider settings,
) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return Container(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1B1830) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [Color(0xFFFF9D2E), Color(0xFFFF5E62)],
                ),
              ),
              child: const Icon(
                Icons.local_fire_department,
                color: Colors.white,
                size: 36,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Restore Your ${gallery.streakBrokenValue}-Day Streak!',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF2A2440),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Don\'t lose your progress! Restore within 48 hours to keep your streak alive.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      final adService = context.read<AdService>();
                      gallery.repairStreakWithAd(adService, () {
                        if (context.mounted) {
                          showRewardPopup(
                            context,
                            icon: Icons.local_fire_department,
                            title: 'Streak Restored! 🔥',
                            subtitle:
                                '${gallery.dailyStreak} Day Streak Intact',
                            badgeColors: const [
                              Color(0xFFFF9D2E),
                              Color(0xFFFF5E62),
                            ],
                          );
                        }
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF5E62),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.ondemand_video_rounded, size: 18),
                        SizedBox(width: 6),
                        Text(
                          '1 Free Ad',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      if (settings.diamondsAvailable < 300) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Not enough diamonds (300 💎 needed)',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        return;
                      }
                      Navigator.pop(ctx);
                      final success = gallery.repairStreakWithDiamonds(
                        settings,
                      );
                      if (success && context.mounted) {
                        showRewardPopup(
                          context,
                          icon: Icons.local_fire_department,
                          title: 'Streak Restored! 🔥',
                          subtitle: '${gallery.dailyStreak} Day Streak Intact',
                          badgeColors: const [
                            Color(0xFFFF9D2E),
                            Color(0xFFFF5E62),
                          ],
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF9D2E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '300',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.diamond_rounded, size: 16),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

void _showBuyFreezeDialog(
  BuildContext context,
  GalleryProvider gallery,
  AppSettingsProvider settings,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final titleColor = isDark ? Colors.white : const Color(0xFF2A2440);
  final subColor = isDark ? Colors.white70 : Colors.black54;

  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1B1830) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppStyle.primary.withAlpha(70), width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF4FC3F7).withAlpha(40),
              ),
              child: const Icon(
                Icons.ac_unit_rounded,
                color: Color(0xFF0288D1),
                size: 36,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Streak Freeze',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Equip a freeze to automatically save your streak if you miss a day! (Max 2 held · Currently: ${gallery.streakFreezes}/2)',
              style: TextStyle(fontSize: 13, color: subColor),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (gallery.streakFreezes >= 2)
              Text(
                'Maximum freezes held! (2/2)',
                style: TextStyle(
                  color: Colors.green.shade600,
                  fontWeight: FontWeight.bold,
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        if (settings.diamondsAvailable < 150) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Not enough diamonds (150 💎 needed)',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        final success = gallery.buyStreakFreeze(settings);
                        Navigator.pop(ctx);
                        if (success && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Streak Freeze equipped! 🧊'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0288D1),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '150',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.diamond_rounded, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

/// The streak flame, breathing on a slow cosine while [active] (same rhythm
/// as the canvas's next-cell pulse) and static otherwise.
class _BreathingFlame extends StatefulWidget {
  final bool active;

  const _BreathingFlame({required this.active});

  @override
  State<_BreathingFlame> createState() => _BreathingFlameState();
}

class _BreathingFlameState extends State<_BreathingFlame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.active) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_BreathingFlame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.active && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween<double>(
        begin: 1.0,
        end: 1.2,
      ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut)),
      child: const Icon(
        Icons.local_fire_department,
        color: Colors.amber,
        size: 16,
      ),
    );
  }
}

class _ProBenefit extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;

  const _ProBenefit({required this.icon, required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppStyle.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: color == null ? null : TextStyle(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderActionButtons extends StatelessWidget {
  final AppSettingsProvider settings;

  const _HeaderActionButtons({required this.settings});

  @override
  Widget build(BuildContext context) {
    final eco = EconomyConfigService().currentConfig.paywall;
    final showNoAds = eco.showRemoveAdsPlan && !settings.shouldRemoveAds;
    final showPro = eco.isVipSubscriptionEnabled && !settings.isProUser;

    if (!showNoAds && !showPro) return const SizedBox.shrink();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showNoAds)
          PressableScale(
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.push(
                context,
                fadeThroughRoute(
                  const PaywallScreen(
                    source: 'home_header_no_ads',
                    initialPlan: 'remove_ads',
                  ),
                  name: 'paywall_no_ads',
                ),
              );
            },
            scale: 0.95,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withAlpha(45), width: 1),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.block_rounded, color: Color(0xFFFF6B6B), size: 16),
                  SizedBox(width: 4),
                  Text(
                    'NO ADS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (showNoAds && showPro) const SizedBox(width: 8),
        if (showPro)
          PressableScale(
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.push(
                context,
                fadeThroughRoute(
                  const PaywallScreen(
                    source: 'home_header_pro',
                    initialPlan: 'pro',
                  ),
                  name: 'paywall_pro',
                ),
              );
            },
            scale: 0.95,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFD700), Color(0xFFFF9D2E)],
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFFD700).withAlpha(100),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.workspace_premium_rounded,
                    color: Colors.black87,
                    size: 16,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'PRO',
                    style: TextStyle(
                      color: Colors.black87,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ShelvesTopBar extends StatelessWidget {
  final GalleryProvider gallery;
  final int totalCount;

  const _ShelvesTopBar({required this.gallery, required this.totalCount});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Row(
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.collections_bookmark_rounded,
                  size: 18,
                  color: AppStyle.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n?.collections ?? 'Collections',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppStyle.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$totalCount',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppStyle.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PressableScale(
            onTap: () => gallery.setShelvesView(false),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppStyle.primary.withAlpha(60),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(8),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.grid_view_rounded,
                    size: 14,
                    color: AppStyle.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    l10n?.fullGrid ?? 'Full Grid',
                    style: const TextStyle(
                      fontSize: 12,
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
    );
  }
}

class _CategoryFilter extends StatelessWidget {
  final GalleryProvider gallery;
  final TextEditingController? searchController;

  const _CategoryFilter({required this.gallery, this.searchController});

  static const List<String> _popularSearchTags = [
    'Anime',
    'Devotional',
    'Animals',
    'Easy',
    'Mandala',
    'Food',
    'Nature',
  ];

  static String _categoryEmoji(String cat) {
    final lower = cat.toLowerCase();
    if (lower == 'all') return '✨';
    if (lower.contains('animal') ||
        lower.contains('cat') ||
        lower.contains('dog')) {
      return '🐾';
    }
    if (lower.contains('food') ||
        lower.contains('fruit') ||
        lower.contains('sweet')) {
      return '🍕';
    }
    if (lower.contains('mandala') || lower.contains('pattern')) return '🏵️';
    if (lower.contains('nature') ||
        lower.contains('flower') ||
        lower.contains('garden')) {
      return '🌿';
    }
    if (lower.contains('bird')) return '🦜';
    if (lower.contains('fantasy') || lower.contains('magic')) return '🔮';
    if (lower.contains('vehicle') || lower.contains('car')) return '🚗';
    if (lower.contains('people') ||
        lower.contains('face') ||
        lower.contains('character')) {
      return '👤';
    }
    if (lower.contains('simple') || lower.contains('easy')) return '⭐';
    if (lower.contains('ocean') || lower.contains('sea')) return '🐠';
    return '🎨';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final categories = gallery.categories;
    final isSearching = gallery.searchQuery.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Quick search suggestions bar (when searching or active)
        if (isSearching)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: 32,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _popularSearchTags.length,
                itemBuilder: (context, i) {
                  final tag = _popularSearchTags[i];
                  final isCurrent =
                      gallery.searchQuery.toLowerCase() == tag.toLowerCase();
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PressableScale(
                      onTap: () {
                        searchController?.text = tag;
                        gallery.setSearchQuery(tag);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? AppStyle.primary
                              : Theme.of(context).cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isCurrent
                                ? Colors.transparent
                                : Theme.of(context).dividerColor.withAlpha(30),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '#$tag',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? Colors.white
                                    : Theme.of(context).hintColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

        // 2. Main category pills row
        SizedBox(
          height: 44,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length + 1,
            itemBuilder: (context, rawIndex) {
              if (rawIndex == 0) {
                final on = gallery.favoritesOnly;
                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: PressableScale(
                    onTap: () => gallery.toggleFavoritesOnly(),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: on ? Colors.red : Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: on
                              ? Colors.transparent
                              : Theme.of(context).dividerColor.withAlpha(30),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            on ? Icons.favorite : Icons.favorite_border,
                            size: 16,
                            color: on ? Colors.white : null,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            l10n?.favorites ?? 'Favorites',
                            style: TextStyle(
                              color: on ? Colors.white : null,
                              fontWeight: on
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              final index = rawIndex - 1;
              final cat = categories[index];
              final isSelected = gallery.selectedCategory == cat;
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Builder(
                  builder: (chipCtx) => PressableScale(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      gallery.setCategory(cat);
                      Scrollable.ensureVisible(
                        chipCtx,
                        alignment: 0.45,
                        duration: Motion.base,
                        curve: Motion.standard,
                      );
                    },
                    child: AnimatedContainer(
                      duration: Motion.base,
                      curve: Motion.settle,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        gradient: isSelected
                            ? LinearGradient(
                                colors: AppColors.gradientForIndex(index),
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : null,
                        color: isSelected ? null : Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isSelected
                              ? Colors.transparent
                              : Theme.of(context).dividerColor.withAlpha(30),
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: AppColors
                                      .categoryColors[index %
                                          AppColors.categoryColors.length]
                                      .withAlpha(55),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TweenAnimationBuilder<double>(
                            key: ValueKey('cat_emoji_${cat}_$isSelected'),
                            tween: Tween(
                              begin: isSelected ? 0.7 : 1.0,
                              end: 1.0,
                            ),
                            duration: Motion.emphasis,
                            curve: Motion.reward,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: Text(
                              _categoryEmoji(cat),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            cat,
                            style: TextStyle(
                              color: isSelected ? Colors.white : null,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 10),

        // 3. Status filter chips & View Switcher row
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildStatusChip(
                      context,
                      label: l10n?.categoriesAll ?? 'All',
                      icon: null,
                      filter: ArtworkStatusFilter.all,
                    ),
                    const SizedBox(width: 8),
                    _buildStatusChip(
                      context,
                      label: l10n?.notStarted ?? 'Not Started',
                      icon: Icons.star_border_rounded,
                      filter: ArtworkStatusFilter.notStarted,
                    ),
                    const SizedBox(width: 8),
                    _buildStatusChip(
                      context,
                      label: l10n?.inProgress ?? 'In Progress',
                      icon: Icons.timelapse_rounded,
                      filter: ArtworkStatusFilter.inProgress,
                    ),
                    const SizedBox(width: 8),
                    _buildStatusChip(
                      context,
                      label: l10n?.completed ?? 'Completed',
                      icon: Icons.check_circle_outline_rounded,
                      filter: ArtworkStatusFilter.completed,
                    ),
                  ],
                ),
              ),
            ),

            // Shelves Mode Switcher
            const SizedBox(width: 8),
            PressableScale(
              onTap: () {
                gallery.setShelvesView(true);
                gallery.clearFilters();
              },
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: AppStyle.primary.withAlpha(20),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppStyle.primary.withAlpha(60),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.collections_bookmark_rounded,
                      size: 13,
                      color: AppStyle.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n?.shelves ?? 'Shelves',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppStyle.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusChip(
    BuildContext context, {
    required String label,
    required IconData? icon,
    required ArtworkStatusFilter filter,
  }) {
    final isSelected = gallery.statusFilter == filter;
    return PressableScale(
      onTap: () => gallery.setStatusFilter(filter),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppStyle.primary : Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? Colors.transparent
                : Theme.of(context).dividerColor.withAlpha(30),
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppStyle.primary.withAlpha(50),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13,
                color: isSelected ? Colors.white : Theme.of(context).hintColor,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtworkShelf extends StatefulWidget {
  final String title;
  final String emoji;
  final String subtitle;
  final List<PixelArt> items;
  final GalleryProvider gallery;
  final AppSettingsProvider settings;
  final void Function(PixelArt art) onTapArt;
  final void Function(PixelArt art) onFavorite;
  final VoidCallback? onSeeAll;

  const _ArtworkShelf({
    required this.title,
    required this.emoji,
    required this.subtitle,
    required this.items,
    required this.gallery,
    required this.settings,
    required this.onTapArt,
    required this.onFavorite,
    this.onSeeAll,
  });

  @override
  State<_ArtworkShelf> createState() => _ArtworkShelfState();
}

class _ArtworkShelfState extends State<_ArtworkShelf> {
  int _currentPage = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isExpanded = Responsive.isExpanded(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
          child: Row(
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        '${widget.emoji} ${widget.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).dividerColor.withAlpha(20),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${widget.items.length}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              CarouselPageDots(
                count: widget.items.length,
                currentIndex: _currentPage,
              ),
              const SizedBox(width: 8),
              if (widget.onSeeAll != null)
                PressableScale(
                  onTap: widget.onSeeAll!,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n?.viewAll ?? 'View all',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppStyle.primary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 11,
                          color: AppStyle.primary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        JuicyCarousel(
          itemCount: widget.items.length,
          height: isExpanded ? 238 : 212,
          flexWeights: isExpanded ? const [4, 3, 2, 1] : const [5, 3, 1],
          padding: EdgeInsets.symmetric(horizontal: isExpanded ? 20 : 12),
          onTap: (index) {
            HapticFeedback.selectionClick();
            widget.onTapArt(widget.items[index]);
          },
          onPageChanged: (page) {
            if (mounted) setState(() => _currentPage = page);
          },
          itemBuilder: (context, index) {
            final art = widget.items[index];
            return _ShelfArtworkCard(
              art: art,
              gallery: widget.gallery,
              settings: widget.settings,
              onFavorite: () => widget.onFavorite(art),
            );
          },
        ),
      ],
    );
  }
}

class _ShelfArtworkCard extends StatelessWidget {
  final PixelArt art;
  final GalleryProvider gallery;
  final AppSettingsProvider settings;
  final VoidCallback onFavorite;

  const _ShelfArtworkCard({
    required this.art,
    required this.gallery,
    required this.settings,
    required this.onFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCompleted = gallery.isCompleted(art.id);
    final isFavorite = gallery.isFavorite(art.id);
    final isUnlocked = gallery.isUnlocked(art, settings.isProUser);
    final progress = gallery.artProgressPercent(art);
    final inProgress = !isCompleted && progress > 0 && progress < 100;

    return Semantics(
      label: art.name,
      button: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final detailOpacity = ((width - 96) / 42).clamp(0.0, 1.0);
          final isHero = width >= 145;

          return DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              border: Border.all(
                color: isCompleted
                    ? AppStyle.mint.withAlpha(140)
                    : (isHero
                          ? AppStyle.primary.withAlpha(isDark ? 90 : 60)
                          : (isDark
                                ? Colors.white.withAlpha(15)
                                : Colors.black.withAlpha(12))),
                width: isHero || isCompleted ? 1.3 : 1,
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            child: SpecularSheen(
              enabled: isHero || isCompleted,
              child: Stack(
                children: [
                  // 1. Full-Bleed Artwork Canvas
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? [
                                  const Color(0xFF222433),
                                  const Color(0xFF191A26),
                                ]
                              : [
                                  const Color(0xFFF7F8FA),
                                  const Color(0xFFECEFF5),
                                ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: RepaintBoundary(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: art.gridWidth.toDouble(),
                            height: art.gridHeight.toDouble(),
                            child: CustomPaint(
                              painter: ArtPreviewPainter(
                                art: art,
                                isCompleted: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 2. Bottom Gradient Scrim & Meta Overlay (fades in as card expands)
                  if (detailOpacity > 0.02)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Opacity(
                        opacity: detailOpacity,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.transparent,
                                Colors.black.withOpacity(0.0),
                                Colors.black.withOpacity(0.42),
                                Colors.black.withOpacity(0.75),
                              ],
                              stops: const [0.0, 0.15, 0.55, 1.0],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              _buildColorPaletteChip(context),
                              if (width >= 135) _buildGridSizeChip(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // Favorite button (top-right)
                  if (detailOpacity > 0.02)
                    Positioned(
                      top: 7,
                      right: 7,
                      child: Opacity(
                        opacity: detailOpacity,
                        child: FavoriteHeartButton(
                          isFavorite: isFavorite,
                          onTap: onFavorite,
                          iconSize: 15,
                          padding: const EdgeInsets.all(6),
                          darkBackdrop: true,
                        ),
                      ),
                    ),
                  // Status / Lock badge (top-left)
                  if (detailOpacity > 0.02 && isCompleted)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Opacity(
                        opacity: detailOpacity,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Color(0xFF4CAF50),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    )
                  else if (detailOpacity > 0.02 && inProgress)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Opacity(
                        opacity: detailOpacity,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(120),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$progress%',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (detailOpacity > 0.02 && !isUnlocked)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Opacity(
                        opacity: detailOpacity,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF263238).withAlpha(200),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.workspace_premium,
                                color: Color(0xFFFFD54F),
                                size: 13,
                              ),
                              SizedBox(width: 2),
                              Text(
                                'Pro',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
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

  Widget _buildColorPaletteChip(BuildContext context) {
    final maxDots = art.sortedNumbers.length > 3 ? 3 : art.sortedNumbers.length;
    final extraColors = art.colorCount - maxDots;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.40),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white.withOpacity(0.18), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...List.generate(maxDots, (i) {
            final num = art.sortedNumbers[i];
            final color =
                art.colorForNumber(num) ?? AppStyle.numberToColor(num);
            return Align(
              widthFactor: 0.70,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.90),
                    width: 0.8,
                  ),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 1.5),
                  ],
                ),
              ),
            );
          }),
          if (extraColors > 0)
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: Text(
                '+$extraColors',
                style: const TextStyle(
                  fontSize: 9.5,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGridSizeChip(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.40),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white.withOpacity(0.18), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.grid_on_rounded,
            size: 10,
            color: Colors.white.withOpacity(0.9),
          ),
          const SizedBox(width: 3),
          Text(
            '${art.gridWidth}×${art.gridHeight}',
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

typedef _PixelArtCard = PixelArtCard;

/// Live result count + a one-tap "Clear" affordance when filters are active.
class _ResultsCount extends StatelessWidget {
  final GalleryProvider gallery;
  final int count;
  final VoidCallback? onClear;

  const _ResultsCount({
    required this.gallery,
    required this.count,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final q = gallery.searchQuery;
    final status = gallery.statusFilter;
    String statusDesc = '';
    if (status == ArtworkStatusFilter.notStarted) {
      statusDesc = ' · ${l10n?.notStarted ?? 'Not started'}';
    }
    if (status == ArtworkStatusFilter.inProgress) {
      statusDesc = ' · ${l10n?.inProgress ?? 'In progress'}';
    }
    if (status == ArtworkStatusFilter.completed) {
      statusDesc = ' · ${l10n?.completed ?? 'Completed'}';
    }

    final artworkWord = count == 1 ? 'artwork' : 'artworks';
    final label =
        '$count $artworkWord$statusDesc'
        '${q.isNotEmpty ? ' for "$q"' : ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 20, 0),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).hintColor,
            ),
          ),
          const Spacer(),
          if (gallery.hasActiveFilter)
            GestureDetector(
              onTap: onClear ?? gallery.clearFilters,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: AppStyle.primary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    l10n?.clearFilters ?? 'Clear filters',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppStyle.primary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Placeholder shimmer cards shown while the catalog loads, instead of a bare
/// spinner — keeps the gallery's shape so the load feels faster.
class _SkeletonGrid extends StatelessWidget {
  const _SkeletonGrid();

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = Responsive.catalogColumns(
      MediaQuery.sizeOf(context).width,
    );
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 0.78,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) => _ShimmerCard(delayFraction: (index % 4) / 4),
          childCount: crossAxisCount * 3,
        ),
      ),
    );
  }
}

class _ShimmerCard extends StatefulWidget {
  final double delayFraction;
  const _ShimmerCard({required this.delayFraction});

  @override
  State<_ShimmerCard> createState() => _ShimmerCardState();
}

class _ShimmerCardState extends State<_ShimmerCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).brightness == Brightness.light
        ? Colors.grey.shade300
        : Colors.white.withAlpha(20);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        // A highlight band sweeping diagonally across the card — an actual
        // shimmer rather than an opacity blink.
        final t = ((_c.value + widget.delayFraction) % 1.0);
        return Container(
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [base, Color.lerp(base, Colors.white, 0.35)!, base],
              stops: [
                (t * 1.6 - 0.5).clamp(0.0, 1.0),
                (t * 1.6 - 0.3).clamp(0.0, 1.0),
                (t * 1.6 - 0.1).clamp(0.0, 1.0),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Friendly empty state that distinguishes "no matches for current filters"
/// from "the catalog itself is empty".
class _EmptyState extends StatelessWidget {
  final GalleryProvider gallery;
  final VoidCallback? onClear;
  const _EmptyState({required this.gallery, this.onClear});

  @override
  Widget build(BuildContext context) {
    final filtered = gallery.hasActiveFilter;
    final q = gallery.searchQuery;
    final status = gallery.statusFilter;

    String emptyMsg;
    if (q.isNotEmpty) {
      emptyMsg = 'Nothing matches "$q" with the current filters.';
    } else if (status == ArtworkStatusFilter.notStarted) {
      emptyMsg = 'You have colored all artworks in this category!';
    } else if (status == ArtworkStatusFilter.inProgress) {
      emptyMsg = 'No artworks currently in progress. Tap any artwork to start!';
    } else if (status == ArtworkStatusFilter.completed) {
      emptyMsg = 'No completed artworks yet. Finish an artwork to see it here!';
    } else {
      emptyMsg = filtered
          ? 'No artworks match the current filters.'
          : 'Pull to refresh, or check back soon for new pieces.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              filtered ? Icons.search_off_rounded : Icons.palette_outlined,
              size: 56,
              color: Theme.of(context).hintColor,
            ),
            const SizedBox(height: 16),
            Text(
              filtered ? 'No matches found' : 'No artworks yet',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              emptyMsg,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).hintColor,
              ),
            ),
            if (filtered) ...[
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: onClear ?? gallery.clearFilters,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(
                  AppLocalizations.of(context)?.clearFilters ?? 'Clear filters',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppStyle.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Attractive exit dialog with an animated navigation button to More Games & Apps.
class _ExitConfirmationDialog extends StatefulWidget {
  final BuildContext parentContext;

  const _ExitConfirmationDialog({required this.parentContext});

  @override
  State<_ExitConfirmationDialog> createState() =>
      _ExitConfirmationDialogState();
}

class _ExitConfirmationDialogState extends State<_ExitConfirmationDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.98, end: 1.03).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _glowAnimation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final flavor = FlavorConfig.current;
    final titleColor = isDark ? Colors.white : const Color(0xFF231F38);
    final subColor = isDark ? Colors.white70 : const Color(0xFF636177);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      elevation: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF26213D), const Color(0xFF161324)]
                : [Colors.white, const Color(0xFFF7F5FF)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: flavor.primary.withAlpha(isDark ? 80 : 50),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(isDark ? 110 : 35),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header Icon with layered glow
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        flavor.primary.withAlpha(50),
                        flavor.secondary.withAlpha(25),
                      ],
                    ),
                  ),
                ),
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: flavor.brandGradient,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: flavor.primary.withAlpha(120),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.palette_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              l10n?.exitDialogTitle ?? 'Leaving So Soon?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n?.exitDialogMessage ??
                  'Before you go, check out our other relaxing games or keep coloring!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: subColor, height: 1.4),
            ),
            const SizedBox(height: 22),

            // Animated "Check Out Our Other Apps" Navigation Button
            AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Transform.scale(
                  scale: _scaleAnimation.value,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFFFF6D00),
                          const Color(0xFFFF2A6D),
                          flavor.primary,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFFFF2A6D,
                          ).withAlpha((_glowAnimation.value * 140).toInt()),
                          blurRadius: 16 * _glowAnimation.value + 4,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          Navigator.of(context).pop(false);
                          Navigator.of(widget.parentContext).push(
                            MaterialPageRoute(
                              builder: (_) => const MoreAppsScreen(),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(50),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 14),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Check Out Our Other Apps',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                        letterSpacing: -0.2,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Free puzzle & coloring adventures',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(40),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  color: Colors.white,
                                  size: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),

            // Action row: Keep Playing / Exit App
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      side: BorderSide(
                        color: isDark ? Colors.white24 : Colors.black12,
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(
                      l10n?.exitDialogKeepPlaying ?? 'Keep Playing',
                      style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black87,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      backgroundColor: isDark
                          ? const Color(0xFF381E28)
                          : const Color(0xFFFFEBEE),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: const Color(
                            0xFFFF5252,
                          ).withAlpha(isDark ? 80 : 50),
                        ),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(
                      l10n?.exitDialogExit ?? 'Exit App',
                      style: const TextStyle(
                        color: Color(0xFFFF5252),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
