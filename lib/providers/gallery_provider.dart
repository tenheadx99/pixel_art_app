import 'dart:developer' as developer;
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:pixel_art_app/data/models/festive_campaign.dart';
import 'package:pixel_art_app/data/models/home_engagement_config.dart';
import 'package:pixel_art_app/data/models/pixel_art.dart';
import 'package:pixel_art_app/data/models/shelf_config.dart';
import 'package:pixel_art_app/data/models/split_art.dart';
import 'package:pixel_art_app/data/services/daily_pixel_service.dart';
import 'package:pixel_art_app/data/services/database_service.dart';
import 'package:pixel_art_app/data/services/analytics_service.dart';
import 'package:pixel_art_app/data/services/local_storage_service.dart';
import 'package:pixel_art_app/data/services/remote_catalog_service.dart';
import 'package:pixel_art_app/config/app_constants.dart';
import 'package:pixel_art_app/data/services/ad_service.dart';
import 'package:pixel_art_app/data/services/auth_service.dart';
import 'package:pixel_art_app/data/services/cloud_sync_service.dart';
import 'package:pixel_art_app/providers/app_settings_provider.dart';

enum ArtworkStatusFilter {
  all,
  notStarted,
  inProgress,
  completed,
}

class GalleryProvider extends ChangeNotifier {
  final LocalStorageService _storageService;
  final DatabaseService _databaseService;
  final RemoteCatalogService? _remoteCatalogService;
  final DailyPixelService? _dailyPixelService;

  List<PixelArt> _catalog = [];
  Set<String> _completedIds = {};
  Set<String> _favoriteIds = {};
  String _selectedCategory = 'All';
  bool _isLoading = false;

  GalleryProvider(
    this._storageService,
    this._databaseService, [
    this._remoteCatalogService,
    this._dailyPixelService,
  ]);

  List<PixelArt> get catalog => _catalog;
  Set<String> get completedIds => _completedIds;
  Set<String> get favoriteIds => _favoriteIds;
  bool get isLoading => _isLoading;
  String get selectedCategory => _selectedCategory;

  String _searchQuery = '';
  bool _favoritesOnly = false;
  ArtworkStatusFilter _statusFilter = ArtworkStatusFilter.all;
  bool _shelvesView = true;
  String _sortBy =
      'Default'; // Options: Default, Difficulty (Easy), Difficulty (Hard), Colors (Few), Colors (Many)

  String get searchQuery => _searchQuery;
  String get sortBy => _sortBy;
  bool get favoritesOnly => _favoritesOnly;
  ArtworkStatusFilter get statusFilter => _statusFilter;
  bool get shelvesView => _shelvesView;

  bool get shouldShowShelves =>
      _shelvesView &&
      _selectedCategory == 'All' &&
      _searchQuery.isEmpty &&
      !_favoritesOnly &&
      _statusFilter == ArtworkStatusFilter.all;

  /// True when the listing is narrowed by category, search, favorites or status — lets
  /// the empty state distinguish "no matches" from "no catalog".
  bool get hasActiveFilter =>
      _selectedCategory != 'All' ||
      _searchQuery.isNotEmpty ||
      _favoritesOnly ||
      _statusFilter != ArtworkStatusFilter.all;

  void setSearchQuery(String query) {
    _searchQuery = query;
    if (query.trim().isNotEmpty) {
      AnalyticsService().logSearch(query: query.trim());
    }
    notifyListeners();
  }

  void toggleFavoritesOnly() {
    _favoritesOnly = !_favoritesOnly;
    AnalyticsService().logGalleryFilterApplied(
      filterType: 'favorites',
      value: _favoritesOnly ? 'favorites_only' : 'all',
    );
    notifyListeners();
  }

  void setStatusFilter(ArtworkStatusFilter filter) {
    if (_statusFilter == filter) return;
    _statusFilter = filter;
    AnalyticsService().logGalleryFilterApplied(
      filterType: 'status',
      value: filter.name,
    );
    notifyListeners();
  }

  void toggleViewMode() {
    _shelvesView = !_shelvesView;
    _storageService.setBool('gallery_shelves_view', _shelvesView);
    notifyListeners();
  }

  void setShelvesView(bool value) {
    if (_shelvesView == value) return;
    _shelvesView = value;
    _storageService.setBool('gallery_shelves_view', _shelvesView);
    notifyListeners();
  }

  /// Resets every listing filter back to the default "show all" view.
  void clearFilters() {
    _selectedCategory = 'All';
    _searchQuery = '';
    _favoritesOnly = false;
    _statusFilter = ArtworkStatusFilter.all;
    notifyListeners();
  }

  void setSortBy(String option) {
    _sortBy = option;
    notifyListeners();
  }

