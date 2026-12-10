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

  /// Moves the control vertically while keeping it docked to a side edge.
  static Offset drag(Offset position, Offset delta, Size bounds) {
    final proposedX = position.dx + delta.dx + diameter / 2;
    final left = proposedX < bounds.width / 2;
    final x = left ? edgeInset : math.max(edgeInset, bounds.width - diameter - edgeInset);
    final maxTop = math.max(edgeInset, bounds.height - diameter - edgeInset);
    final y = (position.dy + delta.dy).clamp(edgeInset, maxTop).toDouble();
    return Offset(x.toDouble(), y);
  }

  /// Snaps the control to the nearest left or right screen edge.
  static Offset snapToEdge(Offset position, Size bounds) {
    final left = position.dx + diameter / 2 < bounds.width / 2;
    final x = left ? edgeInset : math.max(edgeInset, bounds.width - diameter - edgeInset);
    final maxTop = math.max(edgeInset, bounds.height - diameter - edgeInset);
    return Offset(x.toDouble(), position.dy.clamp(edgeInset, maxTop).toDouble());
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
