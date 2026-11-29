import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../providers/coloring_provider.dart';
import '../theme/app_style.dart';

class NumberPalette extends StatefulWidget {
  final ColoringProvider provider;
  final void Function(int number)? onNumberTapped;
  final void Function(int number)? onNumberReTapped;
  final int gridColumns;

  const NumberPalette({
    super.key,
    required this.provider,
    this.onNumberTapped,
    this.onNumberReTapped,
    this.gridColumns = 0,
  });

  @override
  State<NumberPalette> createState() => _NumberPaletteState();
}

class _NumberPaletteState extends State<NumberPalette> {
  final ScrollController _scrollController = ScrollController();
  int? _lastSelected;

  // A just-completed color's chip sticks around briefly to celebrate (pop to
  // a check, then shrink away) instead of vanishing the instant it finishes.
  static const _celebrationMs = 700;
  final Map<int, Timer> _celebrating = {};
  Set<int> _prevIncomplete = {};

  ColoringProvider get provider => widget.provider;

  @override
  void dispose() {
    for (final timer in _celebrating.values) {
      timer.cancel();
    }
    _scrollController.dispose();
    super.dispose();
  }

  /// Scale curve for a celebrating chip over its lifetime [t] 0..1:
  /// bounce up past full size, hold, then shrink out.
  static double _celebrationScale(double t) {
    if (t < 0.4) {
      return 1.0 + 0.3 * Curves.easeOutBack.transform(t / 0.4);
    }
    if (t < 0.6) return 1.3;
    return 1.3 * (1.0 - Curves.easeInCubic.transform((t - 0.6) / 0.4));
  }

  /// Keeps the selected chip visible — auto-advance can jump the selection
  /// to a color that is scrolled off screen.
  void _followSelection(List<int> numbers, int selected) {
    if (_lastSelected == selected) return;
    _lastSelected = selected;
    final index = numbers.indexOf(selected);
    if (index < 0 || !_scrollController.hasClients) return;
    final viewport = _scrollController.position.viewportDimension;
    final double target;
    if (widget.gridColumns > 0) {
      const rowExtent = 60.0;
      final row = index ~/ widget.gridColumns;
      target = (row * rowExtent - (viewport - rowExtent) / 2).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
    } else {
      const itemExtent =
          52.0; // chip width (44 selected / 40 unselected) + margins
      target = (index * itemExtent - (viewport - itemExtent) / 2).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
    }
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final art = provider.currentArt;
    if (art == null) return const SizedBox.shrink();

    final incomplete = art.sortedNumbers
        .where((n) => provider.fillPercentForNumber(n) < 1.0)
        .toSet();
    // Numbers that completed since the previous build start their send-off.
    for (final n in _prevIncomplete) {
      if (!incomplete.contains(n) && !_celebrating.containsKey(n)) {
        _celebrating[n] = Timer(
          const Duration(milliseconds: _celebrationMs),
          () {
            if (mounted) {
              setState(() => _celebrating.remove(n));
            } else {
              _celebrating.remove(n);
            }
          },
        );
      }
    }
    _prevIncomplete = incomplete;

    final numbers = art.sortedNumbers
        .where((n) => incomplete.contains(n) || _celebrating.containsKey(n))
        .toList();
    if (numbers.isEmpty) return const SizedBox.shrink();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _followSelection(numbers, provider.selectedNumber);
    });

    Widget buildChip(int index) {
      final number = numbers[index];
      final color =
          art.colorForNumber(number) ?? AppStyle.numberToColor(number);
      final isSelected = provider.selectedNumber == number;
      final fillPercent = provider.fillPercentForNumber(number);
      final isCompleted = fillPercent >= 1.0;

      final isGrid = widget.gridColumns > 0;
      final chipSize = isGrid
          ? (isSelected ? 48.0 : 44.0)
          : (isSelected ? 44.0 : 40.0);

      Widget chip = Container(
        width: chipSize,
        height: chipSize,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? color.withAlpha(90)
                  : Colors.black.withAlpha(15),
              blurRadius: isSelected ? 6 : 3,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: isCompleted
              ? TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.2, end: 1.0),
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.elasticOut,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Icon(
                    Icons.check_rounded,
                    color: _textColorForBg(color),
                    size: 22,
                  ),
                )
              : Text(
                  '$number',
                  style: TextStyle(
                    color: _textColorForBg(color),
                    fontSize: isSelected ? 18 : 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      );

      // Progress ring on chips: green for selected
      chip = CustomPaint(
        painter: ProgressRingPainter(
          progress: fillPercent.clamp(0.0, 1.0),
          strokeWidth: isSelected ? 3.0 : 1.5,
          progressColor: isSelected
              ? const Color(0xFF4CAF50)
              : Colors.white.withAlpha(160),
          backgroundColor: isSelected
              ? const Color(0xFFE0E0E0)
              : Colors.white.withAlpha(40),
        ),
        child: Padding(padding: const EdgeInsets.all(4.0), child: chip),
      );

      if (_celebrating.containsKey(number)) {
        chip = TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: _celebrationMs),
          builder: (context, t, child) => Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              CustomPaint(
                size: Size(chipSize, chipSize),
                painter: _ChipBurstPainter(progress: t, baseColor: color),
              ),
              Transform.scale(scale: _celebrationScale(t), child: child),
            ],
          ),
          child: chip,
        );
      }

      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          if (provider.selectedNumber == number) {
            widget.onNumberReTapped?.call(number);
          } else {
            provider.selectNumber(number);
            widget.onNumberTapped?.call(number);
          }
        },
        child: Center(
          child: Padding(
            padding: widget.gridColumns > 0
                ? EdgeInsets.zero
                : EdgeInsets.only(
                    left: index == 0 ? 8.0 : 4.0,
                    right: index == numbers.length - 1 ? 8.0 : 4.0,
                  ),
            child: chip,
          ),
        ),
      );
    }

    if (widget.gridColumns > 0) {
      return GridView.builder(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: widget.gridColumns,
          mainAxisSpacing: 8,
          crossAxisSpacing: 6,
          childAspectRatio: 1.0,
        ),
        itemCount: numbers.length,
        itemBuilder: (context, index) => buildChip(index),
      );
    }

    return SizedBox(
      height: 56,
      child: ListView.builder(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: numbers.length,
        itemBuilder: (context, index) => buildChip(index),
      ),
    );
  }

  Color _textColorForBg(Color bg) {
    return bg.computeLuminance() > 0.45
        ? const Color(0xFF1E1E24)
        : Colors.white;
  }
}

