import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/due_urgency_color.dart';

void main() {
  test('overdue and due today are red', () {
    final today = DateTime(2026, 12, 11);
    expect(dueUrgencyColor(today, today: today).toARGB32(), Colors.redAccent.toARGB32());
    expect(dueUrgencyColor(today.subtract(const Duration(days: 3)), today: today).toARGB32(), Colors.redAccent.toARGB32());
  });

  test('due within seven days is yellow', () {
    final today = DateTime(2026, 12, 11);
    expect(dueUrgencyColor(today.add(const Duration(days: 1)), today: today).toARGB32(), Colors.amber.toARGB32());
    expect(dueUrgencyColor(today.add(const Duration(days: 7)), today: today).toARGB32(), Colors.amber.toARGB32());
  });

  test('more than seven days remaining is green', () {
    final today = DateTime(2026, 12, 11);
    expect(dueUrgencyColor(today.add(const Duration(days: 8)), today: today).toARGB32(), Colors.green.toARGB32());
    expect(dueUrgencyColor(today.add(const Duration(days: 60)), today: today).toARGB32(), Colors.green.toARGB32());
  });

  test('missing due date is grey', () {
    expect(dueUrgencyColor(null, today: DateTime(2026, 12, 11)).toARGB32(), Colors.grey.toARGB32());
  });
}
