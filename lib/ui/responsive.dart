import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;
import 'package:flutter/material.dart';

/// Window-size breakpoints and adaptive layout helpers for phones, foldables,
/// and tablets.
class Responsive {
  const Responsive._();

  static const double mediumBreakpoint = 600.0;
  static const double expandedBreakpoint = 840.0;
  static const double maxSheetWidth = 540.0;
  static const double maxContentWidth = 640.0;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < mediumBreakpoint;

  static bool isMedium(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width >= mediumBreakpoint && width < expandedBreakpoint;
  }

  static bool isExpanded(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expandedBreakpoint;

  /// True for tablets and unfolded book-style foldables.
  static bool isLargeScreen(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= mediumBreakpoint;

  /// Adaptive column count for pixel-art catalog and gallery grids.
  static int catalogColumns(double width) {
    if (width >= 1100) return 5;
    if (width >= expandedBreakpoint) return 4;
    if (width >= mediumBreakpoint) return 3;
    return 2;
  }

  /// Adaptive column count for profile career statistics tiles.
  static int statColumns(double width) => width >= mediumBreakpoint ? 4 : 2;

  /// Adaptive column count for profile achievement badges.
  static int badgeColumns(double width) {
    if (width >= expandedBreakpoint) return 5;
    if (width >= mediumBreakpoint) return 4;
    return 3;
  }

  /// Caps adaptive banner width so banners stay within AdMob's recommended
  /// maximum on wide tablets and unfolded foldables.
  static int bannerAdWidth(double screenWidth) =>
      screenWidth.truncate().clamp(320, 728);

  static double centeredListHorizontalPadding(
    BuildContext context, {
    double maxWidth = maxContentWidth,
    double minPadding = 16.0,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    return ((width - maxWidth) / 2).clamp(minPadding, double.infinity);
  }

  /// Constrains modal bottom sheets on tablets/foldables instead of stretching
  /// edge-to-edge across wide viewports.
  static Widget constrainSheet(Widget child, {double maxWidth = maxSheetWidth}) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }

  /// Returns the bounds of an active hinge or half-opened fold if present,
  /// or null on standard flat screens.
  static Rect? hingeBounds(BuildContext context) {
    final features = MediaQuery.maybeDisplayFeaturesOf(context);
    if (features == null || features.isEmpty) return null;
    for (final DisplayFeature feature in features) {
      if (feature.type == DisplayFeatureType.hinge ||
          (feature.type == DisplayFeatureType.fold &&
              feature.state == DisplayFeatureState.postureHalfOpened)) {
        return feature.bounds;
      }
    }
    return null;
  }
}