  List<PixelArt> get filteredCatalog {
    var list = _catalog;
    if (_selectedCategory != 'All') {
      final cleanCat = _selectedCategory.trim().toLowerCase();
      list = list
          .where((a) => a.category.trim().toLowerCase() == cleanCat)
          .toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list
          .where(
            (a) =>
                a.name.toLowerCase().contains(q) ||
                a.category.toLowerCase().contains(q) ||
                (a.activeTag != null && a.activeTag!.toLowerCase().contains(q)),
          )
          .toList();
    }
    if (_favoritesOnly) {
      list = list.where((a) => _favoriteIds.contains(a.id)).toList();
    }

    if (_statusFilter == ArtworkStatusFilter.notStarted) {
      list = list
          .where((a) => !isCompleted(a.id) && artProgressPercent(a) == 0)
          .toList();
    } else if (_statusFilter == ArtworkStatusFilter.inProgress) {
      list = list
          .where(
            (a) =>
                !isCompleted(a.id) &&
                artProgressPercent(a) > 0 &&
                artProgressPercent(a) < 100,
          )
          .toList();
    } else if (_statusFilter == ArtworkStatusFilter.completed) {
      list = list
          .where((a) => isCompleted(a.id) || artProgressPercent(a) >= 100)
          .toList();
    }

    if (_sortBy == 'Difficulty (Easy)') {
      list = List.from(list)
        ..sort(
          (a, b) => (a.gridWidth * a.gridHeight).compareTo(
            b.gridWidth * b.gridHeight,
          ),
        );
    } else if (_sortBy == 'Difficulty (Hard)') {
      list = List.from(list)
        ..sort(
          (a, b) => (b.gridWidth * b.gridHeight).compareTo(
            a.gridWidth * a.gridHeight,
          ),
        );
    } else if (_sortBy == 'Colors (Few)') {
      list = List.from(list)
        ..sort((a, b) => a.colorCount.compareTo(b.colorCount));
    } else if (_sortBy == 'Colors (Many)') {
      list = List.from(list)
        ..sort((a, b) => b.colorCount.compareTo(a.colorCount));
    }

    return list;
  }

  List<String> get categories {
    final cats = <String>{'All'};
    for (final art in _catalog) {
      cats.add(art.category);
    }
    return cats.toList()..sort();
  }

  /// Up to 10 latest or recently added artworks, prioritizing newly added
  /// remote artworks and items tagged 'NEW'.
  List<PixelArt> get newArrivals {
    final list = <PixelArt>[];
    final seen = <String>{};

    // 1. Prioritize remote artworks and artworks explicitly tagged NEW
    for (final a in _catalog) {
      if (a.id.startsWith('rmt_') || a.activeTag?.toUpperCase() == 'NEW') {
        if (seen.add(a.id)) {
          list.add(a);
        }
      }
    }

    // 2. Fill remainder with latest bundled artworks (from reverse of catalog)
    if (list.length < 10) {
      for (final a in _catalog.reversed) {
        if (seen.add(a.id)) {
          list.add(a);
          if (list.length >= 10) break;
        }
      }
    }

    return list.take(10).toList();
  }

  /// Bite-sized, quick pixel art: grid area <= 484 (up to 22x22) or <= 8 colors
  List<PixelArt> get quickBites {
    final bites = _catalog
        .where((a) => (a.gridWidth * a.gridHeight <= 484) || a.colorCount <= 8)
        .toList();
    return bites.take(12).toList();
  }

  /// Artworks for a specific category (case-insensitive & trimmed matching)
  List<PixelArt> artworksForCategory(String category) {
    final target = category.trim().toLowerCase();
    return _catalog
        .where((a) => a.category.trim().toLowerCase() == target)
        .toList();
  }

  /// Categories suitable for horizontal shelves (at least 1 artwork)
  List<String> get shelfCategories {
    final counts = <String, int>{};
    for (final a in _catalog) {
      final cat = a.category.trim();
      if (cat.isNotEmpty && cat.toLowerCase() != 'all') {
        counts[cat] = (counts[cat] ?? 0) + 1;
      }
    }
    final cats = counts.keys.toList();
    cats.sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return cats;
  }

  List<ShelfConfig>? _overrideShelves;

  @visibleForTesting
  void setOverrideShelves(List<ShelfConfig>? shelves) {
    _overrideShelves = shelves;
    notifyListeners();
  }

  /// Top 10 most popular or highlighted artworks
  List<PixelArt> get top10Artworks {
    final list = List<PixelArt>.from(_catalog);
    list.sort((a, b) {
      int score(PixelArt art) {
        final tag = art.activeTag?.toUpperCase() ?? '';
        if (tag == 'POPULAR' || tag == 'HOT' || tag == 'TRENDING') return 3;
        if (tag == 'NEW' || art.id.startsWith('rmt_')) return 2;
        if (art.isPremium) return 1;
        return 0;
      }

      final aScore = score(a);
      final bScore = score(b);
      if (aScore != bScore) return bScore.compareTo(aScore);
      return (b.gridWidth * b.gridHeight).compareTo(a.gridWidth * a.gridHeight);
    });
    return list.take(10).toList();
  }

  /// Artworks tagged or timed for current season/festivals (Diwali, Holidays, Seasonal)
  List<PixelArt> get seasonalArtworks {
    final now = DateTime.now();
    return _catalog.where((a) {
      if (a.availableFrom != null && now.isBefore(a.availableFrom!)) return false;
      if (a.availableUntil != null && now.isAfter(a.availableUntil!)) return false;
      final tag = a.activeTag?.toLowerCase() ?? '';
      if (tag.contains('season') ||
          tag.contains('festiv') ||
          tag.contains('diwali') ||
          tag.contains('hallow') ||
          tag.contains('christm') ||
          tag.contains('holiday') ||
          tag.contains('summer') ||
          tag.contains('spring')) {
        return true;
      }
      final name = a.name.toLowerCase();
      if (name.contains('diya') ||
          name.contains('rangoli') ||
          name.contains('festival') ||
          name.contains('celebrat')) {
        return true;
      }
      return false;
    }).toList();
  }

