import 'package:flutter/material.dart';

/// Red means due today/overdue; green means at least 30 days remain.
Color dueUrgencyColor(DateTime? due, {DateTime? today}) {
  if (due == null) return Colors.grey;
  final now = today ?? DateTime.now();
  final currentDay = DateTime(now.year, now.month, now.day);
  final dueDay = DateTime(due.year, due.month, due.day);
  final daysRemaining = dueDay.difference(currentDay).inDays;
  final progress = (daysRemaining / 30).clamp(0.0, 1.0).toDouble();
  return Color.lerp(Colors.redAccent, Colors.green, progress) ?? Colors.grey;
}
