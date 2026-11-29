import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/flavor.dart';
import '../../data/services/local_storage_service.dart';
import '../../data/services/database_service.dart';
import '../../data/models/user_artwork.dart';
import '../../providers/app_settings_provider.dart';
import '../widgets/ad_banner.dart';
import '../motion.dart';
import '../responsive.dart';
import '../widgets/entrance.dart';
import '../widgets/pressable.dart';

import '../../l10n/app_localizations.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  List<UserArtwork> _artworks = [];
  bool _isLoading = true;

  /// Ids currently shrinking out after a confirmed delete.
  final Set<String> _deleting = {};

  /// Entrance stagger runs once per screen visit, not again after deletes.
  bool _entranceDone = false;
  Timer? _entranceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadArtworks();
    });
    // After the initial stagger has played, new builds render statically.
    _entranceTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() {
          _entranceDone = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    super.dispose();
  }

  String _artworkKey(UserArtwork art) {
    if (art.pixelArtId.trim().isNotEmpty) {
      return art.pixelArtId.trim();
    }
    if (art.name.trim().isNotEmpty) {
      return art.name.trim();
    }
    if (art.filePath.trim().isNotEmpty) {
      return art.filePath.trim();
    }
    return art.id;
  }

  Future<void> _loadArtworks() async {
    if (!mounted) return;
    final db = context.read<DatabaseService>();
    final storage = context.read<LocalStorageService>();
    final saved = await db.getSavedArtworks();
    // Backing out during the DB query would setState on a disposed screen.
    if (!mounted) return;

    final allArtworks = saved.map((m) => UserArtwork.fromJson(m)).toList();

    // Sort to prioritize higher completion and newer artworks
    allArtworks.sort((a, b) {
      final compCmp = b.completionPercent.compareTo(a.completionPercent);
      if (compCmp != 0) return compCmp;
      return b.dateCreated.compareTo(a.dateCreated);
    });

    final uniqueList = <UserArtwork>[];
    final seenKeys = <String>{};
    final duplicatesToDelete = <UserArtwork>[];

    for (final art in allArtworks) {
      final key = _artworkKey(art);
      if (seenKeys.add(key)) {
        uniqueList.add(art);
      } else {
        duplicatesToDelete.add(art);
      }
    }

    // Sort the unique list to display newest first
    uniqueList.sort((a, b) => b.dateCreated.compareTo(a.dateCreated));

    setState(() {
      _artworks = uniqueList;
      _isLoading = false;
    });

    // Clean up duplicate entries from database and storage in background
    if (duplicatesToDelete.isNotEmpty) {
      final keptFilePaths = uniqueList.map((a) => a.filePath).toSet();
      for (final dup in duplicatesToDelete) {
        try {
          await db.deleteArtwork(dup.id);
          if (dup.filePath.isNotEmpty && !keptFilePaths.contains(dup.filePath)) {
            final fileName = dup.filePath.split('/').last;
            await storage.deleteFile(fileName);
          }
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      // Same free-user banner slot as the home screen; AdBanner reserves zero
      // height until an ad actually loads, so there is no layout shift.
      bottomNavigationBar: context.watch<AppSettingsProvider>().shouldRemoveAds
          ? null
          : const SafeArea(child: AdBanner()),
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)?.navGallery ?? 'My Works', style: const TextStyle(color: Colors.white)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF2D1B69), Color(0xFF6C5CE7)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : _artworks.isEmpty
              ? _buildEmptyState()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                  child: GridView.builder(
                    gridDelegate:
                        SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: Responsive.catalogColumns(
                            MediaQuery.sizeOf(context).width,
                          ),
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.75,
                        ),
                    itemCount: _artworks.length,
                    itemBuilder: (context, index) {
                      final artwork = _artworks[index];
                      final card = _DeletableCard(
                        key: ValueKey(artwork.id),
                        deleting: _deleting.contains(artwork.id),
                        child: _ArtworkCard(
                          artwork: artwork,
                          onDelete: () => _deleteArtwork(artwork),
                          onShare: () => _shareArtwork(artwork),
                        ),
                      );
                      if (_entranceDone) return card;
                      return StaggeredEntrance(slot: index, child: card);
                    },
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF6C5CE7), Color(0xFFA29BFE)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF6C5CE7).withAlpha(100),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.palette_rounded,
                size: 44,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              l10n?.emptyGalleryTitle ?? 'Your Canvas is Empty',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n?.emptyGalleryMessage ??
                  'Color artworks from the catalog to build your personal gallery collection!',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withAlpha(180),
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.brush_rounded, size: 18),
              label: Text(
                l10n?.startFirstArtwork ?? 'Start Your First Artwork 🎨',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF6C5CE7),
                elevation: 4,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteArtwork(UserArtwork artwork) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n?.deleteArtwork ?? 'Delete Artwork'),
        content: Text(l10n?.deleteArtworkConfirm ?? 'Are you sure you want to delete this?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(l10n?.delete ?? 'Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      // Shrink the tile out before the grid reflows.
      setState(() {
        _entranceDone = true;
        _deleting.add(artwork.id);
      });
      await Future.delayed(Motion.fast);
      if (!mounted) return;
      final storage = context.read<LocalStorageService>();
      final db = context.read<DatabaseService>();
      final fileName = artwork.filePath.split('/').last;
      await storage.deleteFile(fileName);
      await db.deleteArtwork(artwork.id);
      if (artwork.pixelArtId.trim().isNotEmpty) {
        await db.deleteArtworksByPixelArtId(artwork.pixelArtId.trim());
      }
      if (!mounted) return;
      _deleting.remove(artwork.id);
      _loadArtworks();
    }
  }

  Future<void> _shareArtwork(UserArtwork artwork) async {
    try {
      final file = File(artwork.filePath);
      if (await file.exists()) {
        final flavor = FlavorConfig.current;
        final shareUrl = artwork.pixelArtId.isNotEmpty
            ? flavor.artworkShareUrl(artwork.pixelArtId)
            : flavor.appShareUrl;
        await Share.shareXFiles([
          XFile(artwork.filePath),
        ], text: '🎨 Check out my artwork created with ${flavor.appName}!\nPaint it here: $shareUrl');
      }
    } catch (_) {
      // Share sheet unavailable — nothing actionable for the user.
    }
  }
}