  /// Dynamic festive campaign loaded from remote catalog
  FestiveCampaign? get festiveCampaign => _remoteCatalogService?.festiveCampaign;

  /// Dynamic home engagement configuration loaded from remote catalog
  HomeEngagementConfig? get homeEngagement =>
      _remoteCatalogService?.homeEngagement;

  /// Active list of shelves ordered according to admin configuration or default layout
  List<ShelfConfig> get activeShelves {
    if (_overrideShelves != null) return _overrideShelves!;
    final remote = _remoteCatalogService?.remoteShelvesConfig;
    if (remote != null && remote.isNotEmpty) {
      // Filter out shelves explicitly disabled in the admin panel
      final enabledRemote = remote.where((s) => s.isEnabled).toList();
      if (enabledRemote.isEmpty) {
        return const [];
      }

      // If remote config explicitly contains category shelves, respect it completely.
      final hasCategoryShelf = enabledRemote.any((s) => s.type == 'category');
      if (hasCategoryShelf) {
        return enabledRemote;
      }

      // If remote only has presets without category shelves, append category shelves
      // so categories (including remote categories) remain accessible on home shelves.
      final combined = List<ShelfConfig>.from(enabledRemote);
      var maxSort = enabledRemote.fold<int>(
        0,
        (max, s) => s.sortOrder > max ? s.sortOrder : max,
      );
      for (final cat in shelfCategories) {
        maxSort += 10;
        combined.add(
          ShelfConfig(
            id: 'cat_${cat.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
            title: cat,
            emoji: _categoryEmoji(cat),
            type: 'category',
            category: cat,
            subtitle: '${artworksForCategory(cat).length} artworks',
            sortOrder: maxSort,
          ),
        );
      }
      return combined;
    }

    final defaults = <ShelfConfig>[
      const ShelfConfig(
        id: 'top10',
        title: 'Top 10 Picks',
        emoji: '🔥',
        type: 'top10',
        subtitle: 'Most popular artworks',
        sortOrder: 10,
      ),
    ];

    if (seasonalArtworks.isNotEmpty) {
      defaults.add(
        const ShelfConfig(
          id: 'seasonal',
          title: 'Festive & Seasonal',
          emoji: '🎉',
          type: 'seasonal',
          subtitle: 'Special celebration collection',
          sortOrder: 20,
        ),
      );
    }

    defaults.addAll([
      const ShelfConfig(
        id: 'new',
        title: 'New & Trending',
        emoji: '✨',
        type: 'new',
        subtitle: 'Fresh arrivals',
        sortOrder: 30,
      ),
      const ShelfConfig(
        id: 'quick',
        title: 'Quick & Easy',
        emoji: '⚡',
        type: 'quick',
        subtitle: 'Bite-sized (< 10 mins)',
        sortOrder: 40,
      ),
    ]);

    var catIndex = 0;
    for (final cat in shelfCategories) {
      defaults.add(
        ShelfConfig(
          id: 'cat_${cat.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          title: cat,
          emoji: _categoryEmoji(cat),
          type: 'category',
          category: cat,
          subtitle: '${artworksForCategory(cat).length} artworks',
          sortOrder: 50 + (catIndex * 10),
        ),
      );
      catIndex++;
    }

    return defaults;
  }

  static String _categoryEmoji(String cat) {
    final lower = cat.toLowerCase();
    if (lower == 'all') return '✨';
    if (lower.contains('animal') || lower.contains('cat') || lower.contains('dog')) return '🐾';
    if (lower.contains('food') || lower.contains('fruit') || lower.contains('sweet')) return '🍕';
    if (lower.contains('mandala') || lower.contains('pattern')) return '🏵️';
    if (lower.contains('nature') || lower.contains('flower') || lower.contains('garden')) return '🌿';
    if (lower.contains('bird')) return '🦜';
    if (lower.contains('fantasy') || lower.contains('magic')) return '🔮';
    if (lower.contains('vehicle') || lower.contains('car')) return '🚗';
    if (lower.contains('people') || lower.contains('face') || lower.contains('character')) return '👤';
    if (lower.contains('simple') || lower.contains('easy')) return '⭐';
    if (lower.contains('ocean') || lower.contains('sea')) return '🐠';
    return '🎨';
  }

  /// Resolves the actual PixelArt list for a given shelf
  List<PixelArt> itemsForShelf(ShelfConfig shelf) {
    switch (shelf.type) {
      case 'top10':
        return top10Artworks;
      case 'seasonal':
        return seasonalArtworks;
      case 'new':
        return newArrivals;
      case 'quick':
        return quickBites;
      case 'category':
        final cat = shelf.category ?? shelf.title;
        return artworksForCategory(cat);
      case 'custom':
        if (shelf.artworkIds != null && shelf.artworkIds!.isNotEmpty) {
          final catalogMap = {for (final a in _catalog) a.id: a};
          final ordered = <PixelArt>[];
          for (final id in shelf.artworkIds!) {
            if (catalogMap.containsKey(id)) {
              ordered.add(catalogMap[id]!);
            } else {
              final fuzzy = _catalog.cast<PixelArt?>().firstWhere(
                (a) =>
                    a!.id == id ||
                    a.id.startsWith('rmt_${id}_') ||
                    (id.startsWith('rmt_') &&
                        a.id == id.replaceAll(RegExp(r'^rmt_|_.*$'), '')),
                orElse: () => null,
              );
              if (fuzzy != null && !ordered.contains(fuzzy)) {
                ordered.add(fuzzy);
              }
            }
          }
          return ordered;
        }
        if (shelf.tag != null && shelf.tag!.isNotEmpty) {
          final q = shelf.tag!.trim().toLowerCase();
          return _catalog
              .where((a) => a.activeTag?.toLowerCase() == q)
              .toList();
        }
        return const [];
      default:
        if (shelf.category != null) {
          return artworksForCategory(shelf.category!);
        }
        return const [];
    }
  }

