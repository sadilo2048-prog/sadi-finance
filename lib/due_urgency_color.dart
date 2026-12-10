import 'package:flutter/material.dart';

/// Red: due today or overdue. Yellow: due within 7 days. Green: normal.
Color dueUrgencyColor(DateTime? due, {DateTime? today}) {
  if (due == null) return Colors.grey;
  final now = today ?? DateTime.now();
  final currentDay = DateTime(now.year, now.month, now.day);
  final dueDay = DateTime(due.year, due.month, due.day);
  final daysRemaining = dueDay.difference(currentDay).inDays;
  if (daysRemaining <= 0) return Colors.redAccent;
  if (daysRemaining <= 7) return Colors.amber;
  return Colors.green;
}
