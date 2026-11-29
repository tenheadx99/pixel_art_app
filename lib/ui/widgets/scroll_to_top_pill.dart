import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../motion.dart';
import '../theme/app_style.dart';
import 'pressable.dart';

/// Compact floating pill that fades and slides in once [controller] scrolls
/// past [showThreshold], scrolling smoothly back to top on tap.
class ScrollToTopPill extends StatefulWidget {
  final ScrollController controller;
  final double showThreshold;

  const ScrollToTopPill({
    super.key,
    required this.controller,
    this.showThreshold = 420.0,
  });

  @override
  State<ScrollToTopPill> createState() => _ScrollToTopPillState();
}

class _ScrollToTopPillState extends State<ScrollToTopPill> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ScrollToTopPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!widget.controller.hasClients) return;
    final next = widget.controller.offset > widget.showThreshold;
    if (next != _visible && mounted) {
      setState(() => _visible = next);
    }
  }

  void _scrollToTop() {
    if (!widget.controller.hasClients) return;
    HapticFeedback.selectionClick();
    widget.controller.animateTo(
      0,
      duration: Motion.emphasis,
      curve: Motion.standard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 0.4),
        duration: Motion.base,
        curve: Motion.standard,
        child: AnimatedOpacity(
          opacity: _visible ? 1.0 : 0.0,
          duration: Motion.base,
          curve: Motion.standard,
          child: PressableScale(
            onTap: _scrollToTop,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF252836) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppStyle.primary.withAlpha(isDark ? 90 : 50),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(isDark ? 80 : 28),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_upward_rounded,
                    size: 16,
                    color: AppStyle.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Top',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : const Color(0xFF1E1E2D),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