  static List<PixelArt> _deduplicate(List<PixelArt> arts) {
    final seen = <String>{};
    final unique = <PixelArt>[];
    for (final art in arts) {
      if (seen.add(art.id)) {
        unique.add(art);
      }
    }
    return unique;
  }

  Future<void> loadCatalog(List<PixelArt> preMade) async {
    _isLoading = true;
    notifyListeners();

    _catalog = _deduplicate(preMade);
    _completedIds = _storageService.getStringSet(
      AppConstants.completedIdsPrefKey,
    );
    _favoriteIds = _storageService.getStringSet('favorite_ids');
    _diamondUnlockedIds = _storageService.getStringSet(_diamondUnlockedPrefKey);
    _shelvesView = _storageService.getBool('gallery_shelves_view', defaultValue: true);
    _loadStreak();

    _isLoading = false;
    notifyListeners();
  }

  /// Artworks kept in the catalog only because this user has local state on
  /// them (see RemoteCatalogService.retiredIds). Colorable, but never
  /// promoted as the daily fallback.
  Set<String> _retiredIds = {};

  /// Re-evaluates time-sensitive getters (`activeTag` / `tagExpiresAt`,
  /// `availableFrom` / `availableUntil`) on foreground resume without
  /// waiting for a full catalog refetch.
  void refreshEphemeralMetadata() {
    notifyListeners();
  }

  /// Replaces the catalog once the remote (admin-published) merge lands.
  /// User state (completed/favorites/progress) is keyed by art id and needs
  /// no migration.
  void updateCatalog(List<PixelArt> catalog, {Set<String> retiredIds = const {}}) {
    _catalog = _deduplicate(catalog);
    _retiredIds = retiredIds;
    // The selected category may have been renamed/hidden by the update.
    if (_selectedCategory != 'All' &&
        !_catalog.any((a) => a.category == _selectedCategory)) {
      _selectedCategory = 'All';
    }
    notifyListeners();
  }

  /// Appends or updates dynamic artworks fetched from remote catalog / local cache.
  void addDynamicArtworks(List<PixelArt> dynamicArts) {
    final existingIds = _catalog.map((a) => a.id).toSet();
    final updated = List<PixelArt>.from(_catalog);
    for (final art in dynamicArts) {
      if (!existingIds.contains(art.id)) {
        updated.add(art);
        existingIds.add(art.id);
      } else {
        final index = updated.indexWhere((a) => a.id == art.id);
        if (index >= 0) {
          updated[index] = art;
        }
      }
    }
    updateCatalog(updated);
  }

  // --- Daily Pixel & Streak Insurance ---

  static const String _streakPrefKey = 'daily_streak';
  static const String _streakDatePrefKey = 'daily_last_date';
  static const String _bestStreakPrefKey = 'daily_best_streak';
  static const String _streakFreezesPrefKey = 'streak_freezes';
  static const String _streakBrokenAtPrefKey = 'streak_broken_at_ms';
  static const String _streakBrokenValuePrefKey = 'streak_broken_value';
  static const String _plusFreezeMonthPrefKey = 'plus_freeze_month';
  static const String _streakDatesPrefKey = 'streak_active_dates';

  /// Date the daily artwork itself was completed. Drives the banner "done"
  /// state and the streak-bonus claim — distinct from [_streakDatePrefKey],
  /// which any completed artwork can advance.
  static const String _dailyDoneDatePrefKey = 'daily_done_date';

  /// Per-day pin: `daily_art_id_<yyyy-MM-dd>` -> art id. Written once by
  /// [resolveDailyArt]; while pinned, the daily cannot change mid-day even if
  /// an admin publish reshuffles the catalog.
  static const String _dailyPinPrefix = 'daily_art_id_';

  int _dailyStreak = 0;
  int _bestStreak = 0;
  int _streakFreezes = 0;
  int _streakBrokenAtMs = 0;
  int _streakBrokenValue = 0;

  int get dailyStreak => _dailyStreak;
  int get bestStreak => _bestStreak;
  int get streakFreezes => _streakFreezes;
  int get streakBrokenAtMs => _streakBrokenAtMs;
  int get streakBrokenValue => _streakBrokenValue;

  bool get canRepairStreak {
    if (_streakBrokenValue <= 0 || _streakBrokenAtMs <= 0) return false;
    final diffMs = DateTime.now().millisecondsSinceEpoch - _streakBrokenAtMs;
    return diffMs >= 0 && diffMs <= 48 * 3600 * 1000;
  }