class ProgressRingPainter extends CustomPainter {
  final double progress;
  final Color progressColor;
  final Color backgroundColor;
  final double strokeWidth;

  ProgressRingPainter({
    required this.progress,
    this.progressColor = const Color(0xFF4CAF50), // Green progress
    this.backgroundColor = const Color(0xFFE0E0E0), // Grey track
    this.strokeWidth = 3.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (min(size.width, size.height) - strokeWidth) / 2;

    // Draw background grey circle
    paint.color = backgroundColor;
    canvas.drawCircle(center, radius, paint);

    // Draw foreground green progress arc
    if (progress > 0) {
      paint.color = progressColor;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -pi / 2,
        progress * 2 * pi,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant ProgressRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

class _ChipBurstPainter extends CustomPainter {
  final double progress;
  final Color baseColor;

  _ChipBurstPainter({required this.progress, required this.baseColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;
    final center = size.center(Offset.zero);
    final maxR = size.width * 0.72;
    final currentR = size.width * 0.35 + maxR * progress;

    // Expanding golden celebration shockwave ring
    final alpha = (1.0 - progress).clamp(0.0, 1.0);
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (2.6 * (1.0 - progress)).clamp(0.5, 3.0)
      ..color = const Color(0xFFFFD700).withValues(alpha: alpha * 0.9);
    canvas.drawCircle(center, currentR, ringPaint);

    // 8 radial golden sparkle star bursts
    final dotPaint = Paint()..style = PaintingStyle.fill;
    const numRays = 8;
    for (int i = 0; i < numRays; i++) {
      final angle = (i * 2 * pi / numRays) + progress * 0.45;
      final dist = currentR * 1.08;
      final dotRadius = (2.5 * (1.0 - progress)).clamp(0.4, 2.8);
      final dotCenter = Offset(
        center.dx + cos(angle) * dist,
        center.dy + sin(angle) * dist,
      );
      dotPaint.color =
          (i % 2 == 0 ? const Color(0xFFFFE082) : const Color(0xFFFFD700))
              .withValues(alpha: alpha);
      canvas.drawCircle(dotCenter, dotRadius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_ChipBurstPainter old) => old.progress != progress;
}
