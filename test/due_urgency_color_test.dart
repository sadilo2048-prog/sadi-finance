import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/due_urgency_color.dart';

void main() {
  test('due-date urgency runs from red at/after due to green at 30 days', () {
    final today = DateTime(2026, 12, 11);
    expect(dueUrgencyColor(today, today: today).toARGB32(), Colors.redAccent.toARGB32());
    expect(dueUrgencyColor(today.subtract(const Duration(days: 3)), today: today).toARGB32(), Colors.redAccent.toARGB32());
    expect(dueUrgencyColor(today.add(const Duration(days: 30)), today: today).toARGB32(), Colors.green.toARGB32());
    expect(dueUrgencyColor(today.add(const Duration(days: 60)), today: today).toARGB32(), Colors.green.toARGB32());
    expect(dueUrgencyColor(null, today: today).toARGB32(), Colors.grey.toARGB32());
  });

  test('mid-range due dates blend between red and green', () {
    final today = DateTime(2026, 12, 11);
    final mid = dueUrgencyColor(today.add(const Duration(days: 15)), today: today);
    expect(mid, isNot(Colors.redAccent));
    expect(mid, isNot(Colors.green));
  });
}