  static PixelArt? dailyArtFor(DateTime date, List<PixelArt> catalog) =>
      DailyPixelService.fallbackDailyFor(date, catalog);

  /// Catalog minus retired artworks — what the daily fallback may pick from.
  /// An admin-*scheduled* or already-pinned id is still honored even when
  /// retired (explicit intent wins over the retirement heuristic).
  List<PixelArt> get _promotableCatalog => _retiredIds.isEmpty
      ? _catalog
      : _catalog.where((a) => !_retiredIds.contains(a.id)).toList();

  /// Today's Daily Pixel. Prefers the id pinned by [resolveDailyArt]; until a
  /// pin lands (first frame, or offline with a cold schedule cache) it serves
  /// the deterministic fallback rotation.
  PixelArt? get dailyArt {
    final pinnedId = _storageService.getString(
      '$_dailyPinPrefix${_dateKey(DateTime.now())}',
    );
    final pinned = _catalog.firstWhereOrNull((a) => a.id == pinnedId);
    return pinned ??
        DailyPixelService.fallbackDailyFor(DateTime.now(), _promotableCatalog);
  }

  /// Resolves and pins today's daily: admin schedule doc first, deterministic
  /// fallback otherwise. Called after the remote catalog merge so a scheduled
  /// remote artwork is actually present in the catalog. When the schedule is
  /// unreachable (offline, cold cache) today stays unpinned — [dailyArt]
  /// serves the fallback and the next launch retries.
  Future<void> resolveDailyArt() async {
    final service = _dailyPixelService;
    if (service == null || _catalog.isEmpty) return;
    final pinPrefKey = '$_dailyPinPrefix${_dateKey(DateTime.now())}';
    if (_storageService.getString(pinPrefKey).isNotEmpty) return;
    final String? scheduledId;
    try {
      scheduledId = await service.scheduledArtId(_dateKey(DateTime.now()));
    } catch (_) {
      return;
    }
    final art = _catalog.firstWhereOrNull((a) => a.id == scheduledId) ??
        DailyPixelService.fallbackDailyFor(DateTime.now(), _promotableCatalog);
    if (art == null) return;
    _storageService.setString(pinPrefKey, art.id);
    notifyListeners();
  }

  bool get dailyCompletedToday =>
      _storageService.getString(_dailyDoneDatePrefKey) ==
      _dateKey(DateTime.now());

  void _loadStreak() {
    _dailyStreak = _storageService.getInt(_streakPrefKey);
    _bestStreak = _storageService.getInt(_bestStreakPrefKey);
    _streakFreezes = _storageService.getInt(_streakFreezesPrefKey);
    _streakBrokenAtMs = _storageService.getInt(_streakBrokenAtPrefKey);
    _streakBrokenValue = _storageService.getInt(_streakBrokenValuePrefKey);

    final last = _storageService.getString(_streakDatePrefKey);
    final today = DateTime.now();
    final yesterday = today.subtract(const Duration(days: 1));
    // Migration: before the pin/widen release, the streak date advancing
    // meant the daily itself was completed. Seed the new done-date once so
    // upgraders don't see today's already-finished daily flip back to "to do".
    if (_storageService.getString(_dailyDoneDatePrefKey).isEmpty &&
        last == _dateKey(today)) {
      _storageService.setString(_dailyDoneDatePrefKey, last);
    }
    // Missed a day (or more): check freeze or break streak.
    if (last.isNotEmpty &&
        last != _dateKey(today) &&
        last != _dateKey(yesterday)) {
      if (_streakFreezes > 0) {
        _streakFreezes--;
        _storageService.setInt(_streakFreezesPrefKey, _streakFreezes);
        _storageService.setString(_streakDatePrefKey, _dateKey(yesterday));
        AnalyticsService().logDailyRewardClaimed(
          dayStreak: _dailyStreak,
          coins: 0,
        );
      } else {
        if (_dailyStreak > 0) {
          _streakBrokenAtMs = DateTime.now().millisecondsSinceEpoch;
          _streakBrokenValue = _dailyStreak;
          _storageService.setInt(_streakBrokenAtPrefKey, _streakBrokenAtMs);
          _storageService.setInt(_streakBrokenValuePrefKey, _streakBrokenValue);
          AnalyticsService().logStreakBroken(brokenStreakValue: _streakBrokenValue);
        }
        _dailyStreak = 0;
        _storageService.setInt(_streakPrefKey, 0);
      }
    } else if (!canRepairStreak && _streakBrokenValue > 0) {
      _streakBrokenAtMs = 0;
      _streakBrokenValue = 0;
      _storageService.setInt(_streakBrokenAtPrefKey, 0);
      _storageService.setInt(_streakBrokenValuePrefKey, 0);
    }
  }

  bool buyStreakFreeze(AppSettingsProvider settings) {
    if (_streakFreezes >= 2) return false;
    if (settings.useDiamonds(150, itemName: 'streak_freeze')) {
      _streakFreezes++;
      _storageService.setInt(_streakFreezesPrefKey, _streakFreezes);
      notifyListeners();
      return true;
    }
    return false;
  }

