import 'dart:math' as math;
import 'dart:ui';

/// Keeps the floating music control inside the visible app area.
class MusicControlPosition {
  static const double diameter = 50;
  static const double edgeInset = 8;
  static const double defaultRightInset = 16;
  static const double defaultBottomInset = 14;
  static const double actionButtonBottomInset = 88;

  static Offset initial(
    Size bounds, {
    required bool reserveActionButton,
  }) {
    final bottomInset = reserveActionButton
        ? actionButtonBottomInset
        : defaultBottomInset;
    return clamp(
      Offset(
        bounds.width - diameter - defaultRightInset,
        bounds.height - diameter - bottomInset,
      ),
      bounds,
    );
  }

  static Offset clamp(Offset position, Size bounds) {
    final maxLeft = math.max(
      edgeInset,
      bounds.width - diameter - edgeInset,
    );
    final maxTop = math.max(
      edgeInset,
      bounds.height - diameter - edgeInset,
    );

    return Offset(
      position.dx.clamp(edgeInset, maxLeft).toDouble(),
      position.dy.clamp(edgeInset, maxTop).toDouble(),
    );
  }
}
