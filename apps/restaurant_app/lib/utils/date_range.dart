import 'package:flutter/material.dart';

/// Whether [date] falls in [range], counting the whole of its last day.
///
/// The date picker returns the end as midnight at the *start* of the last day,
/// so comparing against it directly would drop everything from that day.
bool isWithinDays(DateTimeRange range, DateTime date) {
  final end = range.end;
  return !date.isBefore(range.start) &&
      date.isBefore(DateTime(end.year, end.month, end.day + 1));
}
