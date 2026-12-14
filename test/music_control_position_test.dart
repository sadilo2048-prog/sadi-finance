import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/music_control_position.dart';

void main() {
  group('MusicControlPosition', () {
    test('keeps the floating control inside the safe screen bounds', () {
      final result = MusicControlPosition.clamp(
        const Offset(-40, 900),
        const Size(400, 800),
      );

      expect(result, const Offset(8, 742));
    });

    test('starts above the action button on installment and debt tabs', () {
      final result = MusicControlPosition.initial(
        const Size(400, 800),
        reserveActionButton: true,
      );

      expect(result, const Offset(334, 662));
    });

    test('starts near the lower edge on tabs without an action button', () {
      final result = MusicControlPosition.initial(
        const Size(400, 800),
        reserveActionButton: false,
      );

      expect(result, const Offset(334, 736));
    });

    test('drag keeps the control docked to the nearest side edge', () {
      expect(MusicControlPosition.drag(const Offset(342,300),const Offset(-30,20),const Size(400,800)),const Offset(342,320));
      expect(MusicControlPosition.drag(const Offset(8,300),const Offset(300,-20),const Size(400,800)),const Offset(342,280));
    });
    test('snapToEdge selects the closest side and preserves vertical position', () {
      expect(MusicControlPosition.snapToEdge(const Offset(120,400),const Size(400,800)),const Offset(8,400));
      expect(MusicControlPosition.snapToEdge(const Offset(260,400),const Size(400,800)),const Offset(342,400));
    });
    test('handles a screen smaller than the control without negative bounds', () {
      final result = MusicControlPosition.clamp(
        const Offset(100, 100),
        const Size(40, 40),
      );

      expect(result, const Offset(8, 8));
    });
  });
}
