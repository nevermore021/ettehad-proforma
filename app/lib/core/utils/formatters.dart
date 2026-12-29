/// Persian-first formatting helpers: digits, Tomans, Jalali dates and files.
library;

const persianDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
const arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

extension FirstOrNullExt<T> on Iterable<T> {
  T? get firstOrNull {
    for (final item in this) {
      return item;
    }
    return null;
  }
}

String faDigits(Object? value) {
  final input = value?.toString() ?? '';
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    final index = char.codeUnitAt(0) - 48;
    if (index >= 0 && index <= 9) {
      buffer.write(persianDigits[index]);
    } else {
      buffer.write(char);
    }
  }
  return buffer.toString();
}

String normalizeDigits(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    final p = persianDigits.indexOf(char);
    final a = arabicDigits.indexOf(char);
    if (p >= 0) {
      buffer.write(p);
    } else if (a >= 0) {
      buffer.write(a);
    } else {
      buffer.write(char);
    }
  }
  return buffer.toString();
}

/// Normalizes Persian/Arabic letters and spaces for tolerant searching.
String normalizeSearch(String input) {
  var value = normalizeDigits(input).toLowerCase();
  value = value
      .replaceAll('ي', 'ی')
      .replaceAll('ى', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('ۀ', 'ه')
      .replaceAll('ة', 'ه')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ی')
      .replaceAll('\u200c', ' ')
      .replaceAll('\u200f', '')
      .replaceAll('\u200e', '');
  value = value.replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '');
  value = value.replaceAll(RegExp(r'\s+'), ' ');
  return value.trim();
}

/// Iranian mobile normalization: accepts +98/0098/98/9 prefixes and separators.
String normalizeMobile(String input) {
  var digits = normalizeDigits(input).replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.startsWith('+98')) {
    digits = '0${digits.substring(3)}';
  } else if (digits.startsWith('0098')) {
    digits = '0${digits.substring(4)}';
  } else if (digits.startsWith('98') && digits.length == 12) {
    digits = '0${digits.substring(2)}';
  } else if (digits.startsWith('9') && digits.length == 10) {
    digits = '0$digits';
  }
  return digits;
}

bool isValidIranianMobile(String input) {
  final mobile = normalizeMobile(input);
  return RegExp(r'^09\d{9}$').hasMatch(mobile);
}

/// Formats an integer amount with Persian thousands separators and digits.
String formatNumber(num? value) {
  if (value == null) return '—';
  final negative = value < 0;
  final rounded = value.abs().round();
  final raw = rounded.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) buffer.write('٬');
    buffer.write(raw[i]);
  }
  return '${negative ? '−' : ''}${faDigits(buffer.toString())}';
}

/// Formats an amount in Tomans, e.g. «۱٬۲۳۴٬۵۶۷ تومان».
String formatToman(num? value, {bool withUnit = true}) {
  if (value == null) return 'تماس بگیرید';
  final text = formatNumber(value);
  return withUnit ? '$text تومان' : text;
}

/// Compact Toman figure for tight dashboard tiles: «۱۲٫۴ میلیون».
String formatCompactToman(num value) {
  final abs = value.abs();
  if (abs >= 1000000000) {
    return '${faDigits((value / 1000000000).toStringAsFixed(abs >= 10000000000 ? 0 : 1))} میلیارد';
  }
  if (abs >= 1000000) {
    return '${faDigits((value / 1000000).toStringAsFixed(abs >= 100000000 ? 0 : 1))} میلیون';
  }
  if (abs >= 1000) {
    return '${faDigits((value / 1000).toStringAsFixed(0))} هزار';
  }
  return faDigits(value.round().toString());
}

String formatPercent(num value) {
  final isWhole = value == value.roundToDouble();
  return '${faDigits(isWhole ? value.round().toString() : value.toStringAsFixed(1))}٪';
}

String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '—';
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) {
    return '${faDigits((bytes / gb).toStringAsFixed(bytes / gb >= 10 ? 1 : 2))} گیگابایت';
  }
  return '${faDigits((bytes / mb).toStringAsFixed(1))} مگابایت';
}

String formatFileSize(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${faDigits((bytes / (1024 * 1024 * 1024)).toStringAsFixed(2))} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${faDigits((bytes / (1024 * 1024)).toStringAsFixed(1))} MB';
  }
  return '${faDigits((bytes / 1024).toStringAsFixed(0))} KB';
}

/// Download speed label for the updater (KB/s or MB/s).
String formatSpeed(int? bytesPerSecond) {
  if (bytesPerSecond == null || bytesPerSecond <= 0) return '—';
  final kb = bytesPerSecond / 1024;
  if (kb < 1024) {
    return '${faDigits(kb.toStringAsFixed(0))} کیلوبایت بر ثانیه';
  }
  return '${faDigits((kb / 1024).toStringAsFixed(1))} مگابایت بر ثانیه';
}

/// Converts a Gregorian date to Jalali (Solar Hijri).
List<int> gregorianToJalali(DateTime date) {
  const gDaysInMonth = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final gy = date.year;
  final gm = date.month;
  final gd = date.day;
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days =
      355666 +
      (365 * gy) +
      ((gy2 + 3) ~/ 4) -
      ((gy2 + 99) ~/ 100) +
      ((gy2 + 399) ~/ 400) +
      gd +
      gDaysInMonth[gm - 1];
  var jy = -1595 + (33 * (days ~/ 12053));
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  int jm;
  int jd;
  if (days < 186) {
    jm = 1 + (days ~/ 31);
    jd = 1 + (days % 31);
  } else {
    jm = 7 + ((days - 186) ~/ 30);
    jd = 1 + ((days - 186) % 30);
  }
  return [jy, jm, jd];
}

String formatJalali(DateTime? date, {bool withTime = false}) {
  if (date == null) return '—';
  final local = date.toLocal();
  final j = gregorianToJalali(local);
  final base =
      '${faDigits(j[0].toString().padLeft(4, '0'))}/${faDigits(j[1].toString().padLeft(2, '0'))}/${faDigits(j[2].toString().padLeft(2, '0'))}';
  if (!withTime) return base;
  return '$base ${faDigits(local.hour.toString().padLeft(2, '0'))}:${faDigits(local.minute.toString().padLeft(2, '0'))}';
}

String formatJalaliFromString(String? iso, {bool withTime = false}) {
  if (iso == null || iso.isEmpty) return '—';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return faDigits(iso);
  return formatJalali(parsed, withTime: withTime);
}

/// Short human relative time in Persian (for invoice/notification lists).
String relativeTime(DateTime? date) {
  if (date == null) return '';
  final diff = DateTime.now().difference(date.toLocal());
  if (diff.inMinutes < 1) return 'همین حالا';
  if (diff.inMinutes < 60) return '${faDigits(diff.inMinutes)} دقیقه پیش';
  if (diff.inHours < 24) return '${faDigits(diff.inHours)} ساعت پیش';
  if (diff.inDays < 31) return '${faDigits(diff.inDays)} روز پیش';
  return formatJalali(date);
}

String shortMobile(String mobile) {
  final normalized = normalizeMobile(mobile);
  if (normalized.length != 11) return normalized;
  return '${normalized.substring(0, 4)} ••• ${normalized.substring(7)}';
}
