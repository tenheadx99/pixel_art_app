import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../motion.dart';
import 'pressable.dart';

/// Heart toggle button with an elastic pop and expanding ring burst when
/// favoriting an artwork.
class FavoriteHeartButton extends StatefulWidget {
  final bool isFavorite;
  final VoidCallback onTap;
  final double iconSize;
  final EdgeInsetsGeometry padding;
  final bool darkBackdrop;

  const FavoriteHeartButton({
    super.key,
    required this.isFavorite,
    required this.onTap,
    this.iconSize = 16,
    this.padding = const EdgeInsets.all(6),
    this.darkBackdrop = false,
  });

  @override
  State<FavoriteHeartButton> createState() => _FavoriteHeartButtonState();
}

class _FavoriteHeartButtonState extends State<FavoriteHeartButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burstController = AnimationController(
    vsync: this,
    duration: Motion.emphasis,
  );

  @override
  void didUpdateWidget(FavoriteHeartButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isFavorite && widget.isFavorite) {
      _burstController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _burstController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = widget.darkBackdrop
        ? Colors.black.withAlpha(95)
        : widget.isFavorite
            ? (isDark ? Colors.red.withAlpha(45) : const Color(0xFFFFECEC))
            : (isDark
                ? Colors.black.withAlpha(100)
                : Colors.white.withAlpha(220));
    final iconColor = widget.isFavorite
        ? const Color(0xFFFF4757)
        : (widget.darkBackdrop || isDark ? Colors.white70 : Colors.black54);

    return PressableScale(
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      scale: 0.85,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: _burstController,
            builder: (context, _) {
              final t = _burstController.value;
              if (t == 0 || t == 1) return const SizedBox.shrink();
              final eased = Motion.standard.transform(t);
              return Transform.scale(
                scale: 1.0 + eased * 0.9,
                child: Container(
                  width: widget.iconSize + 14,
                  height: widget.iconSize + 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFFF4757)
                          .withValues(alpha: (1.0 - eased) * 0.7),
                      width: 2,
                    ),
                  ),
                ),
              );
            },
          ),
          AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.standard,
            padding: widget.padding,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
              boxShadow: widget.darkBackdrop
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withAlpha(isDark ? 40 : 15),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
            ),
            child: AnimatedSwitcher(
              duration: widget.isFavorite ? Motion.emphasis : Motion.fast,
              switchInCurve: widget.isFavorite ? Motion.reward : Motion.standard,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Icon(
                widget.isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                key: ValueKey(widget.isFavorite),
                color: iconColor,
                size: widget.iconSize,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