class _ArtworkCard extends StatelessWidget {
  final UserArtwork artwork;
  final VoidCallback onDelete;
  final VoidCallback onShare;

  const _ArtworkCard({
    required this.artwork,
    required this.onDelete,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withAlpha(15),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Image.file(
              File(artwork.filePath),
              fit: BoxFit.contain,
              // Fade the decoded image in instead of popping.
              frameBuilder: (context, child, frame, syncLoaded) {
                if (syncLoaded) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: Motion.base,
                  curve: Motion.standard,
                  child: child,
                );
              },
              errorBuilder: (_, _, _) => Container(
                color: Colors.white.withAlpha(10),
                child: const Icon(
                  Icons.broken_image,
                  color: Colors.white38,
                  size: 40,
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.white.withAlpha(15), Colors.white.withAlpha(5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  artwork.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDate(artwork.dateCreated),
                  style: TextStyle(
                    color: Colors.white.withAlpha(120),
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _SmallIconButton(icon: Icons.share, onTap: onShare),
                    const SizedBox(width: 4),
                    _SmallIconButton(
                      icon: Icons.delete,
                      onTap: onDelete,
                      color: const Color(0xFFFF6B6B),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    final months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}

class _SmallIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;

  const _SmallIconButton({required this.icon, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.85,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 16, color: color ?? Colors.white70),
      ),
    );
  }
}

/// Shrinks and fades its child out when [deleting] flips true.
class _DeletableCard extends StatelessWidget {
  final bool deleting;
  final Widget child;

  const _DeletableCard({super.key, required this.deleting, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: deleting ? 0.7 : 1.0,
      duration: Motion.fast,
      curve: Curves.easeInCubic,
      child: AnimatedOpacity(
        opacity: deleting ? 0 : 1,
        duration: Motion.fast,
        child: child,
      ),
    );
  }
}
