// V4 PDF scenario helpers (test-only).
//
// The Arabic presentation-forms table and glyph normalisation are adapted from
// the existing invoice_pdf_service_test.dart so Syncfusion's contextual glyphs
// compare cleanly. Everything else (snapshot inspector, scenario model, invoice
// builders) is specific to the v4 scenario suite.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

// ---------------------------------------------------------------------------
// Text normalisation for Syncfusion extraction
// ---------------------------------------------------------------------------

/// Arabic Presentation Forms-A/B → base letters (generated from Unicode NFKC).
/// Syncfusion extracts contextual glyphs such as `ﭘ` (U+FB58) / `ﻓ` (U+FED3)
/// instead of `پ` / `ف`. The map covers every form seen in Syncfusion output
/// plus all Forms-B codepoints.
const Map<int, String> v4PresentationForms = <int, String>{
  0xFB50: 'ٱ',
  0xFB51: 'ٱ',
  0xFB52: 'ٻ',
  0xFB53: 'ٻ',
  0xFB54: 'ٻ',
  0xFB55: 'ٻ',
  0xFB56: 'پ',
  0xFB57: 'پ',
  0xFB58: 'پ',
  0xFB59: 'پ',
  0xFB5A: 'ڀ',
  0xFB5B: 'ڀ',
  0xFB5C: 'ڀ',
  0xFB5D: 'ڀ',
  0xFB5E: 'ٺ',
  0xFB5F: 'ٺ',
  0xFB60: 'ٺ',
  0xFB61: 'ٺ',
  0xFB62: 'ٿ',
  0xFB63: 'ٿ',
  0xFB64: 'ٿ',
  0xFB65: 'ٿ',
  0xFB66: 'ٹ',
  0xFB67: 'ٹ',
  0xFB68: 'ٹ',
  0xFB69: 'ٹ',
  0xFB6A: 'ڤ',
  0xFB6B: 'ڤ',
  0xFB6C: 'ڤ',
  0xFB6D: 'ڤ',
  0xFB6E: 'ڦ',
  0xFB6F: 'ڦ',
  0xFB70: 'ڦ',
  0xFB71: 'ڦ',
  0xFB72: 'ڄ',
  0xFB73: 'ڄ',
  0xFB74: 'ڄ',
  0xFB75: 'ڄ',
  0xFB76: 'ڃ',
  0xFB77: 'ڃ',
  0xFB78: 'ڃ',
  0xFB79: 'ڃ',
  0xFB7A: 'چ',
  0xFB7B: 'چ',
  0xFB7C: 'چ',
  0xFB7D: 'چ',
  0xFB7E: 'ڇ',
  0xFB7F: 'ڇ',
  0xFB80: 'ڇ',
  0xFB81: 'ڇ',
  0xFB82: 'ڍ',
  0xFB83: 'ڍ',
  0xFB84: 'ڌ',
  0xFB85: 'ڌ',
  0xFB86: 'ڎ',
  0xFB87: 'ڎ',
  0xFB88: 'ڈ',
  0xFB89: 'ڈ',
  0xFB8A: 'ژ',
  0xFB8B: 'ژ',
  0xFB8C: 'ڑ',
  0xFB8D: 'ڑ',
  0xFB8E: 'ک',
  0xFB8F: 'ک',
  0xFB90: 'ک',
  0xFB91: 'ک',
  0xFB92: 'گ',
  0xFB93: 'گ',
  0xFB94: 'گ',
  0xFB95: 'گ',
  0xFB96: 'ڳ',
  0xFB97: 'ڳ',
  0xFB98: 'ڳ',
  0xFB99: 'ڳ',
  0xFB9A: 'ڱ',
  0xFB9B: 'ڱ',
  0xFB9C: 'ڱ',
  0xFB9D: 'ڱ',
  0xFB9E: 'ں',
  0xFB9F: 'ں',
  0xFBA0: 'ڻ',
  0xFBA1: 'ڻ',
  0xFBA2: 'ڻ',
  0xFBA3: 'ڻ',
  0xFBA4: 'ۀ',
  0xFBA5: 'ۀ',
  0xFBA6: 'ہ',
  0xFBA7: 'ہ',
  0xFBA8: 'ہ',
  0xFBA9: 'ہ',
  0xFBAA: 'ھ',
  0xFBAB: 'ھ',
  0xFBAC: 'ھ',
  0xFBAD: 'ھ',
  0xFBAE: 'ے',
  0xFBAF: 'ے',
  0xFBB0: 'ۓ',
  0xFBB1: 'ۓ',
  0xFBD3: 'ڭ',
  0xFBD4: 'ڭ',
  0xFBD5: 'ڭ',
  0xFBD6: 'ڭ',
  0xFBD7: 'ۇ',
  0xFBD8: 'ۇ',
  0xFBD9: 'ۆ',
  0xFBDA: 'ۆ',
  0xFBDB: 'ۈ',
  0xFBDC: 'ۈ',
  0xFBDD: 'ۇٴ',
  0xFBDE: 'ۋ',
  0xFBDF: 'ۋ',
  0xFBE0: 'ۅ',
  0xFBE1: 'ۅ',
  0xFBE2: 'ۉ',
  0xFBE3: 'ۉ',
  0xFBE4: 'ې',
  0xFBE5: 'ې',
  0xFBE6: 'ې',
  0xFBE7: 'ې',
  0xFBE8: 'ى',
  0xFBE9: 'ى',
  0xFBEA: 'ئا',
  0xFBEB: 'ئا',
  0xFBEC: 'ئە',
  0xFBED: 'ئە',
  0xFBEE: 'ئو',
  0xFBEF: 'ئو',
  0xFBF0: 'ئۇ',
  0xFBF1: 'ئۇ',
  0xFBF2: 'ئۆ',
  0xFBF3: 'ئۆ',
  0xFBF4: 'ئۈ',
  0xFBF5: 'ئۈ',
  0xFBF6: 'ئې',
  0xFBF7: 'ئې',
  0xFBF8: 'ئې',
  0xFBF9: 'ئى',
  0xFBFA: 'ئى',
  0xFBFB: 'ئى',
  0xFBFC: 'ی',
  0xFBFD: 'ی',
  0xFBFE: 'ی',
  0xFBFF: 'ی',
  0xFC00: 'ئج',
  0xFC01: 'ئح',
  0xFC02: 'ئم',
  0xFC03: 'ئى',
  0xFC04: 'ئي',
  0xFC05: 'بج',
  0xFC06: 'بح',
  0xFC07: 'بخ',
  0xFC08: 'بم',
  0xFC09: 'بى',
  0xFC0A: 'بي',
  0xFC0B: 'تج',
  0xFC0C: 'تح',
  0xFC0D: 'تخ',
  0xFC0E: 'تم',
  0xFC0F: 'تى',
  0xFC10: 'تي',
  0xFC11: 'ثج',
  0xFC12: 'ثم',
  0xFC13: 'ثى',
  0xFC14: 'ثي',
  0xFC15: 'جح',
  0xFC16: 'جم',
  0xFC17: 'حج',
  0xFC18: 'حم',
  0xFC19: 'خج',
  0xFC1A: 'خح',
  0xFC1B: 'خم',
  0xFC1C: 'سج',
  0xFC1D: 'سح',
  0xFC1E: 'سخ',
  0xFC1F: 'سم',
  0xFC20: 'صح',
  0xFC21: 'صم',
  0xFC22: 'ضج',
  0xFC23: 'ضح',
  0xFC24: 'ضخ',
  0xFC25: 'ضم',
  0xFC26: 'طح',
  0xFC27: 'طم',
  0xFC28: 'ظم',
  0xFC29: 'عج',
  0xFC2A: 'عم',
  0xFC2B: 'غج',
  0xFC2C: 'غم',
  0xFC2D: 'فج',
  0xFC2E: 'فح',
  0xFC2F: 'فخ',
  0xFC30: 'فم',
  0xFC31: 'فى',
  0xFC32: 'في',
  0xFC33: 'قح',
  0xFC34: 'قم',
  0xFC35: 'قى',
  0xFC36: 'قي',
  0xFC37: 'كا',
  0xFC38: 'كج',
  0xFC39: 'كح',
  0xFC3A: 'كخ',
  0xFC3B: 'كل',
  0xFC3C: 'كم',
  0xFC3D: 'كى',
  0xFC3E: 'كي',
  0xFC3F: 'لج',
  0xFC40: 'لح',
  0xFC41: 'لخ',
  0xFC42: 'لم',
  0xFC43: 'لى',
  0xFC44: 'لي',
  0xFC45: 'مج',
  0xFC46: 'مح',
  0xFC47: 'مخ',
  0xFC48: 'مم',
  0xFC49: 'مى',
  0xFC4A: 'مي',
  0xFC4B: 'نج',
  0xFC4C: 'نح',
  0xFC4D: 'نخ',
  0xFC4E: 'نم',
  0xFC4F: 'نى',
  0xFC50: 'ني',
  0xFC51: 'هج',
  0xFC52: 'هم',
  0xFC53: 'هى',
  0xFC54: 'هي',
  0xFC55: 'يج',
  0xFC56: 'يح',
  0xFC57: 'يخ',
  0xFC58: 'يم',
  0xFC59: 'يى',
  0xFC5A: 'يي',
  0xFC5B: 'ذٰ',
  0xFC5C: 'رٰ',
  0xFC5D: 'ىٰ',
  0xFC5E: ' ٌّ',
  0xFC5F: ' ٍّ',
  0xFC60: ' َّ',
  0xFC61: ' ُّ',
  0xFC62: ' ِّ',
  0xFC63: ' ّٰ',
  0xFC64: 'ئر',
  0xFC65: 'ئز',
  0xFC66: 'ئم',
  0xFC67: 'ئن',
  0xFC68: 'ئى',
  0xFC69: 'ئي',
  0xFC6A: 'بر',
  0xFC6B: 'بز',
  0xFC6C: 'بم',
  0xFC6D: 'بن',
  0xFC6E: 'بى',
  0xFC6F: 'بي',
  0xFC70: 'تر',
  0xFC71: 'تز',
  0xFC72: 'تم',
  0xFC73: 'تن',
  0xFC74: 'تى',
  0xFC75: 'تي',
  0xFC76: 'ثر',
  0xFC77: 'ثز',
  0xFC78: 'ثم',
  0xFC79: 'ثن',
  0xFC7A: 'ثى',
  0xFC7B: 'ثي',
  0xFC7C: 'فى',
  0xFC7D: 'في',
  0xFC7E: 'قى',
  0xFC7F: 'قي',
  0xFC80: 'كا',
  0xFC81: 'كل',
  0xFC82: 'كم',
  0xFC83: 'كى',
  0xFC84: 'كي',
  0xFC85: 'لم',
  0xFC86: 'لى',
  0xFC87: 'لي',
  0xFC88: 'ما',
  0xFC89: 'مم',
  0xFC8A: 'نر',
  0xFC8B: 'نز',
  0xFC8C: 'نم',
  0xFC8D: 'نن',
  0xFC8E: 'نى',
  0xFC8F: 'ني',
  0xFC90: 'ىٰ',
  0xFC91: 'ير',
  0xFC92: 'يز',
  0xFC93: 'يم',
  0xFC94: 'ين',
  0xFC95: 'يى',
  0xFC96: 'يي',
  0xFC97: 'ئج',
  0xFC98: 'ئح',
  0xFC99: 'ئخ',
  0xFC9A: 'ئم',
  0xFC9B: 'ئه',
  0xFC9C: 'بج',
  0xFC9D: 'بح',
  0xFC9E: 'بخ',
  0xFC9F: 'بم',
  0xFCA0: 'به',
  0xFCA1: 'تج',
  0xFCA2: 'تح',
  0xFCA3: 'تخ',
  0xFCA4: 'تم',
  0xFCA5: 'ته',
  0xFCA6: 'ثم',
  0xFCA7: 'جح',
  0xFCA8: 'جم',
  0xFCA9: 'حج',
  0xFCAA: 'حم',
  0xFCAB: 'خج',
  0xFCAC: 'خم',
  0xFCAD: 'سج',
  0xFCAE: 'سح',
  0xFCAF: 'سخ',
  0xFCB0: 'سم',
  0xFCB1: 'صح',
  0xFCB2: 'صخ',
  0xFCB3: 'صم',
  0xFCB4: 'ضج',
  0xFCB5: 'ضح',
  0xFCB6: 'ضخ',
  0xFCB7: 'ضم',
  0xFCB8: 'طح',
  0xFCB9: 'ظم',
  0xFCBA: 'عج',
  0xFCBB: 'عم',
  0xFCBC: 'غج',
  0xFCBD: 'غم',
  0xFCBE: 'فج',
  0xFCBF: 'فح',
  0xFCC0: 'فخ',
  0xFCC1: 'فم',
  0xFCC2: 'قح',
  0xFCC3: 'قم',
  0xFCC4: 'كج',
  0xFCC5: 'كح',
  0xFCC6: 'كخ',
  0xFCC7: 'كل',
  0xFCC8: 'كم',
  0xFCC9: 'لج',
  0xFCCA: 'لح',
  0xFCCB: 'لخ',
  0xFCCC: 'لم',
  0xFCCD: 'له',
  0xFCCE: 'مج',
  0xFCCF: 'مح',
  0xFCD0: 'مخ',
  0xFCD1: 'مم',
  0xFCD2: 'نج',
  0xFCD3: 'نح',
  0xFCD4: 'نخ',
  0xFCD5: 'نم',
  0xFCD6: 'نه',
  0xFCD7: 'هج',
  0xFCD8: 'هم',
  0xFCD9: 'هٰ',
  0xFCDA: 'يج',
  0xFCDB: 'يح',
  0xFCDC: 'يخ',
  0xFCDD: 'يم',
  0xFCDE: 'يه',
  0xFCDF: 'ئم',
  0xFCE0: 'ئه',
  0xFCE1: 'بم',
  0xFCE2: 'به',
  0xFCE3: 'تم',
  0xFCE4: 'ته',
  0xFCE5: 'ثم',
  0xFCE6: 'ثه',
  0xFCE7: 'سم',
  0xFCE8: 'سه',
  0xFCE9: 'شم',
  0xFCEA: 'شه',
  0xFCEB: 'كل',
  0xFCEC: 'كم',
  0xFCED: 'لم',
  0xFCEE: 'نم',
  0xFCEF: 'نه',
  0xFCF0: 'يم',
  0xFCF1: 'يه',
  0xFCF2: 'ـَّ',
  0xFCF3: 'ـُّ',
  0xFCF4: 'ـِّ',
  0xFCF5: 'طى',
  0xFCF6: 'طي',
  0xFCF7: 'عى',
  0xFCF8: 'عي',
  0xFCF9: 'غى',
  0xFCFA: 'غي',
  0xFCFB: 'سى',
  0xFCFC: 'سي',
  0xFCFD: 'شى',
  0xFCFE: 'شي',
  0xFCFF: 'حى',
  0xFD00: 'حي',
  0xFD01: 'جى',
  0xFD02: 'جي',
  0xFD03: 'خى',
  0xFD04: 'خي',
  0xFD05: 'صى',
  0xFD06: 'صي',
  0xFD07: 'ضى',
  0xFD08: 'ضي',
  0xFD09: 'شج',
  0xFD0A: 'شح',
  0xFD0B: 'شخ',
  0xFD0C: 'شم',
  0xFD0D: 'شر',
  0xFD0E: 'سر',
  0xFD0F: 'صر',
  0xFD10: 'ضر',
  0xFD11: 'طى',
  0xFD12: 'طي',
  0xFD13: 'عى',
  0xFD14: 'عي',
  0xFD15: 'غى',
  0xFD16: 'غي',
  0xFD17: 'سى',
  0xFD18: 'سي',
  0xFD19: 'شى',
  0xFD1A: 'شي',
  0xFD1B: 'حى',
  0xFD1C: 'حي',
  0xFD1D: 'جى',
  0xFD1E: 'جي',
  0xFD1F: 'خى',
  0xFD20: 'خي',
  0xFD21: 'صى',
  0xFD22: 'صي',
  0xFD23: 'ضى',
  0xFD24: 'ضي',
  0xFD25: 'شج',
  0xFD26: 'شح',
  0xFD27: 'شخ',
  0xFD28: 'شم',
  0xFD29: 'شر',
  0xFD2A: 'سر',
  0xFD2B: 'صر',
  0xFD2C: 'ضر',
  0xFD2D: 'شج',
  0xFD2E: 'شح',
  0xFD2F: 'شخ',
  0xFD30: 'شم',
  0xFD31: 'سه',
  0xFD32: 'شه',
  0xFD33: 'طم',
  0xFD34: 'سج',
  0xFD35: 'سح',
  0xFD36: 'سخ',
  0xFD37: 'شج',
  0xFD38: 'شح',
  0xFD39: 'شخ',
  0xFD3A: 'طم',
  0xFD3B: 'ظم',
  0xFD3C: 'اً',
  0xFD3D: 'اً',
  0xFD50: 'تجم',
  0xFD51: 'تحج',
  0xFD52: 'تحج',
  0xFD53: 'تحم',
  0xFD54: 'تخم',
  0xFD55: 'تمج',
  0xFD56: 'تمح',
  0xFD57: 'تمخ',
  0xFD58: 'جمح',
  0xFD59: 'جمح',
  0xFD5A: 'حمي',
  0xFD5B: 'حمى',
  0xFD5C: 'سحج',
  0xFD5D: 'سجح',
  0xFD5E: 'سجى',
  0xFD5F: 'سمح',
  0xFD60: 'سمح',
  0xFD61: 'سمج',
  0xFD62: 'سمم',
  0xFD63: 'سمم',
  0xFD64: 'صحح',
  0xFD65: 'صحح',
  0xFD66: 'صمم',
  0xFD67: 'شحم',
  0xFD68: 'شحم',
  0xFD69: 'شجي',
  0xFD6A: 'شمخ',
  0xFD6B: 'شمخ',
  0xFD6C: 'شمم',
  0xFD6D: 'شمم',
  0xFD6E: 'ضحى',
  0xFD6F: 'ضخم',
  0xFD70: 'ضخم',
  0xFD71: 'طمح',
  0xFD72: 'طمح',
  0xFD73: 'طمم',
  0xFD74: 'طمي',
  0xFD75: 'عجم',
  0xFD76: 'عمم',
  0xFD77: 'عمم',
  0xFD78: 'عمى',
  0xFD79: 'غمم',
  0xFD7A: 'غمي',
  0xFD7B: 'غمى',
  0xFD7C: 'فخم',
  0xFD7D: 'فخم',
  0xFD7E: 'قمح',
  0xFD7F: 'قمم',
  0xFD80: 'لحم',
  0xFD81: 'لحي',
  0xFD82: 'لحى',
  0xFD83: 'لجج',
  0xFD84: 'لجج',
  0xFD85: 'لخم',
  0xFD86: 'لخم',
  0xFD87: 'لمح',
  0xFD88: 'لمح',
  0xFD89: 'محج',
  0xFD8A: 'محم',
  0xFD8B: 'محي',
  0xFD8C: 'مجح',
  0xFD8D: 'مجم',
  0xFD8E: 'مخج',
  0xFD8F: 'مخم',
  0xFD92: 'مجخ',
  0xFD93: 'همج',
  0xFD94: 'همم',
  0xFD95: 'نحم',
  0xFD96: 'نحى',
  0xFD97: 'نجم',
  0xFD98: 'نجم',
  0xFD99: 'نجى',
  0xFD9A: 'نمي',
  0xFD9B: 'نمى',
  0xFD9C: 'يمم',
  0xFD9D: 'يمم',
  0xFD9E: 'بخي',
  0xFD9F: 'تجي',
  0xFDA0: 'تجى',
  0xFDA1: 'تخي',
  0xFDA2: 'تخى',
  0xFDA3: 'تمي',
  0xFDA4: 'تمى',
  0xFDA5: 'جمي',
  0xFDA6: 'جحى',
  0xFDA7: 'جمى',
  0xFDA8: 'سخى',
  0xFDA9: 'صحي',
  0xFDAA: 'شحي',
  0xFDAB: 'ضحي',
  0xFDAC: 'لجي',
  0xFDAD: 'لمي',
  0xFDAE: 'يحي',
  0xFDAF: 'يجي',
  0xFDB0: 'يمي',
  0xFDB1: 'ممي',
  0xFDB2: 'قمي',
  0xFDB3: 'نحي',
  0xFDB4: 'قمح',
  0xFDB5: 'لحم',
  0xFDB6: 'عمي',
  0xFDB7: 'كمي',
  0xFDB8: 'نجح',
  0xFDB9: 'مخي',
  0xFDBA: 'لجم',
  0xFDBB: 'كمم',
  0xFDBC: 'لجم',
  0xFDBD: 'نجح',
  0xFDBE: 'جحي',
  0xFDBF: 'حجي',
  0xFDC0: 'مجي',
  0xFDC1: 'فمي',
  0xFDC2: 'بحي',
  0xFDC3: 'كمم',
  0xFDC4: 'عجم',
  0xFDC5: 'صمم',
  0xFDC6: 'سخي',
  0xFDC7: 'نجي',
  0xFDF0: 'صلے',
  0xFDF1: 'قلے',
  0xFDF2: 'الله',
  0xFDF3: 'اكبر',
  0xFDF4: 'محمد',
  0xFDF5: 'صلعم',
  0xFDF6: 'رسول',
  0xFDF7: 'عليه',
  0xFDF8: 'وسلم',
  0xFDF9: 'صلى',
  0xFDFA: 'صلى الله عليه وسلم',
  0xFDFB: 'جل جلاله',
  0xFDFC: 'ریال',
  0xFE70: ' ً',
  0xFE71: 'ـً',
  0xFE72: ' ٌ',
  0xFE74: ' ٍ',
  0xFE76: ' َ',
  0xFE77: 'ـَ',
  0xFE78: ' ُ',
  0xFE79: 'ـُ',
  0xFE7A: ' ِ',
  0xFE7B: 'ـِ',
  0xFE7C: ' ّ',
  0xFE7D: 'ـّ',
  0xFE7E: ' ْ',
  0xFE7F: 'ـْ',
  0xFE80: 'ء',
  0xFE81: 'آ',
  0xFE82: 'آ',
  0xFE83: 'أ',
  0xFE84: 'أ',
  0xFE85: 'ؤ',
  0xFE86: 'ؤ',
  0xFE87: 'إ',
  0xFE88: 'إ',
  0xFE89: 'ئ',
  0xFE8A: 'ئ',
  0xFE8B: 'ئ',
  0xFE8C: 'ئ',
  0xFE8D: 'ا',
  0xFE8E: 'ا',
  0xFE8F: 'ب',
  0xFE90: 'ب',
  0xFE91: 'ب',
  0xFE92: 'ب',
  0xFE93: 'ة',
  0xFE94: 'ة',
  0xFE95: 'ت',
  0xFE96: 'ت',
  0xFE97: 'ت',
  0xFE98: 'ت',
  0xFE99: 'ث',
  0xFE9A: 'ث',
  0xFE9B: 'ث',
  0xFE9C: 'ث',
  0xFE9D: 'ج',
  0xFE9E: 'ج',
  0xFE9F: 'ج',
  0xFEA0: 'ج',
  0xFEA1: 'ح',
  0xFEA2: 'ح',
  0xFEA3: 'ح',
  0xFEA4: 'ح',
  0xFEA5: 'خ',
  0xFEA6: 'خ',
  0xFEA7: 'خ',
  0xFEA8: 'خ',
  0xFEA9: 'د',
  0xFEAA: 'د',
  0xFEAB: 'ذ',
  0xFEAC: 'ذ',
  0xFEAD: 'ر',
  0xFEAE: 'ر',
  0xFEAF: 'ز',
  0xFEB0: 'ز',
  0xFEB1: 'س',
  0xFEB2: 'س',
  0xFEB3: 'س',
  0xFEB4: 'س',
  0xFEB5: 'ش',
  0xFEB6: 'ش',
  0xFEB7: 'ش',
  0xFEB8: 'ش',
  0xFEB9: 'ص',
  0xFEBA: 'ص',
  0xFEBB: 'ص',
  0xFEBC: 'ص',
  0xFEBD: 'ض',
  0xFEBE: 'ض',
  0xFEBF: 'ض',
  0xFEC0: 'ض',
  0xFEC1: 'ط',
  0xFEC2: 'ط',
  0xFEC3: 'ط',
  0xFEC4: 'ط',
  0xFEC5: 'ظ',
  0xFEC6: 'ظ',
  0xFEC7: 'ظ',
  0xFEC8: 'ظ',
  0xFEC9: 'ع',
  0xFECA: 'ع',
  0xFECB: 'ع',
  0xFECC: 'ع',
  0xFECD: 'غ',
  0xFECE: 'غ',
  0xFECF: 'غ',
  0xFED0: 'غ',
  0xFED1: 'ف',
  0xFED2: 'ف',
  0xFED3: 'ف',
  0xFED4: 'ف',
  0xFED5: 'ق',
  0xFED6: 'ق',
  0xFED7: 'ق',
  0xFED8: 'ق',
  0xFED9: 'ك',
  0xFEDA: 'ك',
  0xFEDB: 'ك',
  0xFEDC: 'ك',
  0xFEDD: 'ل',
  0xFEDE: 'ل',
  0xFEDF: 'ل',
  0xFEE0: 'ل',
  0xFEE1: 'م',
  0xFEE2: 'م',
  0xFEE3: 'م',
  0xFEE4: 'م',
  0xFEE5: 'ن',
  0xFEE6: 'ن',
  0xFEE7: 'ن',
  0xFEE8: 'ن',
  0xFEE9: 'ه',
  0xFEEA: 'ه',
  0xFEEB: 'ه',
  0xFEEC: 'ه',
  0xFEED: 'و',
  0xFEEE: 'و',
  0xFEEF: 'ى',
  0xFEF0: 'ى',
  0xFEF1: 'ي',
  0xFEF2: 'ي',
  0xFEF3: 'ي',
  0xFEF4: 'ي',
  0xFEF5: 'لآ',
  0xFEF6: 'لآ',
  0xFEF7: 'لأ',
  0xFEF8: 'لأ',
  0xFEF9: 'لإ',
  0xFEFA: 'لإ',
  0xFEFB: 'لا',
  0xFEFC: 'لا',
};

