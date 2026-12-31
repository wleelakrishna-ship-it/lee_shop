import 'package:intl/intl.dart';

/// The Work Hire launch market is Chennai; UI renders instants in IST with an
/// explicit timezone label. Server UTC snapshots remain authoritative.
const Duration kIstOffset = Duration(hours: 5, minutes: 30);

DateTime toIst(DateTime instant) => instant.toUtc().add(kIstOffset);

/// IST calendar date (midnight, no timezone) used for pre-filling date fields.
DateTime istDateOnly(DateTime instant) {
  final DateTime ist = toIst(instant);
  return DateTime(ist.year, ist.month, ist.day);
}

String formatIstDate(DateTime instant) {
  return '${DateFormat('EEE, d MMM yyyy').format(toIst(instant))} IST';
}

String formatIstDateTime(DateTime instant) {
  return '${DateFormat('EEE, d MMM yyyy, h:mm a').format(toIst(instant))} IST';
}

String formatIstTime(DateTime instant) {
  return '${DateFormat('h:mm a').format(toIst(instant))} IST';
}

String formatIstRange(DateTime startsAt, DateTime endsAt) {
  final DateTime start = toIst(startsAt);
  final DateTime end = toIst(endsAt);
  final String sameDay =
      DateFormat('d MMM yyyy').format(start) ==
          DateFormat('d MMM yyyy').format(end)
      ? DateFormat('h:mm a').format(end)
      : DateFormat('d MMM, h:mm a').format(end);
  return '${DateFormat('EEE, d MMM yyyy').format(start)}, '
      '${DateFormat('h:mm a').format(start)} - $sameDay IST';
}

/// Formats a down-to-the-second countdown for the UI (approximate only; the
/// server's hold timestamp remains authoritative).
String formatCountdown(Duration remaining) {
  if (remaining.isNegative || remaining == Duration.zero) {
    return '00:00';
  }
  final int minutes = remaining.inMinutes;
  final int seconds = remaining.inSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}
