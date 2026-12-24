import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Persian number and mobile formatting smoke check', () {
    expect(formatNumber(1250000), '۱٬۲۵۰٬۰۰۰');
    expect(normalizeMobile('۰۹۱۲ ۱۲۳ ۴۵۶۷'), '09121234567');
    expect(isValidIranianMobile('09121234567'), isTrue);
  });
}