/// Presentation forms → base letters, ZWNJ → space, Arabic→Persian variants.
String normalizeV4Glyphs(String input) {
  final sb = StringBuffer();
  for (final rune in input.runes) {
    final form = v4PresentationForms[rune];
    if (form != null) {
      sb.write(form);
      continue;
    }
    // ZWNJ is treated as a word separator so «پیش‌فاکتور» and «پیش فاکتور»
    // compare equal regardless of whether extraction keeps the ZWNJ.
    if (rune == 0x200C) {
      sb.write(' ');
      continue;
    }
    // ZWJ / LRM / RLM / ALM / tatweel / harakat are extraction noise.
    if (rune == 0x200D ||
        rune == 0x200E ||
        rune == 0x200F ||
        rune == 0x061C ||
        rune == 0x0640 ||
        (rune >= 0x064B && rune <= 0x065F)) {
      continue;
    }
    sb.writeCharCode(rune);
  }
  var s = sb.toString();
  s = s
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('ى', 'ی')
      .replaceAll('ة', 'ه')
      .replaceAll('ۀ', 'ه')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ی');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Normalisation used for comparisons: base letters + Persian/Arabic digits →
/// ASCII, Arabic separators → ASCII, lowercase. Whitespace collapsed.
String v4TokenText(String input) {
  final s = normalizeV4Glyphs(input);
  final sb = StringBuffer();
  for (final rune in s.runes) {
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      sb.writeCharCode(0x30 + rune - 0x06F0); // ۰..۹
    } else if (rune >= 0x0660 && rune <= 0x0669) {
      sb.writeCharCode(0x30 + rune - 0x0660); // ٠..٩
    } else if (rune == 0x066C) {
      sb.write(',');
    } else if (rune == 0x066B) {
      sb.write('.');
    } else if (rune == 0x066A) {
      sb.write('%');
    } else if (rune == 0x2212) {
      sb.write('-');
    } else {
      sb.writeCharCode(rune);
    }
  }
  return sb.toString().toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Strips leading/trailing punctuation from a token so «ولیعصر،» == «ولیعصر»,
/// «(Aria» == «aria», «Zone,» == «zone». Internal separators (e.g. thousands
/// commas in 22,200,000) are kept.
String trimV4Token(String token) {
  const edge = '،؛.,:!?()[]{}«»"\'—–-•…%';
  var start = 0;
  var end = token.length;
  while (start < end && edge.contains(token[start])) {
    start++;
  }
  while (end > start && edge.contains(token[end - 1])) {
    end--;
  }
  return token.substring(start, end);
}

List<String> v4TokensOf(String input) =>
    v4TokenText(input)
        .split(' ')
        .map(trimV4Token)
        .where((token) => token.isNotEmpty)
        .toList(growable: false);

// ---------------------------------------------------------------------------
// Extracted PDF snapshot (Syncfusion parse + per-page text + font inspection)
// ---------------------------------------------------------------------------

class V4Pdf {
  V4Pdf({required this.bytes, required this.pages, required this.sizes});

  final Uint8List bytes;
  final List<String> pages;
  final List<List<double>> sizes;

  int get pageCount => pages.length;

  late final List<String> _tokPages = pages
      .map(v4TokenText)
      .toList(growable: false);
  late final String _rawAll = pages.join('\n');
  late final String _tokAll = _tokPages.join('\n');
  late final List<String> _allTokens = v4TokensOf(_rawAll);

  /// Normalised + digit-mapped page text for robust comparisons.
  String tok(int page) => _tokPages[page];

  String get tokAll => _tokAll;

  String get rawAll => _rawAll;

  List<String> tokens(int page) => v4TokensOf(pages[page]);

  List<String> get allTokens => _allTokens;
}

/// Parses [bytes] with Syncfusion (throws if the PDF is not readable) and
/// extracts every page's text and MediaBox size. One extractor call per page.
V4Pdf inspectV4Pdf(Uint8List bytes) {
  final document = PdfDocument(inputBytes: bytes);
  try {
    final pages = <String>[];
    final sizes = <List<double>>[];
    for (var i = 0; i < document.pages.count; i++) {
      final page = document.pages[i];
      pages.add(
        PdfTextExtractor(document)
            .extractText(startPageIndex: i, endPageIndex: i),
      );
      sizes.add(<double>[page.size.width, page.size.height]);
    }
    return V4Pdf(bytes: bytes, pages: pages, sizes: sizes);
  } finally {
    document.dispose();
  }
}

/// Volatile trailer fields the `pdf` package derives from wall-clock time and
/// a secure random generator: `/CreationDate(...)` and `/ID[<...><...>]`.
/// Replacing them lets two separate builds be compared byte-for-byte.
String v4MaskVolatilePdfFields(String raw) => raw
    .replaceAll(RegExp(r'/CreationDate\s*\([^)]*\)'), '/CreationDate(VOLATILE)')
    .replaceAll(RegExp(r'/ModDate\s*\([^)]*\)'), '/ModDate(VOLATILE)')
    .replaceAll(RegExp(r'/ID\s*\[[^\]]*\]'), '/ID[VOLATILE]');

String v4MaskedPdfBytes(Uint8List bytes) =>
    v4MaskVolatilePdfFields(latin1.decode(bytes));

const Set<String> v4ExpectedFonts = <String>{
  'Vazirmatn-Regular',
  'Vazirmatn-Medium',
  'Vazirmatn-Bold',
  'Vazirmatn-ExtraBold',
};

Set<String> v4PdfBaseFonts(Uint8List bytes) =>
    RegExp(r'/BaseFont\s*/([A-Za-z0-9+\-]+)')
        .allMatches(latin1.decode(bytes))
        .map((m) => m.group(1)!)
        .toSet();

/// Every PDF font is an embedded Vazirmatn TrueType subset. In addition to
/// the raw `/BaseFont`, `/FontFile2`, `/CIDFontType2` and `/ToUnicode`
/// markers, the actual embedded TrueType programs are inflated from their
/// `/FlateDecode` streams and checked for a valid sfnt (`00 01 00 00`) header.
void expectV4EmbeddedFonts(Uint8List bytes, {String label = 'pdf'}) {
  final raw = latin1.decode(bytes);
  expect(
    v4PdfBaseFonts(bytes),
    equals(v4ExpectedFonts),
    reason: '$label: all PDF fonts must be the four Vazirmatn weights',
  );
  expect(
    '/FontFile2'.allMatches(raw).length,
    greaterThanOrEqualTo(4),
    reason: '$label: embedded TrueType programs',
  );
  expect(
    '/FontFile3'.allMatches(raw).length,
    0,
    reason: '$label: no CFF/OpenType replacement fonts',
  );
  expect(
    '/CIDFontType2'.allMatches(raw).length,
    greaterThanOrEqualTo(4),
    reason: '$label: CIDFontType2 descriptors',
  );
  expect(
    '/ToUnicode'.allMatches(raw).length,
    greaterThanOrEqualTo(4),
    reason: '$label: ToUnicode CMaps for text extraction',
  );
  expect(
    '/Vazirmatn-Regular'.allMatches(raw).length,
    greaterThanOrEqualTo(1),
    reason: '$label: regular weight present',
  );

  final programs = v4ExtractTrueTypePrograms(bytes);
  expect(
    programs.length,
    greaterThanOrEqualTo(4),
    reason: '$label: four embedded TrueType programs expected',
  );
  for (final program in programs) {
    expect(
      program.length,
      greaterThan(1000),
      reason: '$label: embedded font program must not be a stub',
    );
    expect(
      program.sublist(0, 4),
      equals(<int>[0, 1, 0, 0]),
      reason:
          '$label: embedded program must start with the TrueType sfnt header',
    );
  }
}

/// Inflates the embedded TrueType programs (`/Length1` streams) from the raw
/// PDF so font embedding is proven by the actual font bytes, not only by a
/// dictionary key.
List<Uint8List> v4ExtractTrueTypePrograms(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final programs = <Uint8List>[];
  final dictRe = RegExp(
    r'<<((?:(?!>>)[\s\S])*?/Length1(?:(?!>>)[\s\S])*?)>>\s*stream\r?\n',
  );
  for (final match in dictRe.allMatches(raw)) {
    final dict = match.group(1)!;
    final lengthMatch = RegExp(r'/Length\s+(\d+)(?!\s+\d+\s+R)')
        .firstMatch(dict);
    if (lengthMatch == null) continue;
    final length = int.parse(lengthMatch.group(1)!);
    if (match.end + length > bytes.length) continue;
    final data = bytes.sublist(match.end, match.end + length);
    if (dict.contains('/FlateDecode')) {
      programs.add(Uint8List.fromList(ZLibDecoder().convert(data)));
    } else {
      programs.add(Uint8List.fromList(data));
    }
  }
  return programs;
}

void expectV4A4(V4Pdf pdf, {String label = 'pdf'}) {
  expect(pdf.pageCount, greaterThan(0), reason: '$label has no pages');
  for (var i = 0; i < pdf.pageCount; i++) {
    expect(
      pdf.sizes[i][0],
      closeTo(595.28, 0.1),
      reason: '$label page ${i + 1} width (A4 = 595.28pt)',
    );
    expect(
      pdf.sizes[i][1],
      closeTo(841.89, 0.1),
      reason: '$label page ${i + 1} height (A4 = 841.89pt)',
    );
  }
}

/// Valid `%PDF-1.x` header, `%%EOF` trailer, embedded Vazirmatn fonts, and a
/// size compatible with the backend's 15 MB PDF upload cap.
void expectV4PdfEnvelope(V4Pdf pdf, {String label = 'pdf'}) {
  expect(
    pdf.bytes.sublist(0, 5),
    equals(ascii.encode('%PDF-')),
    reason: '$label: header',
  );
  expect(
    latin1.decode(pdf.bytes),
    contains('%%EOF'),
    reason: '$label: trailer',
  );
  expect(
    pdf.bytes.length,
    greaterThan(100000),
    reason:
        '$label: embedded-font PDF is unexpectedly small (${pdf.bytes.length} bytes)',
  );
  expect(
    pdf.bytes.length,
    lessThan(15 * 1024 * 1024),
    reason: '$label: exceeds the backend MAX_PDF_BYTES (15 MB) upload limit',
  );
  expectV4EmbeddedFonts(pdf.bytes, label: label);
}

/// Every whitespace-separated token of every phrase must exist (order-free, so
/// mixed RTL/LTR run reordering is tolerated).
void expectV4Tokens(
  V4Pdf pdf,
  Iterable<String> phrases, {
  int? page,
  String? reason,
}) {
  final available = (page == null ? pdf.allTokens : pdf.tokens(page)).toSet();
  final missing = <String>[];
  for (final phrase in phrases) {
    for (final token in v4TokensOf(phrase)) {
      if (!available.contains(token)) missing.add(token);
    }
  }
  expect(
    missing,
    isEmpty,
    reason:
        '${page == null ? 'document' : 'page ${page + 1}'}: missing tokens $missing'
        '${reason == null ? '' : ' — $reason'}',
  );
}

/// Substring check on normalised text, with a token-containment fallback for
/// mixed Persian/Latin content.
///
/// The PDF renderer keeps Latin phrases LTR (verified visually), but
/// Syncfusion text extraction emits mixed RTL/LTR runs in visual order: e.g.
/// `Full Bore` is extracted as `Bore Full`, and `Full Bore` also appears
/// visually correctly in the rendered rows-001 PDF. Parentheses/percent signs
/// around a number can likewise be reordered by extraction (`(100%)` becomes
/// `(%100(`). Requiring the whole phrase as a substring therefore tests the
/// extractor's bidi ordering, not the PDF text. When the exact substring is
/// absent we require every normalised token of the phrase to be present
/// (order-independent); all plain Persian labels/amounts still take the exact
/// path first.
void expectV4Contains(V4Pdf pdf, String phrase, {int? page, String? reason}) {
  final haystack = page == null ? pdf.tokAll : pdf.tok(page);
  final needle = v4TokenText(phrase);
  if (haystack.contains(needle)) return;
  final available = (page == null ? pdf.allTokens : pdf.tokens(page)).toSet();
  final missing = v4TokensOf(phrase)
      .where((token) => !available.contains(token))
      .toList(growable: false);
  expect(
    missing,
    isEmpty,
    reason:
        '${page == null ? 'document' : 'page ${page + 1}'}: missing «$phrase» '
        '(exact substring absent; missing tokens $missing)'
        '${reason == null ? '' : ' — $reason'}',
  );
}

void expectV4NotContains(V4Pdf pdf, String phrase, {String? reason}) {
  final needle = v4TokenText(phrase);
  expect(
    pdf.tokAll,
    isNot(contains(needle)),
    reason:
        'forbidden text «$phrase» was rendered${reason == null ? '' : ' — $reason'}',
  );
}

bool v4QrFinderPatternAt(List<List<bool>> matrix, int top, int left) {
  // 7x7 finder: dark outer ring, white 5x5 ring, dark 3x3 core.
  for (var r = 0; r < 7; r++) {
    for (var c = 0; c < 7; c++) {
      final ring = r == 0 || r == 6 || c == 0 || c == 6;
      final core = r >= 2 && r <= 4 && c >= 2 && c <= 4;
      final expected = ring || core;
      if (matrix[top + r][left + c] != expected) return false;
    }
  }
  return true;
}

/// Structural QR invariants for the payload the service paints into the hero.
void expectV4QrMatrix(Invoice invoice, {String label = 'invoice'}) {
  final matrix = InvoicePdfService.verificationQrMatrix(invoice);
  final n = matrix.length;
  expect(n, greaterThanOrEqualTo(21), reason: '$label: QR version 1 minimum');
  expect(n, lessThanOrEqualTo(177), reason: '$label: QR version 40 maximum');
  expect(
    matrix.every((row) => row.length == n),
    isTrue,
    reason: '$label: QR matrix must be square',
  );
  expect(
    v4QrFinderPatternAt(matrix, 0, 0),
    isTrue,
    reason: '$label: top-left finder',
  );
  expect(
    v4QrFinderPatternAt(matrix, 0, n - 7),
    isTrue,
    reason: '$label: top-right finder',
  );
  expect(
    v4QrFinderPatternAt(matrix, n - 7, 0),
    isTrue,
    reason: '$label: bottom-left finder',
  );
  final dark = matrix.expand((row) => row).where((v) => v).length;
  expect(
    dark / (n * n),
    inInclusiveRange(0.2, 0.8),
    reason: '$label: plausible QR dark-module density',
  );
  // Same invoice snapshot => same matrix.
  final again = InvoicePdfService.verificationQrMatrix(invoice);
  expect(
    again,
    equals(matrix),
    reason: '$label: QR matrix must be deterministic',
  );
}

/// Common running header/footer on every page: document header + publisher
/// footer, `صفحه X از Y`, document number, and revision label.
void expectV4HeaderFooter(
  V4Pdf pdf,
  Invoice invoice, {
  bool checkNumber = true,
}) {
  final number = v4TokenText(InvoicePdfService.snapshotNumber(invoice));
  final revision = v4TokenText(
    InvoicePdfService.snapshotRevisionLabel(invoice),
  );
  for (var page = 0; page < pdf.pageCount; page++) {
    final text = pdf.tok(page);
    expect(
      text,
      contains('پیش فاکتور فروش'),
      reason: 'page ${page + 1}: running document header',
    );
    expect(
      text,
      contains('azin new pipe iran'),
      reason: 'page ${page + 1}: running footer publisher',
    );
    expect(
      text,
      contains('صفحه ${page + 1} از ${pdf.pageCount}'),
      reason: 'page ${page + 1}: page number footer',
    );
    expect(
      text,
      contains(revision),
      reason: 'page ${page + 1}: revision label',
    );
    if (checkNumber) {
      expect(
        text,
        contains(number),
        reason: 'page ${page + 1}: document number',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Invoice builders (synthetic data only; fixed dates/ids for reproducibility)
// ---------------------------------------------------------------------------

final DateTime v4Stamp = DateTime(2026, 12, 24, 10, 30);
const String v4Seller = 'آذین نیو پایپ ایران';
const String v4Number = 'AZ-20261224-0012';
const String v4Token =
    'a1b2c3d4e5f60718293a4b5c6d7e8f90123456789abcdef0123456789abcdef0';
const CustomerInfo v4Customer = CustomerInfo(
  name: 'شرکت پتروشیمی جم — Jam Petrochemical Co.',
  phone: '09121234567',
  address: 'تهران، خیابان ولیعصر، برج نگین، طبقه ۱۲، واحد ۱۲۰۴',
);

String v4VerifyUrl(int invoiceId, {String token = v4Token}) =>
    'https://mohsenfathiai.ir/wp-json/azin/v1/verify/invoice/$invoiceId?token=$token';

Map<String, dynamic> v4Meta({
  int invoiceId = 12,
  String listNo = 'PL1405-08',
  String listDate = '2026-12-09',
  String listVersion = '1405.09.18',
  String activeSource = 'db',
  String seller = v4Seller,
  String? verifyUrl,
  String? verifyToken = v4Token,
  bool includeVerify = true,
  Map<String, dynamic> extra = const <String, dynamic>{},
}) => <String, dynamic>{
  'price_list_no': listNo,
  'price_list_date': listDate,
  'price_list_version': listVersion,
  'active_source': activeSource,
  'price_version_id': 7,
  'price_valid_until': '2027-01-15',
  'seller_name': seller,
  if (includeVerify && verifyUrl != null) 'verify_url': verifyUrl,
  if (includeVerify && verifyToken != null) 'verify_token': verifyToken,
  ...extra,
};

Map<String, dynamic> v4FullMeta(int invoiceId, {String seller = v4Seller}) =>
    v4Meta(
      invoiceId: invoiceId,
      seller: seller,
      verifyUrl: v4VerifyUrl(invoiceId),
    );

InvoiceItem v4Item({
  required String description,
  String productCode = '',
  String size = '',
  String spec = '',
  int quantity = 1,
  String unit = 'عدد',
  required int unitPrice,
  int? total,
  String catalogId = '',
  String note = '',
  String brandId = 'iran-ettehad',
  String brandName = 'ایران اتصال',
  bool needsReview = false,
}) => InvoiceItem(
  description: description,
  productCode: productCode,
  size: size,
  spec: spec,
  quantity: quantity,
  unit: unit,
  unitPrice: unitPrice,
  total: total,
  catalogId: catalogId,
  note: note,
  brandId: brandId,
  brandName: brandName,
  needsReview: needsReview,
);

/// Builds an invoice whose totals come from the real [InvoiceTotals.calculate]
/// unless an override is supplied (only the snapshot-mismatch scenario does).
Invoice v4Invoice({
  List<InvoiceItem> items = const <InvoiceItem>[],
  int id = 12,
  String number = v4Number,
  int revision = 1,
  bool isCurrent = true,
  String status = 'issued',
  String currency = 'IRT',
  String brandId = 'iran-ettehad',
  String brandName = 'ایران اتصال',
  String priceListVersion = 'PL1405-08',
  CustomerInfo customer = v4Customer,
  int discountValue = 0,
  String discountType = 'amount',
  int shipping = 0,
  double taxPercent = 0,
  String notes = '',
  DateTime? validUntil,
  DateTime? issuedAt,
  DateTime? lockedAt,
  Map<String, dynamic>? meta,
  bool omitDates = false,
  bool omitValidUntil = false,
  int? subtotalOverride,
  int? discountAmountOverride,
  int? taxAmountOverride,
  int? totalOverride,
  int rootInvoiceId = 0,
  int supersedesId = 0,
  String source = 'manual',
}) {
  final totals = InvoiceTotals.calculate(
    items: items,
    discountValue: discountValue,
    discountType: discountType,
    taxPercent: taxPercent,
    shipping: shipping,
  );
  final stamp = issuedAt ?? v4Stamp;
  return Invoice(
    id: id,
    number: number,
    userId: 42,
    status: status,
    currency: currency,
    brandId: brandId,
    brandName: brandName,
    priceListVersion: priceListVersion,
    customer: customer,
    items: items,
    subtotal: subtotalOverride ?? totals.subtotal,
    discountValue: discountValue,
    discountType: discountType,
    discountAmount: discountAmountOverride ?? totals.discountAmount,
    taxPercent: taxPercent,
    taxAmount: taxAmountOverride ?? totals.taxAmount,
    shipping: shipping,
    total: totalOverride ?? totals.total,
    notes: notes,
    validUntil: omitDates || omitValidUntil
        ? null
        : (validUntil ?? DateTime(2027, 1, 5)),
    source: source,
    meta: meta ?? v4FullMeta(id),
    revision: revision,
    rootInvoiceId: rootInvoiceId == 0 ? id : rootInvoiceId,
    supersedesId: supersedesId,
    isCurrent: isCurrent,
    issuedAt: omitDates ? null : stamp,
    lockedAt: omitDates
        ? null
        : (lockedAt ?? (status == 'issued' ? stamp : null)),
    createdAt: omitDates ? null : stamp,
    updatedAt: omitDates ? null : stamp,
  );
}

/// Four baseline rows covering Persian+Latin descriptions, sizes/specs, notes,
/// different units, and both digit systems — synthetic and deterministic.
List<InvoiceItem> v4NormalItems() => <InvoiceItem>[
  v4Item(
    description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm (سبز)',
    size: '۲۵ میلی‌متر',
    spec: 'PN20 • DIN 8077 • شاخه ۴ متری',
    unit: 'شاخه',
    quantity: 12,
    unitPrice: 1850000,
    catalogId: 'IR-ET-PPR-25',
    note: 'ارسال از انبار تهران',
  ),
  v4Item(
    description: 'اتصال زاویه ۹۰ درجه PP-R — 20×1/2"',
    size: '۲۰×۱/۲ اینچ',
    spec: 'PN25 • متریال PP-R',
    unit: 'عدد',
    quantity: 40,
    unitPrice: 185000,
    catalogId: 'IR-ET-ELB-20',
  ),
  v4Item(
    description: 'شیر توپی برنجی Brass Ball Valve 1/2" — Full Bore',
    size: '1/2 inch',
    spec: 'Brass CW617N • PN25 • 100% tested',
    unit: 'عدد',
    quantity: 6,
    unitPrice: 2450000,
    catalogId: 'IR-ET-BV-12',
  ),
  v4Item(
    description: 'تبدیل‌کننده PPR Reducer 32×25 mm — PN20',
    size: '32×25 میلی‌متر',
    spec: 'PP-R • DIN 8077',
    unit: 'عدد',
    quantity: 10,
    unitPrice: 950000,
    catalogId: 'IR-ET-RED-3225',
    note: 'کنترل کیفیت: تأییدشده',
    needsReview: true,
  ),
];

/// [count] unique rows with fixed codes `IR-ET-<1000+i>` so row integrity and
/// uniqueness can be asserted via extracted text. Mixed Persian/Latin content
/// and varied quantities/prices keep each row realistic.
List<InvoiceItem> v4StandardItems(int count) {
  const brands = <String>['ایران اتصال', 'آذین لوله', 'نیوپایپ'];
  return List<InvoiceItem>.generate(count, (i) {
    final n = i + 1;
    final desc = switch (i % 4) {
      0 =>
        'لوله پلی‌پروپیلن PPR PN20 — سایز ${20 + (i % 8) * 5}mm / شاخه ۴ متری',
      1 => 'زربه سه‌راهی PP-R 90° — ${20 + (i % 8) * 5}×1/2" (کد ${1000 + i})',
      2 =>
        'شیر توپی برنجی Brass Ball Valve — ${i.isEven ? '1/2' : '3/4'} inch — Full Bore',
      _ => 'بوش تبدیلی PPR Reducing Bushing — ${25 + (i % 6) * 5}×20 mm — PN25',
    };
    return v4Item(
      description: desc,
      size: '${20 + (i % 10) * 5} میلی‌متر',
      // Unique per-row spec marker so a row's details can be matched to the
      // page where its code appears (row integrity, no page-split details).
      spec: 'PN20 • DIN 8077/8078 • تست فشار ۲۵ بار • SPEC-${1000 + i}',
      unit: i % 3 == 0 ? 'شاخه' : 'عدد',
      quantity: 1 + (i % 7),
      unitPrice: 185000 + (i % 9) * 125000,
      catalogId: 'IR-ET-${1000 + i}',
      note: i % 11 == 0
          ? 'یادداشت کنترل کیفیت: بررسی سلامت اتصالات پیش از ارسال.'
          : '',
      brandName: brands[i % 3],
    );
  });
}

// ---------------------------------------------------------------------------
// Scenario model + shared assertions
// ---------------------------------------------------------------------------

typedef V4ScenarioCheck = void Function(V4Pdf pdf, Invoice invoice);

class V4Scenario {
  V4Scenario({
    required this.id,
    required this.title,
    required this.area,
    required this.invoice,
    this.exactPages,
    this.minPages,
    this.maxPages,
    this.requiredPhrases = const <String>[],
    this.forbiddenPhrases = const <String>[],
    this.tableHeaderOnEveryPage = false,
    this.tableHeaderOnFirstPage = true,
    this.summaryOnLastPage = true,
    this.checkNumberOnEveryPage = true,
    this.checkUniqueRowCodes = true,
    this.expectEmptyState = false,
    this.expectedQrPayload,
    this.check,
    this.notes = '',
  }) : assert(exactPages != null || minPages != null || maxPages != null);

  final String id;
  final String title;
  final String area;
  final Invoice invoice;
  final int? exactPages;
  final int? minPages;
  final int? maxPages;
  final List<String> requiredPhrases;
  final List<String> forbiddenPhrases;
  final bool tableHeaderOnEveryPage;
  final bool tableHeaderOnFirstPage;
  final bool summaryOnLastPage;
  final bool checkNumberOnEveryPage;
  final bool checkUniqueRowCodes;
  final bool expectEmptyState;
  final String? expectedQrPayload;
  final V4ScenarioCheck? check;
  final String notes;
}

/// Builds the invoice, extracts the PDF text, and applies the assertions common
/// to every valid-document scenario.
Future<V4Pdf> runV4Scenario(
  InvoicePdfService service,
  V4Scenario scenario,
) async {
  final label = '${scenario.id} (${scenario.title})';
  final invoice = scenario.invoice;
  final Uint8List bytes;
  try {
    bytes = await service.build(invoice);
  } catch (error) {
    fail('$label: InvoicePdfService.build threw ${error.runtimeType}: $error');
  }
  expect(bytes, isNotEmpty, reason: '$label: no bytes');
  // Optional evidence mode: write the real PDFs for external inspection
  // (e.g. rendering with PyMuPDF and decoding the QR with OpenCV). Normal test
  // runs are side-effect free.
  final dumpDir = Platform.environment['AZIN_V4_PDF_DUMP'];
  if (dumpDir != null && dumpDir.trim().isNotEmpty) {
    final dir = Directory(dumpDir)..createSync(recursive: true);
    File('${dir.path}${Platform.pathSeparator}${scenario.id}.pdf')
        .writeAsBytesSync(bytes, flush: true);
  }
  final pdf = inspectV4Pdf(bytes);

  expectV4PdfEnvelope(pdf, label: label);
  expectV4A4(pdf, label: label);

  if (scenario.exactPages != null) {
    expect(
      pdf.pageCount,
      scenario.exactPages,
      reason: '$label: exact page-count snapshot',
    );
  }
  if (scenario.minPages != null) {
    expect(
      pdf.pageCount,
      greaterThanOrEqualTo(scenario.minPages!),
      reason: '$label: minimum page count',
    );
  }
  if (scenario.maxPages != null) {
    expect(
      pdf.pageCount,
      lessThanOrEqualTo(scenario.maxPages!),
      reason: '$label: maximum page count',
    );
  }
  expect(
    pdf.pageCount,
    lessThan(InvoicePdfService.maxPages),
    reason: '$label: valid scenario must stay under the service maxPages guard',
  );

  expectV4HeaderFooter(
    pdf,
    invoice,
    checkNumber: scenario.checkNumberOnEveryPage,
  );

  // Repeating table header: always on page 1; optionally on every page.
  final currencyWord = InvoicePdfService.currencyLabels(invoice.currency).word;
  void expectTableHeader(int page) {
    expectV4Contains(pdf, 'شرح کالا و مشخصات', page: page, reason: label);
    expectV4Contains(pdf, 'مبلغ ($currencyWord)', page: page, reason: label);
    expectV4Contains(pdf, 'قیمت واحد', page: page, reason: label);
    expectV4Contains(pdf, 'تعداد', page: page, reason: label);
    expectV4Contains(pdf, 'ردیف', page: page, reason: label);
    expect(
      'شرح کالا و مشخصات'.allMatches(pdf.tok(page)).length,
      1,
      reason: '$label page ${page + 1}: table header exactly once',
    );
  }

  if (scenario.tableHeaderOnFirstPage) {
    expectTableHeader(0);
  }
  if (scenario.tableHeaderOnEveryPage) {
    // A final page may contain only notes/footer after the table has ended
    // (e.g. 80-row and 500-row invoices). Require the repeating table header
    // on every page that actually carries a row (identified by its unique
    // catalog code), and always on page 1 via tableHeaderOnFirstPage above.
    final rowCodes = invoice.items
        .map((item) => v4TokenText(item.catalogId))
        .where((code) => code.isNotEmpty)
        .toSet();
    var rowPages = 0;
    for (var page = 0; page < pdf.pageCount; page++) {
      if (rowCodes.isEmpty) {
        expectTableHeader(page);
        rowPages++;
        continue;
      }
      final pageTokens = pdf.tokens(page).toSet();
      if (rowCodes.any(pageTokens.contains)) {
        expectTableHeader(page);
        rowPages++;
      }
    }
    expect(
      rowPages,
      greaterThan(0),
      reason: '$label: no row-bearing page found',
    );
  }

  if (scenario.expectEmptyState) {
    expect(
      pdf.tokAll,
      contains('هیچ قلمی در این پیش فاکتور ثبت نشده است'),
      reason: '$label: zero-item empty state',
    );
    final emptyIndex = pdf.tokAll.indexOf('هیچ قلمی');
    expect(emptyIndex, greaterThan(pdf.tokAll.indexOf('شرح کالا و مشخصات')));
    expect(emptyIndex, lessThan(pdf.tokAll.indexOf('جمع اقلام')));
  }

  // Summary appears once, after items; on the last page unless a spanning notes
  // section created additional pages after the summary.
  expect(
    'جمع اقلام'.allMatches(pdf.tokAll).length,
    1,
    reason: '$label: summary label must appear exactly once',
  );
  expect(
    'مبلغ قابل پرداخت'.allMatches(pdf.tokAll).length,
    1,
    reason: '$label: payable label must appear exactly once',
  );
  if (scenario.summaryOnLastPage) {
    expectVContainsLast(pdf, label);
  }

  // Every unique row code is rendered exactly once (no dropped/duplicated row,
  // no split across pages in a way that loses the code).
  if (scenario.checkUniqueRowCodes) {
    final codes = invoice.items
        .map((item) => item.catalogId.trim())
        .where((code) => code.isNotEmpty)
        .toList(growable: false);
    if (codes.length == invoice.items.length &&
        codes.toSet().length == codes.length) {
      final haystack = pdf.tokAll;
      for (final code in codes) {
        final needle = v4TokenText(code);
        expect(
          needle.allMatches(haystack).length,
          1,
          reason: '$label: row code $code must appear exactly once',
        );
      }
    }
  }

  for (final phrase in scenario.requiredPhrases) {
    expectV4Contains(pdf, phrase, reason: label);
  }
  for (final phrase in scenario.forbiddenPhrases) {
    expectV4NotContains(pdf, phrase, reason: label);
  }

  // QR payload path (pure function) + structural matrix invariants.
  if (scenario.expectedQrPayload != null) {
    expect(
      InvoicePdfService.verificationPayload(invoice),
      scenario.expectedQrPayload,
      reason: '$label: QR payload path',
    );
  }
  expectV4QrMatrix(invoice, label: label);

  scenario.check?.call(pdf, invoice);
  return pdf;
}

void expectVContainsLast(V4Pdf pdf, String label) {
  final last = pdf.tok(pdf.pageCount - 1);
  expect(
    last,
    contains('جمع اقلام'),
    reason: '$label: summary (جمع اقلام) on the last page',
  );
  expect(
    last,
    contains('مبلغ قابل پرداخت'),
    reason: '$label: payable total on the last page',
  );
}