  void checkAndGrantPlusMonthlyFreeze(bool isPlusActive) {
    if (!isPlusActive) return;
    final now = DateTime.now();
    final currentMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final lastGranted = _storageService.getString(_plusFreezeMonthPrefKey);
    if (lastGranted != currentMonth) {
      _storageService.setString(_plusFreezeMonthPrefKey, currentMonth);
      if (_streakFreezes < 2) {
        _streakFreezes++;
        _storageService.setInt(_streakFreezesPrefKey, _streakFreezes);
        notifyListeners();
      }
    }
  }

  bool repairStreakWithDiamonds(AppSettingsProvider settings) {
    if (!canRepairStreak) return false;
    final brokenVal = _streakBrokenValue;
    if (settings.useDiamonds(300, itemName: 'streak_repair')) {
      AnalyticsService().logStreakRepaired(repairedValue: brokenVal);
      _restoreStreak();
      return true;
    }
    return false;
  }

  void repairStreakWithAd(AdService adService, VoidCallback onRewarded) {
    if (!canRepairStreak) return;
    final brokenVal = _streakBrokenValue;
    adService.showRewardedAd(
      placement: 'streak_repair',
      onRewarded: () {
        AnalyticsService().logStreakRepaired(repairedValue: brokenVal);
        _restoreStreak();
        onRewarded();
      },
    );
  }

  void _restoreStreak() {
    _dailyStreak = _streakBrokenValue;
    _storageService.setInt(_streakPrefKey, _dailyStreak);
    final todayStr = _dateKey(DateTime.now());
    final yesterdayStr = _dateKey(DateTime.now().subtract(const Duration(days: 1)));
    final last = _storageService.getString(_streakDatePrefKey);
    if (last != todayStr) {
      _storageService.setString(_streakDatePrefKey, yesterdayStr);
    }
    if (_dailyStreak > _bestStreak) {
      _bestStreak = _dailyStreak;
      _storageService.setInt(_bestStreakPrefKey, _bestStreak);
    }
    _streakBrokenAtMs = 0;
    _streakBrokenValue = 0;
    _storageService.setInt(_streakBrokenAtPrefKey, 0);
    _storageService.setInt(_streakBrokenValuePrefKey, 0);
    notifyListeners();
  }

