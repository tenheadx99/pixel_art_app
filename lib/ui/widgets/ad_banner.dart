import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../config/app_config.dart';
import '../../data/services/ad_service.dart';
import '../../data/services/remote_config_service.dart';
import '../responsive.dart';

/// Self-contained banner: owns its BannerAd instance (so multiple screens can
/// show banners simultaneously), reserves space only after the ad actually
/// loads, and retries on no-fill with backoff.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  int _retries = 0;
  AnchoredAdaptiveBannerAdSize? _adSize;
  int? _lastBannerWidth;

  @override
  void initState() {
    super.initState();
    RemoteConfigService().addAdsListener(_onAdsConfigChanged);
    AdService().addInitListener(_onAdsConfigChanged);
  }

  void _onAdsConfigChanged() {
    if (!mounted) return;
    final shouldShow = !AppConfig.disableAds &&
        !AppConfig.disableBannerAds &&
        AppConfig.showAds;

    if (!shouldShow) {
      if (_ad != null || _loaded) {
        setState(() {
          _ad?.dispose();
          _ad = null;
          _loaded = false;
        });
      }
    } else {
      final currentAdUnitId = RemoteConfigService().bannerAdUnitId;
      if (currentAdUnitId.isEmpty) {
        if (_ad != null) {
          _ad?.dispose();
          _ad = null;
          setState(() => _loaded = false);
        }
        return;
      }
      if (_ad == null) {
        _retries = 0;
        if (_adSize == null) {
          _loadAdaptiveAdSize();
        } else {
          _load();
        }
      } else if (_ad != null && _ad!.adUnitId != currentAdUnitId) {
        _retries = 0;
        _ad?.dispose();
        _ad = null;
        setState(() => _loaded = false);
        _load();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = Responsive.bannerAdWidth(MediaQuery.sizeOf(context).width);
    if (_adSize == null) {
      _loadAdaptiveAdSize(width);
    } else if (_lastBannerWidth != null &&
        (width - _lastBannerWidth!).abs() >= 48) {
      _ad?.dispose();
      _ad = null;
      _loaded = false;
      _adSize = null;
      _retries = 0;
      _loadAdaptiveAdSize(width);
    }
  }

  Future<void> _loadAdaptiveAdSize([int? targetWidth]) async {
    if (AppConfig.disableAds ||
        AppConfig.disableBannerAds ||
        !AppConfig.showAds) {
      return;
    }
    final width =
        targetWidth ?? Responsive.bannerAdWidth(MediaQuery.sizeOf(context).width);
    _lastBannerWidth = width;
    final size = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
    if (size == null || !mounted || _lastBannerWidth != width) return;
    setState(() {
      _adSize = size;
    });
    _load();
  }

  void _load() {
    if (!AdService().isInitialized) return;
    final size = _adSize;
    if (size == null) return;
    final adUnitId = RemoteConfigService().bannerAdUnitId;
    if (adUnitId.isEmpty) return;
    final banner = BannerAd(
      adUnitId: adUnitId,
      size: size,
      // Collapsible-bottom variant lifts banner eCPM where supported; plain
      // banner request when the RC flag is off.
      request: RemoteConfigService().bannerCollapsibleEnabled
          ? const AdRequest(extras: {'collapsible': 'bottom'})
          : const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          Future.microtask(() {
            try {
              ad.dispose();
            } catch (_) {}
          });
          _ad = null;
          if (_retries < 2) {
            _retries++;
            Future.delayed(Duration(seconds: 20 * _retries), () {
              if (mounted) _load();
            });
          }
        },
      ),
    );
    _ad = banner;
    banner.load();
  }

  @override
  void dispose() {
    RemoteConfigService().removeAdsListener(_onAdsConfigChanged);
    AdService().removeInitListener(_onAdsConfigChanged);
    final ad = _ad;
    if (ad != null) {
      _ad = null;
      Future.microtask(() {
        try {
          ad.dispose();
        } catch (_) {}
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    final size = _adSize;
    if (!_loaded || ad == null || size == null) return const SizedBox.shrink();
    return SizedBox(
      width: size.width.toDouble(),
      height: size.height.toDouble(),
      child: RepaintBoundary(
        child: AdWidget(ad: ad),
      ),
    );
  }
}
