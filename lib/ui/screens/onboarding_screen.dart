import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/flavor.dart';
import '../../data/services/local_storage_service.dart';
import '../motion.dart';
import '../theme/app_style.dart';
import '../widgets/pressable.dart';
import '../widgets/transitions.dart';
import 'home_screen.dart';

/// Minimal, interactive onboarding flow shown after launch on first run
/// (or re-opened anytime from Settings as a game guide).
class OnboardingScreen extends StatefulWidget {
  /// When true, navigating away pops the screen instead of pushing [HomeScreen].
  final bool isReplay;

  /// Optional callback invoked when the user finishes or skips onboarding.
  final VoidCallback? onFinished;

  const OnboardingScreen({
    super.key,
    this.isReplay = false,
    this.onFinished,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  static const int _totalPages = 4;

  static const List<Color> _slideAccents = [
    Color(0xFFFF3366),
    Color(0xFF00B8D4),
    Color(0xFFFF9F1A),
    Color(0xFF2ED573),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _finishOnboarding() {
    try {
      context.read<LocalStorageService>().setBool('has_seen_onboarding', true);
    } catch (_) {}

    if (widget.onFinished != null) {
      widget.onFinished!();
      return;
    }

    if (widget.isReplay) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        fadeThroughRoute(const HomeScreen(), name: 'home'),
      );
    }
  }

  void _goToPage(int page) {
    HapticFeedback.selectionClick();
    _pageController.animateToPage(
      page,
      duration: Motion.emphasis,
      curve: Motion.standard,
    );
  }

  void _nextPage() {
    HapticFeedback.lightImpact();
    if (_currentPage < _totalPages - 1) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: Motion.emphasis,
        curve: Motion.standard,
      );
    } else {
      _finishOnboarding();
    }
  }

  void _prevPage() {
    HapticFeedback.lightImpact();
    if (_currentPage > 0) {
      _pageController.animateToPage(
        _currentPage - 1,
        duration: const Duration(milliseconds: 340),
        curve: Motion.standard,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = FlavorConfig.current;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = flavor.primary;
    final secondaryColor = flavor.secondary;
    final accentColor = _slideAccents[_currentPage % _slideAccents.length];

    return Scaffold(
      backgroundColor: isDark ? AppStyle.darkBg : const Color(0xFFFAFAFC),
      body: Stack(
        children: [
          // Soft, airy ambient tint that shifts gently per slide
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.35),
                  radius: 1.15,
                  colors: [
                    accentColor.withAlpha(isDark ? 30 : 18),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    _buildTopBar(isDark, accentColor),
                    Expanded(
                      child: PageView(
                        controller: _pageController,
                        physics: const BouncingScrollPhysics(),
                        onPageChanged: (page) =>
                            setState(() => _currentPage = page),
                        children: [
                          _HowToPlaySlide(
                            accentColor: _slideAccents[0],
                            isDark: isDark,
                          ),
                          _ZoomPanSlide(
                            accentColor: _slideAccents[1],
                            isDark: isDark,
                          ),
                          _BoostersSlide(
                            accentColor: _slideAccents[2],
                            isDark: isDark,
                          ),
                          _ReplayAndFeaturesSlide(
                            accentColor: _slideAccents[3],
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                    _buildBottomControls(
                      isDark,
                      primaryColor,
                      secondaryColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(bool isDark, Color accentColor) {
    final showSkip = widget.isReplay || _currentPage < _totalPages - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 16, 4),
      child: SizedBox(
        height: 36,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: Motion.base,
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  widget.isReplay ? 'Game Guide' : FlavorConfig.current.appName,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ],
            ),
            AnimatedOpacity(
              opacity: showSkip ? 1.0 : 0.0,
              duration: Motion.fast,
              child: IgnorePointer(
                ignoring: !showSkip,
                child: PressableScale(
                  onTap: _finishOnboarding,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.isReplay) ...[
                          Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          widget.isReplay ? 'Close' : 'Skip',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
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

  Widget _buildBottomControls(
    bool isDark,
    Color primaryColor,
    Color secondaryColor,
  ) {
    final isLastPage = _currentPage == _totalPages - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Minimal pill dots indicator
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_totalPages, (index) {
              final isSelected = index == _currentPage;
              return GestureDetector(
                onTap: () => _goToPage(index),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: AnimatedContainer(
                    duration: Motion.base,
                    curve: Motion.standard,
                    height: 6,
                    width: isSelected ? 22 : 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: isSelected
                          ? primaryColor
                          : (isDark ? Colors.white24 : Colors.black12),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),

          // Back + Primary CTA
          Row(
            children: [
              AnimatedOpacity(
                opacity: _currentPage > 0 ? 1.0 : 0.0,
                duration: Motion.fast,
                child: IgnorePointer(
                  ignoring: _currentPage == 0,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: PressableScale(
                      onTap: _prevPage,
                      child: Container(
                        height: 52,
                        width: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDark
                              ? Colors.white.withAlpha(12)
                              : Colors.black.withAlpha(6),
                        ),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: isDark ? Colors.white70 : Colors.black87,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PressableScale(
                  key: const ValueKey('main_action_btn'),
                  onTap: _nextPage,
                  child: Container(
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: LinearGradient(
                        colors: [primaryColor, secondaryColor],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: primaryColor.withAlpha(isDark ? 70 : 50),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: Motion.fast,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: child,
                        ),
                        child: isLastPage
                            ? Text(
                                widget.isReplay
                                    ? 'Back to Game'
                                    : 'Start Coloring!',
                                key: const ValueKey('start_btn'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              )
                            : const Row(
                                key: ValueKey('next_btn'),
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'Next',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared Minimal Slide Layout
// ---------------------------------------------------------------------------
class _OnboardingSlideLayout extends StatelessWidget {
  final String badge;
  final Color badgeColor;
  final String title;
  final String subtitle;
  final Widget child;
  final bool isDark;

  const _OnboardingSlideLayout({
    required this.badge,
    required this.badgeColor,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 8),
                  child,
                  const SizedBox(height: 28),
                  Text(
                    badge,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: badgeColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.15,
                      color: isDark ? Colors.white : const Color(0xFF14142B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        fontWeight: FontWeight.w400,
                        color: isDark
                            ? Colors.white60
                            : const Color(0xFF14142B).withAlpha(150),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

BoxDecoration _minimalCardDecoration(bool isDark) {
  return BoxDecoration(
    color: isDark ? const Color(0xFF1C1C2A) : Colors.white,
    borderRadius: BorderRadius.circular(28),
    border: Border.all(
      color: isDark
          ? Colors.white.withAlpha(16)
          : Colors.black.withAlpha(10),
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withAlpha(isDark ? 55 : 14),
        blurRadius: 28,
        offset: const Offset(0, 12),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// SLIDE 1: Tap & Drag to Color (Interactive 5x5 Pixel Heart)
// ---------------------------------------------------------------------------
class _HowToPlaySlide extends StatefulWidget {
  final Color accentColor;
  final bool isDark;

  const _HowToPlaySlide({
    required this.accentColor,
    required this.isDark,
  });

  @override
  State<_HowToPlaySlide> createState() => _HowToPlaySlideState();
}

class _HowToPlaySlideState extends State<_HowToPlaySlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  final GlobalKey _gridKey = GlobalKey();

  int _selectedColor = 1;
  final Set<int> _userFilled = <int>{};
  bool _userInteracted = false;
  DateTime _lastTouch = DateTime.now();

  static const List<int> _heartGrid = [
    0, 1, 0, 1, 0,
    1, 2, 1, 2, 1,
    1, 2, 2, 2, 1,
    0, 1, 2, 1, 0,
    0, 0, 1, 0, 0,
  ];

  static const Color _color1 = Color(0xFFFF3366);
  static const Color _color2 = Color(0xFFFF7597);

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    )..repeat();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _paintAt(int index) {
    final cellNum = _heartGrid[index];
    if (cellNum == 0) return;

    setState(() {
      _userInteracted = true;
      _lastTouch = DateTime.now();
      if (cellNum == _selectedColor && !_userFilled.contains(index)) {
        _userFilled.add(index);
        HapticFeedback.lightImpact();
      } else {
        HapticFeedback.selectionClick();
      }
    });
  }

  void _handleDrag(Offset globalPosition) {
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(globalPosition);
    final size = box.size;
    if (local.dx < 0 ||
        local.dx >= size.width ||
        local.dy < 0 ||
        local.dy >= size.height) {
      return;
    }
    final col = (local.dx / (size.width / 5)).floor().clamp(0, 4);
    final row = (local.dy / (size.height / 5)).floor().clamp(0, 4);
    final index = row * 5 + col;
    if (_heartGrid[index] == _selectedColor && !_userFilled.contains(index)) {
      _paintAt(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingSlideLayout(
      badge: 'STEP 1 · THE BASICS',
      badgeColor: widget.accentColor,
      title: 'Tap & Drag to Color',
      subtitle:
          'Pick a numbered shade below and tap or glide across matching cells to bring pixels to life.',
      isDark: widget.isDark,
      child: AnimatedBuilder(
        animation: _animController,
        builder: (context, _) {
          final isAuto = !_userInteracted ||
              DateTime.now().difference(_lastTouch).inSeconds > 7;
          final t = _animController.value;
          final activeNum = isAuto ? 1 : _selectedColor;

          // Auto-reveal sequence of #1 cells during idle preview
          const autoOrder = [1, 3, 5, 7, 9, 10, 14, 16, 18, 22];

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 232,
                height: 232,
                padding: const EdgeInsets.all(20),
                decoration: _minimalCardDecoration(widget.isDark),
                child: GestureDetector(
                  onPanStart: (d) => _handleDrag(d.globalPosition),
                  onPanUpdate: (d) => _handleDrag(d.globalPosition),
                  child: GridView.builder(
                    key: _gridKey,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 5,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                    ),
                    itemCount: 25,
                    itemBuilder: (context, index) {
                      final num = _heartGrid[index];
                      if (num == 0) return const SizedBox.shrink();

                      bool isFilled;
                      if (isAuto) {
                        final orderIdx = autoOrder.indexOf(index);
                        if (orderIdx != -1) {
                          isFilled = t > 0.12 + (orderIdx * 0.065);
                        } else {
                          isFilled = t > 0.80;
                        }
                      } else {
                        isFilled = _userFilled.contains(index);
                      }

                      final fillColor = num == 1 ? _color1 : _color2;
                      final isHighlighted = num == activeNum && !isFilled;

                      return GestureDetector(
                        onTap: () => _paintAt(index),
                        child: AnimatedContainer(
                          duration: Motion.fast,
                          curve: Motion.standard,
                          decoration: BoxDecoration(
                            color: isFilled
                                ? fillColor
                                : (isHighlighted
                                    ? fillColor.withAlpha(widget.isDark ? 36 : 22)
                                    : (widget.isDark
                                        ? Colors.white.withAlpha(10)
                                        : Colors.black.withAlpha(8))),
                            borderRadius: BorderRadius.circular(8),
                            border: isHighlighted && !isFilled
                                ? Border.all(
                                    color: fillColor.withAlpha(140),
                                    width: 1.5,
                                  )
                                : null,
                          ),
                          child: Center(
                            child: isFilled
                                ? null
                                : Text(
                                    '$num',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isHighlighted
                                          ? fillColor
                                          : (widget.isDark
                                              ? Colors.white38
                                              : Colors.black38),
                                    ),
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Minimal 2-swatch selector
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MinimalSwatch(
                    number: 1,
                    color: _color1,
                    selected: activeNum == 1,
                    isDark: widget.isDark,
                    onTap: () => setState(() {
                      _selectedColor = 1;
                      _userInteracted = true;
                      _lastTouch = DateTime.now();
                    }),
                  ),
                  const SizedBox(width: 12),
                  _MinimalSwatch(
                    number: 2,
                    color: _color2,
                    selected: activeNum == 2,
                    isDark: widget.isDark,
                    onTap: () => setState(() {
                      _selectedColor = 2;
                      _userInteracted = true;
                      _lastTouch = DateTime.now();
                    }),
                  ),
                  if (!isAuto && _userFilled.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    PressableScale(
                      onTap: () => setState(() {
                        _userFilled.clear();
                        _userInteracted = false;
                      }),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.isDark
                              ? Colors.white.withAlpha(14)
                              : Colors.black.withAlpha(8),
                        ),
                        child: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: widget.isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MinimalSwatch extends StatelessWidget {
  final int number;
  final Color color;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _MinimalSwatch({
    required this.number,
    required this.color,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: selected
                ? (isDark ? Colors.white : const Color(0xFF14142B))
                : Colors.transparent,
            width: 2.5,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withAlpha(80),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            '$number',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 2: Pinch to Zoom & Pan
// ---------------------------------------------------------------------------
class _ZoomPanSlide extends StatefulWidget {
  final Color accentColor;
  final bool isDark;

  const _ZoomPanSlide({
    required this.accentColor,
    required this.isDark,
  });

  @override
  State<_ZoomPanSlide> createState() => _ZoomPanSlideState();
}

class _ZoomPanSlideState extends State<_ZoomPanSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double? _manualZoom;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_manualZoom == null) {
        _manualZoom = 2.1;
      } else if (_manualZoom! > 1.5) {
        _manualZoom = 1.0;
      } else {
        _manualZoom = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingSlideLayout(
      badge: 'STEP 2 · PRECISION',
      badgeColor: widget.accentColor,
      title: 'Pinch to Zoom & Pan',
      subtitle:
          'Zoom in effortlessly to reveal tiny pixel numbers, or zoom out to admire the whole artwork.',
      isDark: widget.isDark,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          double scale = 1.0;
          double panX = 0.0;
          double panY = 0.0;
          double pinchSpread = 16.0;

          if (_manualZoom != null) {
            scale = _manualZoom!;
            pinchSpread = scale > 1.5 ? 42.0 : 16.0;
          } else {
            if (t < 0.40) {
              final p = Curves.easeInOutCubic.transform(t / 0.40);
              scale = 1.0 + 1.15 * p;
              pinchSpread = 16.0 + 28.0 * p;
            } else if (t < 0.72) {
              final p = Curves.easeInOut.transform((t - 0.40) / 0.32);
              scale = 2.15;
              panX = -18 * math.sin(p * math.pi);
              panY = -10 * math.sin(p * math.pi);
              pinchSpread = 44.0;
            } else if (t < 0.94) {
              final p = Curves.easeInOutCubic.transform((t - 0.72) / 0.22);
              scale = 2.15 - 1.15 * p;
              pinchSpread = 44.0 - 28.0 * p;
            }
          }

          final showNumbers = scale > 1.35;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: _toggleZoom,
                child: Container(
                  width: 232,
                  height: 232,
                  clipBehavior: Clip.antiAlias,
                  decoration: _minimalCardDecoration(widget.isDark),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.translate(
                        offset: Offset(panX, panY),
                        child: Transform.scale(
                          scale: scale,
                          child: SizedBox(
                            width: 148,
                            height: 148,
                            child: GridView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 6,
                                crossAxisSpacing: 3,
                                mainAxisSpacing: 3,
                              ),
                              itemCount: 36,
                              itemBuilder: (context, i) {
                                final palette = [
                                  const Color(0xFF00B8D4),
                                  const Color(0xFF81ECEC),
                                  const Color(0xFF6C5CE7),
                                ];
                                final num = (i % 3) + 1;
                                final filled = i % 5 == 0 || i % 7 == 0;
                                return Container(
                                  decoration: BoxDecoration(
                                    color: filled
                                        ? palette[num - 1]
                                        : (widget.isDark
                                            ? Colors.white.withAlpha(12)
                                            : Colors.black.withAlpha(8)),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: showNumbers && !filled
                                      ? Center(
                                          child: Text(
                                            '$num',
                                            style: TextStyle(
                                              fontSize: 7.5,
                                              fontWeight: FontWeight.w700,
                                              color: widget.isDark
                                                  ? Colors.white54
                                                  : Colors.black45,
                                            ),
                                          ),
                                        )
                                      : null,
                                );
                              },
                            ),
                          ),
                        ),
                      ),

                      // Minimal two-finger pinch indicator rings
                      if (_manualZoom == null) ...[
                        Transform.translate(
                          offset: Offset(-pinchSpread, -pinchSpread * 0.6),
                          child: _PinchRing(color: widget.accentColor),
                        ),
                        Transform.translate(
                          offset: Offset(pinchSpread, pinchSpread * 0.6),
                          child: _PinchRing(color: widget.accentColor),
                        ),
                      ],

                      // Subtle zoom readout
                      Positioned(
                        bottom: 12,
                        right: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: widget.isDark
                                ? Colors.black.withAlpha(130)
                                : Colors.white.withAlpha(220),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: widget.isDark
                                  ? Colors.white12
                                  : Colors.black.withAlpha(12),
                            ),
                          ),
                          child: Text(
                            '${scale.toStringAsFixed(1)}×',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: widget.accentColor,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Tap preview to toggle zoom',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: widget.isDark ? Colors.white38 : Colors.black38,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PinchRing extends StatelessWidget {
  final Color color;

  const _PinchRing({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withAlpha(28),
        border: Border.all(color: color.withAlpha(170), width: 1.5),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 3: Color Bomb & Boosters
// ---------------------------------------------------------------------------
class _BoostersSlide extends StatefulWidget {
  final Color accentColor;
  final bool isDark;

  const _BoostersSlide({
    required this.accentColor,
    required this.isDark,
  });

  @override
  State<_BoostersSlide> createState() => _BoostersSlideState();
}

class _BoostersSlideState extends State<_BoostersSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _selectedBooster = 0; // 0 = Bomb, 1 = Bucket, 2 = 3x3 Brush

  static const _boosters = [
    (label: 'Bomb', icon: Icons.flare_rounded, color: Color(0xFFFF9F1A)),
    (label: 'Bucket', icon: Icons.format_color_fill_rounded, color: Color(0xFF3B82F6)),
    (label: '3×3', icon: Icons.grid_view_rounded, color: Color(0xFFEC4899)),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectBooster(int index) {
    HapticFeedback.lightImpact();
    setState(() => _selectedBooster = index);
    _controller.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingSlideLayout(
      badge: 'STEP 3 · POWER-UPS',
      badgeColor: widget.accentColor,
      title: 'Color Bomb & Boosters',
      subtitle:
          'Blast large areas with the Color Bomb, flood matching numbers with the Bucket, or sweep with the 3×3 Brush.',
      isDark: widget.isDark,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final active = _boosters[_selectedBooster];
          final progress = ((t - 0.25) / 0.55).clamp(0.0, 1.0);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 232,
                height: 232,
                padding: const EdgeInsets.all(20),
                decoration: _minimalCardDecoration(widget.isDark),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        crossAxisSpacing: 6,
                        mainAxisSpacing: 6,
                      ),
                      itemCount: 25,
                      itemBuilder: (context, i) {
                        final row = i ~/ 5;
                        final col = i % 5;
                        final dist = (row - 2).abs() + (col - 2).abs();

                        bool isFilled = false;
                        if (_selectedBooster == 0) {
                          // Radial bomb blast from center
                          isFilled = progress > (dist * 0.22);
                        } else if (_selectedBooster == 1) {
                          // Bucket flood matching pattern
                          final isMatch = (row + col) % 2 == 0;
                          isFilled = isMatch && progress > ((row + col) * 0.09);
                        } else {
                          // 3x3 center block
                          final inBlock =
                              row >= 1 && row <= 3 && col >= 1 && col <= 3;
                          isFilled = inBlock && progress > 0.15;
                        }

                        return AnimatedContainer(
                          duration: Motion.fast,
                          decoration: BoxDecoration(
                            color: isFilled
                                ? active.color
                                : (widget.isDark
                                    ? Colors.white.withAlpha(10)
                                    : Colors.black.withAlpha(8)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        );
                      },
                    ),

                    // Subtle expanding ring on blast
                    if (progress > 0.05 && progress < 0.9)
                      IgnorePointer(
                        child: Transform.scale(
                          scale: 0.4 + progress * 1.4,
                          child: Container(
                            width: 110,
                            height: 110,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: active.color.withAlpha(
                                  ((1.0 - progress) * 160).toInt(),
                                ),
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Minimal booster selector pills
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(_boosters.length, (i) {
                  final item = _boosters[i];
                  final isSelected = i == _selectedBooster;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: PressableScale(
                      onTap: () => _selectBooster(i),
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? item.color.withAlpha(widget.isDark ? 45 : 25)
                              : (widget.isDark
                                  ? Colors.white.withAlpha(10)
                                  : Colors.black.withAlpha(6)),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isSelected
                                ? item.color.withAlpha(140)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.icon,
                              size: 14,
                              color: isSelected
                                  ? item.color
                                  : (widget.isDark
                                      ? Colors.white54
                                      : Colors.black54),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? item.color
                                    : (widget.isDark
                                        ? Colors.white60
                                        : Colors.black54),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 4: Time-Lapse & Daily Art
// ---------------------------------------------------------------------------
class _ReplayAndFeaturesSlide extends StatefulWidget {
  final Color accentColor;
  final bool isDark;

  const _ReplayAndFeaturesSlide({
    required this.accentColor,
    required this.isDark,
  });

  @override
  State<_ReplayAndFeaturesSlide> createState() =>
      _ReplayAndFeaturesSlideState();
}

class _ReplayAndFeaturesSlideState extends State<_ReplayAndFeaturesSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isPlaying = true;

  // 5x5 vibrant pixel gem mosaic for time-lapse preview
  static const List<Color> _mosaicColors = [
    Color(0xFF00D2D3), Color(0xFF48DBFB), Color(0xFF0ABDE3), Color(0xFF48DBFB), Color(0xFF00D2D3),
    Color(0xFF54A0FF), Color(0xFF5F27CD), Color(0xFF00D2D3), Color(0xFF5F27CD), Color(0xFF54A0FF),
    Color(0xFF2ED573), Color(0xFF1DD1A1), Color(0xFFFFFFFF), Color(0xFF1DD1A1), Color(0xFF2ED573),
    Color(0xFF54A0FF), Color(0xFF5F27CD), Color(0xFF00D2D3), Color(0xFF5F27CD), Color(0xFF54A0FF),
    Color(0xFF00D2D3), Color(0xFF48DBFB), Color(0xFF0ABDE3), Color(0xFF48DBFB), Color(0xFF00D2D3),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _togglePlay() {
    HapticFeedback.selectionClick();
    setState(() {
      _isPlaying = !_isPlaying;
      if (_isPlaying) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingSlideLayout(
      badge: 'STEP 4 · MASTERPIECES',
      badgeColor: widget.accentColor,
      title: 'Time-Lapse & Daily Art',
      subtitle:
          'Watch your artwork come alive in time-lapse replays, enjoy daily puzzles, and turn photos into pixel art.',
      isDark: widget.isDark,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final progress = _controller.value;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 232,
                height: 232,
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
                decoration: _minimalCardDecoration(widget.isDark),
                child: Column(
                  children: [
                    Expanded(
                      child: GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          crossAxisSpacing: 5,
                          mainAxisSpacing: 5,
                        ),
                        itemCount: 25,
                        itemBuilder: (context, index) {
                          final threshold = index / 25.0;
                          final isRevealed = progress > threshold;
                          return AnimatedContainer(
                            duration: Motion.fast,
                            decoration: BoxDecoration(
                              color: isRevealed
                                  ? _mosaicColors[index]
                                  : (widget.isDark
                                      ? Colors.white.withAlpha(10)
                                      : Colors.black.withAlpha(8)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: _togglePlay,
                          behavior: HitTestBehavior.opaque,
                          child: Icon(
                            _isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 20,
                            color: widget.accentColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: widget.isDark
                                  ? Colors.white12
                                  : Colors.black12,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                widget.accentColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Quiet inline feature highlights
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _QuietFeatureTag(
                    icon: Icons.calendar_today_rounded,
                    label: 'Daily Art',
                    isDark: widget.isDark,
                  ),
                  const SizedBox(width: 14),
                  _QuietFeatureTag(
                    icon: Icons.photo_camera_rounded,
                    label: 'Photo Studio',
                    isDark: widget.isDark,
                  ),
                  const SizedBox(width: 14),
                  _QuietFeatureTag(
                    icon: Icons.share_rounded,
                    label: 'Share',
                    isDark: widget.isDark,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _QuietFeatureTag extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;

  const _QuietFeatureTag({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDark ? Colors.white54 : Colors.black54;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}