  void _registerDailyCompletion() {
    final today = _dateKey(DateTime.now());
    final last = _storageService.getString(_streakDatePrefKey);
    if (last == today) return;
    final yesterday = _dateKey(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    _dailyStreak = last == yesterday ? _dailyStreak + 1 : 1;
    _storageService.setInt(_streakPrefKey, _dailyStreak);
    _storageService.setString(_streakDatePrefKey, today);
    _recordStreakDate(today);
    AnalyticsService().logDailyRewardClaimed(dayStreak: _dailyStreak, coins: 0);
    if (_dailyStreak > _bestStreak) {
      _bestStreak = _dailyStreak;
      _storageService.setInt(_bestStreakPrefKey, _bestStreak);
    }
  }

  /// Appends [dateKey] to the persistent streak dates history (capped at 90
  /// days to limit storage). Used by the streak calendar UI.
  void _recordStreakDate(String dateKey) {
    final existing = _storageService.getString(_streakDatesPrefKey);
    final dates = existing.isEmpty ? <String>{} : existing.split(',').toSet();
    dates.add(dateKey);
    // Trim to last 90 days to prevent unbounded growth
    final cutoff = DateTime.now().subtract(const Duration(days: 90));
    dates.removeWhere((d) {
      final parsed = DateTime.tryParse(d);
      return parsed != null && parsed.isBefore(cutoff);
    });
    _storageService.setString(_streakDatesPrefKey, dates.join(','));
  }

  /// Set of yyyy-MM-dd date keys where the user was active (completed at least
  /// one artwork). Used by the streak calendar dialog.
  Set<String> get streakActiveDays {
    final raw = _storageService.getString(_streakDatesPrefKey);
    if (raw.isEmpty) {
      // Seed from the current streak: if user has a 5-day streak ending today,
      // backfill the last 5 days so the calendar isn't empty on first upgrade.
      final last = _storageService.getString(_streakDatePrefKey);
      if (last.isNotEmpty && _dailyStreak > 0) {
        final lastDate = DateTime.tryParse(last);
        if (lastDate != null) {
          final seeded = <String>{};
          for (int i = 0; i < _dailyStreak; i++) {
            seeded.add(_dateKey(lastDate.subtract(Duration(days: i))));
          }
          _storageService.setString(_streakDatesPrefKey, seeded.join(','));
          return seeded;
        }
      }
      return {};
    }
    return raw.split(',').toSet();
  }

  /// Whether the user has completed at least one artwork today (any artwork,
  /// not just the daily). Used by the streak calendar and notifications.
  bool get todayCompleted =>
      _storageService.getString(_streakDatePrefKey) == _dateKey(DateTime.now());

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Saved coloring progress (0-100) for [id]; written by ColoringProvider.
  int progressPercent(String id) =>
      _storageService.getInt('pixelart_progress_${id}_pct');

  /// Fillable cell counts per part, memoized per parent id (one 36k-cell scan
  /// for a 192x192 parent; the catalog instance is stable between updates).
  final Map<String, List<int>> _partFillableCache = {};

  List<int> _partFillables(PixelArt parent) => _partFillableCache.putIfAbsent(
    parent.id,
    () => SplitArt.partFillableCounts(parent),
  );

  /// Progress (0-100) for [art], aggregating part saves for split artworks
  /// weighted by each part's fillable cells. Empty parts count as complete.
  int artProgressPercent(PixelArt art) {
    if (!art.isSplit) return progressPercent(art.id);
    final fillables = _partFillables(art);
    int total = 0;
    int done = 0;
    for (int i = 0; i < art.partCount; i++) {
      total += fillables[i];
      done += fillables[i] * partProgressPercent(art, i);
    }
    return total == 0 ? 100 : done ~/ total;
  }

  /// Progress (0-100) of part [index] of a split [parent]. Parts with no
  /// fillable cells are always 100 (there is nothing to color).
  int partProgressPercent(PixelArt parent, int index) {
    if (_partFillables(parent)[index] == 0) return 100;
    return progressPercent(SplitArt.partId(parent.id, index));
  }

  /// Whether every (non-empty) part of a split [parent] is fully colored.
  bool partsAllComplete(PixelArt parent) {
    for (int i = 0; i < parent.partCount; i++) {
      if (partProgressPercent(parent, i) < 100) return false;
    }
    return true;
  }

  /// Timestamp (ms since epoch) of latest coloring progress saved for [art].
  int artProgressTimestamp(PixelArt art) {
    int maxTs = _storageService.getInt('pixelart_progress_${art.id}_ts');
    if (art.isSplit) {
      for (int i = 0; i < art.partCount; i++) {
        final partId = SplitArt.partId(art.id, i);
        final partTs =
            _storageService.getInt('pixelart_progress_${partId}_ts');
        if (partTs > maxTs) maxTs = partTs;
      }
    }
    return maxTs;
  }

  /// Artworks the user has started but not finished, ordered by most recently
  /// colored first (recency timestamp) and capped at 10 items.
  List<PixelArt> get inProgressArts {
    final list = _catalog.where((a) {
      final p = artProgressPercent(a);
      return p > 0 && p < 100;
    }).toList();
    list.sort(
      (a, b) => artProgressTimestamp(b).compareTo(artProgressTimestamp(a)),
    );
    return list.take(10).toList();
  }

  /// Re-reads derived state (e.g. after returning from the coloring screen).
  void refresh() => notifyListeners();

  /// Best-effort local cache of a remote artwork the user is opening, so it
  /// stays playable if its Firestore doc later vanishes (deleted, expired,
  /// hidden). Fire-and-forget; non-remote ids are ignored by the service.
  void noteArtworkOpened(PixelArt art) {
    _remoteCatalogService?.cacheTouchedArtwork(art);
  }

  bool isCompleted(String id) => _completedIds.contains(id);

  bool isFavorite(String id) => _favoriteIds.contains(id);

  void toggleFavorite(String id) {
    final willBeFavorite = !_favoriteIds.contains(id);
    if (!willBeFavorite) {
      _favoriteIds.remove(id);
    } else {
      _favoriteIds.add(id);
    }
    _storageService.setStringList('favorite_ids', _favoriteIds.toList());
    AnalyticsService().logFavoriteToggled(artId: id, isFavorite: willBeFavorite);
    notifyListeners();
  }

  void markCompleted(String id) {
    _completedIds.add(id);
    _storageService.addToStringSet(AppConstants.completedIdsPrefKey, id);
    if (SplitArt.isPartId(id)) {
      // Parts are user-invisible sub-artworks: no completion stats for them.
      // Finishing the last part completes the parent (stats reported once).
      final parentId = SplitArt.parentIdOf(id);
      final parent = _catalog.where((a) => a.id == parentId).firstOrNull;
      if (parent != null &&
          !isCompleted(parent.id) &&
          partsAllComplete(parent)) {
        markCompleted(parent.id);
        return;
      }
      notifyListeners();
      return;
    }
    _databaseService.incrementCompleted(id);
    _remoteCatalogService?.reportCompletion(id, isDaily: id == dailyArt?.id);
    if (id == dailyArt?.id) {
      _storageService.setString(
        _dailyDoneDatePrefKey,
        _dateKey(DateTime.now()),
      );
    }
    // Any finished artwork keeps the streak alive (at most once per day); the
    // daily itself additionally flips the banner/bonus state above. A streak
    // that only advanced on one specific piece punished users who coloured
    // three other things that day.
    _registerDailyCompletion();
    notifyListeners();

    // Automatically sync newly completed artwork to Firestore
    _syncCompletionToCloud();
  }

  void _syncCompletionToCloud() {
    try {
      final uid = AuthService().uid;
      if (uid != null) {
        CloudSyncService().syncUserData(
          userId: uid,
          storage: _storageService,
          galleryProvider: this,
        );
      }
    } catch (e) {
      developer.log('Auto cloud sync on completion skipped: $e', name: 'GalleryProvider');
    }
  }

  void setCategory(String category) {
    _selectedCategory = category;
    AnalyticsService().logGalleryFilterApplied(filterType: 'category', value: category);
    notifyListeners();
  }

  /// Premium pieces a rewarded ad unlocked for this app session only.
  final Set<String> _sessionUnlockedIds = {};

  /// Premium pieces permanently unlocked by spending diamonds. Persisted, so
  /// the unlock survives restarts (the user paid currency for it).
  static const String _diamondUnlockedPrefKey = 'diamond_unlocked_ids';
  Set<String> _diamondUnlockedIds = {};

  void unlockForSession(String id) {
    _sessionUnlockedIds.add(id);
    AnalyticsService().logArtworkUnlocked(artId: id, unlockType: 'rewarded_ad');
    notifyListeners();
  }

  /// Permanently unlocks [id] after a diamond purchase.
  void unlockWithDiamonds(String id, {int cost = 0}) {
    _diamondUnlockedIds.add(id);
    _storageService.addToStringSet(_diamondUnlockedPrefKey, id);
    AnalyticsService().logArtworkUnlocked(
      artId: id,
      unlockType: 'diamond',
      diamondCost: cost > 0 ? cost : null,
    );
    notifyListeners();
  }

  /// Reloads cloud-backed state (unlocked pieces, completed artworks, and favorites)
  /// from local storage into memory after a cloud sync.
  void reloadCloudState() {
    _diamondUnlockedIds = _storageService.getStringSet(_diamondUnlockedPrefKey);
    _completedIds = _storageService.getStringSet(AppConstants.completedIdsPrefKey);
    _favoriteIds = _storageService.getStringSet('favorite_ids');
    notifyListeners();
  }

  /// Reloads diamond-unlocked artworks from local storage (e.g. after cloud sync).
  void reloadUnlockedPieces() {
    reloadCloudState();
  }

  bool isUnlocked(PixelArt art, bool isProUser) {
    if (!art.isPremium) {
      return true;
    }
    return isProUser ||
        _sessionUnlockedIds.contains(art.id) ||
        _diamondUnlockedIds.contains(art.id);
  }

  // ---------------------------------------------------------------------------
  // Smart "Up Next" Recommendation
  // ---------------------------------------------------------------------------

  /// Picks the best next artwork to recommend after completing [currentArt].
  /// Priority: 1) in-progress same-category, 2) fresh same-category,
  /// 3) similar difficulty (±30%), 4) any in-progress, 5) any unlocked incomplete.
  /// Returns null only when the entire catalog is completed.
  PixelArt? recommendNextArt(PixelArt currentArt, bool isProUser) {
    final candidates = _catalog.where((a) =>
        a.id != currentArt.id &&
        !isCompleted(a.id) &&
        isUnlocked(a, isProUser),
    ).toList();
    if (candidates.isEmpty) return null;

    final currentSize = currentArt.gridWidth * currentArt.gridHeight;

    // 1. In-progress artwork in the same category (resume momentum)
    final inProgressSameCategory = candidates.where((a) =>
        a.category == currentArt.category &&
        artProgressPercent(a) > 0 &&
        artProgressPercent(a) < 100,
    ).toList();
    if (inProgressSameCategory.isNotEmpty) {
      // Pick the one closest to completion
      inProgressSameCategory.sort((a, b) =>
          artProgressPercent(b).compareTo(artProgressPercent(a)));
      return inProgressSameCategory.first;
    }

    // 2. Fresh artwork in the same category
    final freshSameCategory = candidates.where((a) =>
        a.category == currentArt.category && artProgressPercent(a) == 0,
    ).toList();
    if (freshSameCategory.isNotEmpty) {
      // Pick one with similar difficulty (closest grid size)
      freshSameCategory.sort((a, b) {
        final sizeA = a.gridWidth * a.gridHeight;
        final sizeB = b.gridWidth * b.gridHeight;
        return (sizeA - currentSize).abs().compareTo((sizeB - currentSize).abs());
      });
      return freshSameCategory.first;
    }

    // 3. Similar difficulty from any category (±30% grid size)
    final similarDifficulty = candidates.where((a) {
      final size = a.gridWidth * a.gridHeight;
      return size >= currentSize * 0.7 && size <= currentSize * 1.3;
    }).toList();
    if (similarDifficulty.isNotEmpty) {
      // Prefer in-progress, then fresh
      final inProgress = similarDifficulty.where(
        (a) => artProgressPercent(a) > 0 && artProgressPercent(a) < 100,
      ).toList();
      if (inProgress.isNotEmpty) {
        inProgress.sort((a, b) =>
            artProgressPercent(b).compareTo(artProgressPercent(a)));
        return inProgress.first;
      }
      return similarDifficulty.first;
    }

    // 4. Any in-progress artwork (don't let users forget their work)
    final anyInProgress = candidates.where(
      (a) => artProgressPercent(a) > 0 && artProgressPercent(a) < 100,
    ).toList();
    if (anyInProgress.isNotEmpty) {
      anyInProgress.sort((a, b) =>
          artProgressTimestamp(b).compareTo(artProgressTimestamp(a)));
      return anyInProgress.first;
    }

    // 5. Fallback: first available candidate
    return candidates.first;
  }

  /// Human-readable difficulty label derived from fillable cell count.
  static String difficultyLabel(PixelArt art) {
    final cells = art.fillableCells;
    if (cells <= 200) return 'Easy';
    if (cells <= 600) return 'Medium';
    if (cells <= 1200) return 'Hard';
    return 'Expert';
  }

  /// Estimated coloring time in minutes, based on ~1.5 cells/second average
  /// fill rate from typical user sessions.
  static int estimatedMinutes(PixelArt art) {
    final cells = art.fillableCells;
    final minutes = (cells / 90).ceil(); // ~1.5 cells/sec = 90 cells/min
    return minutes.clamp(1, 999);
  }
}
