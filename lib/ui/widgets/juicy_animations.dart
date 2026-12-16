import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../motion.dart';
import '../theme/app_style.dart';

/// Diagonal light-sweep overlay that glides across a child widget once (or on
/// periodic repeat when [periodic] is true). Isolated in a [RepaintBoundary]
/// and [IgnorePointer] so it never blocks taps or dirties parent layers.
class SpecularSheen extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final bool periodic;
  final Duration period;

  const SpecularSheen({
    super.key,
    required this.child,
    this.enabled = true,
    this.periodic = false,
    this.period = const Duration(seconds: 5),
  });

  @override
  State<SpecularSheen> createState() => _SpecularSheenState();
}

class _SpecularSheenState extends State<SpecularSheen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.enabled) {
      _scheduleRun();
    }
  }

  void _scheduleRun() {
    if (!mounted || !widget.enabled) return;
    _controller.forward(from: 0).then((_) {
      if (!mounted || !widget.enabled || !widget.periodic) return;
      Future.delayed(widget.period, () {
        if (mounted && widget.enabled) _scheduleRun();
      });
    });
  }

  @override
  void didUpdateWidget(covariant SpecularSheen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) {
      _scheduleRun();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  if (_controller.isDismissed || _controller.isCompleted) {
                    return const SizedBox.shrink();
                  }
                  final t = Motion.standard.transform(_controller.value);
                  final slide = -1.5 + t * 3.0;
                  return ClipRect(
                    child: FractionalTranslation(
                      translation: Offset(slide, 0),
                      child: Transform.rotate(
                        angle: 0.35,
                        child: Container(
                          width: 48,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.white.withAlpha(0),
                                Colors.white.withAlpha(55),
                                Colors.white.withAlpha(0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Gentle idle anticipation loop (quick double-wiggle + tiny upward hop every
/// few seconds) to draw attention to unclaimed rewards like the Mystery Gift.
class IdleWiggleHop extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const IdleWiggleHop({
    super.key,
    required this.child,
    this.enabled = true,
  });

  @override
  State<IdleWiggleHop> createState() => _IdleWiggleHopState();
}

class _IdleWiggleHopState extends State<IdleWiggleHop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    if (widget.enabled) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant IdleWiggleHop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final v = _controller.value;
          // Active burst only in the first 22% (~800ms) of the 3.6s cycle.
          double angle = 0;
          double dy = 0;
          if (v < 0.22) {
            final p = v / 0.22;
            angle = math.sin(p * math.pi * 4) * 0.11 * (1 - p);
            dy = -math.sin(p * math.pi) * 5.0;
          }
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(
              angle: angle,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Subtle breathing scale pulse (e.g., for the active "Resume" badge).
class BreathingPulse extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final double maxScale;

  const BreathingPulse({
    super.key,
    required this.child,
    this.enabled = true,
    this.maxScale = 1.05,
  });

  @override
  State<BreathingPulse> createState() => _BreathingPulseState();
}

class _BreathingPulseState extends State<BreathingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (widget.enabled) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant BreathingPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final t = Curves.easeInOut.transform(_controller.value);
          final scale = 1.0 + (widget.maxScale - 1.0) * t;
          return Transform.scale(scale: scale, child: child);
        },
      ),
    );
  }
}

/// Plays a short radial sparkle burst around [child] whenever [active] flips
/// from false to true (e.g., when diamonds arrive at the header chip).
class RadialSparkleBurst extends StatefulWidget {
  final Widget child;
  final bool active;
  final Color color;

  const RadialSparkleBurst({
    super.key,
    required this.child,
    required this.active,
    this.color = AppStyle.gold,
  });

  @override
  State<RadialSparkleBurst> createState() => _RadialSparkleBurstState();
}

class _RadialSparkleBurstState extends State<RadialSparkleBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Motion.emphasis,
    );
  }

  @override
  void didUpdateWidget(covariant RadialSparkleBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  if (_controller.isDismissed || _controller.isCompleted) {
                    return const SizedBox.shrink();
                  }
                  return CustomPaint(
                    painter: _SparkleBurstPainter(
                      progress: Motion.standard.transform(_controller.value),
                      color: widget.color,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SparkleBurstPainter extends CustomPainter {
  final double progress;
  final Color color;

  _SparkleBurstPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const count = 6;
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.max(size.width, size.height) * 0.72;
    final alpha = ((1.0 - progress) * 230).round().clamp(0, 255);
    final paint = Paint()..color = color.withAlpha(alpha);
    final dotRadius = 3.2 * (1.0 - progress * 0.55);

    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + 0.3;
      final dist = maxRadius * (0.4 + 0.6 * progress);
      final pos = Offset(
        center.dx + math.cos(angle) * dist,
        center.dy + math.sin(angle) * dist,
      );
      canvas.drawCircle(pos, dotRadius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkleBurstPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Pixel-art themed 3x3 grid pull-to-refresh indicator for [CustomScrollView]
/// via [CupertinoSliverRefreshControl].
Widget buildPixelGridRefreshIndicator(
  BuildContext context,
  RefreshIndicatorMode refreshState,
  double pulledExtent,
  double refreshTriggerPullDistance,
  double refreshIndicatorExtent,
) {
  final pullFraction =
      (pulledExtent / refreshTriggerPullDistance).clamp(0.0, 1.0);
  final isRefreshing = refreshState == RefreshIndicatorMode.refresh ||
      refreshState == RefreshIndicatorMode.armed;

  return Center(
    child: Opacity(
      opacity: pullFraction,
      child: _PixelGridSpinner(
        progress: pullFraction,
        spinning: isRefreshing,
      ),
    ),
  );
}

class _PixelGridSpinner extends StatefulWidget {
  final double progress;
  final bool spinning;

  const _PixelGridSpinner({
    required this.progress,
    required this.spinning,
  });

  @override
  State<_PixelGridSpinner> createState() => _PixelGridSpinnerState();
}

class _PixelGridSpinnerState extends State<_PixelGridSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  // Spiral order for a 3x3 pixel grid.
  static const List<int> _spiralOrder = [0, 1, 2, 5, 8, 7, 6, 3, 4];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.spinning) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _PixelGridSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return SizedBox(
            width: 28,
            height: 28,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: 9,
              itemBuilder: (context, index) {
                final spiralRank = _spiralOrder.indexOf(index);
                final double cellScale;
                if (widget.spinning) {
                  final wave =
                      ((_controller.value * 9 - spiralRank) % 9) / 9.0;
                  cellScale = 0.55 + 0.45 * math.sin(wave * math.pi);
                } else {
                  final threshold = spiralRank / 9.0;
                  cellScale = widget.progress > threshold ? 1.0 : 0.0;
                }
                final color = AppStyle
                    .paletteColors[index % AppStyle.paletteColors.length];
                return Transform.scale(
                  scale: cellScale,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Play Store-style Material 3 multi-browse carousel using [CarouselView.weighted].
/// The leading card expands into a wide hero slot while trailing cards morph
/// smoothly from narrow peeking strips into medium and full cards, with snap
/// physics and subtle haptic feedback.
class JuicyCarousel extends StatefulWidget {
  final int itemCount;
  final double height;
  final List<int> flexWeights;
  final EdgeInsetsGeometry padding;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final ValueChanged<int>? onTap;
  final ValueChanged<int>? onPageChanged;

  const JuicyCarousel({
    super.key,
    required this.itemCount,
    required this.height,
    this.flexWeights = const [5, 3, 1],
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    required this.itemBuilder,
    this.onTap,
    this.onPageChanged,
  });

  @override
  State<JuicyCarousel> createState() => _JuicyCarouselState();
}

class _JuicyCarouselState extends State<JuicyCarousel> {
  late final CarouselController _controller;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = CarouselController();
    _controller.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_controller.hasClients || !_controller.position.hasContentDimensions) {
      return;
    }
    final maxScroll = _controller.position.maxScrollExtent;
    if (maxScroll <= 0 || widget.itemCount <= 1) return;
    final approxIndex = ((_controller.offset / maxScroll) *
            (widget.itemCount - 1))
        .round()
        .clamp(0, widget.itemCount - 1);
    if (approxIndex != _activeIndex) {
      _activeIndex = approxIndex;
      HapticFeedback.selectionClick();
      widget.onPageChanged?.call(approxIndex);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount == 0) return const SizedBox.shrink();

    // Ensure flexWeights never has more slots than available items so
    // CarouselView.weighted lays out cleanly even for short shelves.
    final effectiveWeights = widget.itemCount >= widget.flexWeights.length
        ? widget.flexWeights
        : widget.flexWeights.take(widget.itemCount).toList();

    return SizedBox(
      height: widget.height,
      child: Padding(
        padding: widget.padding,
        child: CarouselView.weighted(
          controller: _controller,
          flexWeights: effectiveWeights,
          itemSnapping: true,
          shrinkExtent: 36,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          elevation: 2,
          onTap: widget.onTap,
          children: List.generate(
            widget.itemCount,
            (index) => widget.itemBuilder(context, index),
          ),
        ),
      ),
    );
  }
}

/// Morphing pill indicator for [JuicyCarousel] (caps visible dots at 5).
class CarouselPageDots extends StatelessWidget {
  final int count;
  final int currentIndex;

  const CarouselPageDots({
    super.key,
    required this.count,
    required this.currentIndex,
  });

  @override
  Widget build(BuildContext context) {
    if (count <= 1) return const SizedBox.shrink();
    const maxDots = 5;
    final displayCount = count.clamp(1, maxDots);
    final activeDot = count <= maxDots
        ? currentIndex.clamp(0, displayCount - 1)
        : ((currentIndex / (count - 1)) * (displayCount - 1))
            .round()
            .clamp(0, displayCount - 1);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(displayCount, (i) {
        final active = i == activeDot;
        return AnimatedContainer(
          duration: Motion.base,
          curve: Motion.settle,
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          height: 5,
          width: active ? 16 : 5,
          decoration: BoxDecoration(
            color: active
                ? AppStyle.primary
                : Theme.of(context).dividerColor.withAlpha(70),
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }
}
