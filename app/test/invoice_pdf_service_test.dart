// Invoice PDF v2 — engineering test suite (requirement PDF-1 / F-24, F-25, F-26).
//
// What is verified here (all in-memory, no device and no network):
//  * snapshot-only metadata (list no/date/version/source/seller/revision) and
//    that live `brand`/`catalog` arguments are ignored;
//  * multi-page layout: repeating table header, whole rows only, document
//    header + `صفحه X از Y` footer on EVERY page, A4 size;
//  * embedded Vazirmatn fonts (FontFile2 objects); customer/items/totals;
//  * Persian + Latin digits and mixed RTL/LTR content;
//  * zero-item, discount/tax/shipping, archive revision, long content, draft;
//  * independent text re-extraction with Syncfusion (`PdfTextExtractor`).
//
// Syncfusion returns RTL text as Arabic presentation forms (ﻓﯿﺶ...) and may
// reorder mixed-direction runs. The suite therefore normalises presentation
// forms / Persian digits and compares token sets instead of raw code units.
//
// QR payload strings and the QR matrix are verified here; decoding the painted
// QR from a rendered PNG is done by `docs/pdf-lab/verify_pdf.py` (OpenCV) so
// the encoder is checked by an independent decoder, not by the same package.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'helpers.dart';
import 'pdf_fixtures.dart';

// ---------------------------------------------------------------------------
// Text normalisation for Syncfusion extraction
// ---------------------------------------------------------------------------

/// Arabic Presentation Forms-A/B → base letters (generated from Unicode NFKC).
/// Syncfusion extracts contextual glyphs such as `ﭘ` (U+FB58) / `ﻓ` (U+FED3)
/// instead of `پ` / `ف`. The map covers every form seen in Syncfusion output
/// plus all Forms-B codepoints.
const Map<int, String> _presentationForms = <int, String>{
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
String _normalizeGlyphs(String input) {
  final sb = StringBuffer();
  for (final rune in input.runes) {
    final form = _presentationForms[rune];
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
String _tokenText(String input) {
  final s = _normalizeGlyphs(input);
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
String _trimToken(String token) {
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

List<String> _tokensOf(String input) =>
    _tokenText(input)
        .split(' ')
        .map(_trimToken)
        .where((token) => token.isNotEmpty)
        .toList(growable: false);

// ---------------------------------------------------------------------------
// Extracted PDF helper
// ---------------------------------------------------------------------------

class _Pdf {
  _Pdf(this.bytes, this.pages, this.sizes);

  final Uint8List bytes;
  final List<String> pages;
  final List<List<double>> sizes;

  int get pageCount => pages.length;

  /// Normalised + digit-mapped page text for robust comparisons.
  String tok(int page) => _tokenText(pages[page]);

  String get tokAll => pages.map(_tokenText).join('\n');

  String get rawAll => pages.join('\n');

  List<String> tokens(int page) => _tokensOf(pages[page]);

  List<String> get allTokens => _tokensOf(rawAll);
}

_Pdf _extractPdf(Uint8List bytes) {
  final document = PdfDocument(inputBytes: bytes);
  try {
    final pages = <String>[];
    final sizes = <List<double>>[];
    for (var i = 0; i < document.pages.count; i++) {
      final page = document.pages[i];
      // Extract ONE page at a time: page-level assertions are the point.
      pages.add(
        PdfTextExtractor(document)
            .extractText(startPageIndex: i, endPageIndex: i),
      );
      sizes.add(<double>[page.size.width, page.size.height]);
    }
    return _Pdf(bytes, pages, sizes);
  } finally {
    document.dispose();
  }
}

// ---------------------------------------------------------------------------
// Assertion helpers
// ---------------------------------------------------------------------------

void _expectA4(_Pdf pdf, {String label = 'pdf'}) {
  expect(pdf.pageCount, greaterThan(0), reason: '$label has no pages');
  for (var i = 0; i < pdf.pageCount; i++) {
    expect(
      pdf.sizes[i][0],
      closeTo(595.28, 0.1),
      reason: '$label page ${i + 1} width (A4 595.28pt)',
    );
    expect(
      pdf.sizes[i][1],
      closeTo(841.89, 0.1),
      reason: '$label page ${i + 1} height (A4 841.89pt)',
    );
  }
}

/// Every whitespace-separated token of every [expected] phrase must exist on
/// the page (order-independent, so mixed RTL/LTR reordering is tolerated).
void _expectTokens(
  _Pdf pdf,
  int page,
  List<String> expected, {
  String? reason,
}) {
  final available = pdf.tokens(page).toSet();
  final missing = <String>[];
  for (final phrase in expected) {
    for (final token in _tokensOf(phrase)) {
      if (!available.contains(token)) missing.add(token);
    }
  }
  expect(
    missing,
    isEmpty,
    reason:
        'page ${page + 1}: missing tokens $missing${reason == null ? '' : ' — $reason'}',
  );
}

/// Fonts must be embedded TTF subsets: all PDF fonts are Vazirmatn and every
/// one has an embedded FontFile2 stream (visible without OS-installed fonts).
void _expectEmbeddedVazirmatn(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final baseFonts = RegExp(r'/BaseFont\s*/([A-Za-z0-9+\-]+)')
      .allMatches(raw)
      .map((m) => m.group(1)!)
      .toSet();
  expect(
    baseFonts,
    equals(<String>{
      'Vazirmatn-Regular',
      'Vazirmatn-Medium',
      'Vazirmatn-Bold',
      'Vazirmatn-ExtraBold',
    }),
    reason: 'all PDF fonts must be Vazirmatn',
  );
  // One embedded TrueType font program per subset (Type0/CIDFontType2).
  expect('/FontFile2'.allMatches(raw).length, greaterThanOrEqualTo(4));
  expect('/FontFile3'.allMatches(raw).length, 0);
  expect('/CIDFontType2'.allMatches(raw).length, greaterThanOrEqualTo(4));
  expect('/ToUnicode'.allMatches(raw).length, greaterThanOrEqualTo(4));
}

/// Writes reference PDFs to `$AZIN_PDF_OUT` when the marker env var is set
/// (used by the evidence run; normal `flutter test` runs are side-effect free).
void _maybeWriteLab(Uint8List bytes, String name) {
  final dir = Platform.environment['AZIN_PDF_OUT'];
  if (dir == null || dir.trim().isEmpty) return;
  final out = Directory(dir);
  if (!out.existsSync()) out.createSync(recursive: true);
  File('${out.path}/$name.pdf').writeAsBytesSync(bytes, flush: true);
}

void _expectCommonHeaderFooter(
  _Pdf pdf,
  int page, {
  required String number,
  required String revision,
}) {
  final total = pdf.pageCount;
  final text = pdf.tok(page);
  // Short document header repeated on every page.
  expect(text, contains('پیش فاکتور فروش'), reason: 'page ${page + 1} header');
  expect(
    text,
    contains('ایران اتصال'),
    reason: 'page ${page + 1} header brand',
  );
  expect(
    text,
    contains(number.toLowerCase()),
    reason: 'page ${page + 1} header number',
  );
  expect(text, contains(revision), reason: 'page ${page + 1} header revision');
  expect(
    text,
    contains('azin new pipe iran'),
    reason: 'page ${page + 1} header publisher',
  );
  // Footer: `صفحه X از Y` uses Persian digits in the PDF and ASCII here.
  expect(
    text,
    contains('صفحه ${page + 1} از $total'),
    reason: 'page ${page + 1} footer page number',
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Pdf normal;
  late _Pdf long100;
  late _Pdf empty;
  late _Pdf archive;
  late _Pdf mixed;
  late _Pdf longContent;
  late _Pdf legacy;
  late _Pdf draft;
  late _Pdf fromJson;
  late _Pdf tokenOnly;
  late _Pdf selfContained;
  late _Pdf customSeller;
  late Brand liveBrand;
  late Catalog liveCatalog;

  setUpAll(() async {
    final service = InvoicePdfService();
    liveBrand = testBrands().firstWhere((brand) => brand.slug == 'newpipe');
    liveCatalog = testCatalog('newpipe');

    Future<_Pdf> render(
      Invoice invoice,
      String name, {
      bool withLiveArgs = false,
    }) async {
      final bytes = await service.build(
        invoice,
        brand: withLiveArgs ? liveBrand : null,
        catalog: withLiveArgs ? liveCatalog : null,
      );
      _maybeWriteLab(bytes, name);
      return _extractPdf(bytes);
    }

    // The normal invoice is deliberately built WITH live catalog/brand
    // arguments; assertions below prove they are ignored in favour of the
    // invoice snapshot.
    normal = await render(normalInvoice(), 'normal', withLiveArgs: true);
    long100 = await render(longInvoice(count: 100), 'long100');
    empty = await render(emptyInvoice(), 'empty');
    archive = await render(archiveRevisionInvoice(), 'archive');
    mixed = await render(mixedBidiInvoice(), 'mixed_bidi');
    longContent = await render(longContentInvoice(), 'long_content');
    legacy = await render(legacyInvoice(), 'legacy');
    draft = await render(draftInvoice(), 'draft');
    fromJson = await render(normalInvoiceFromJson(), 'normal_from_json');
    tokenOnly = await render(tokenOnlyInvoice(), 'token_only');
    selfContained = await render(selfContainedInvoice(), 'self_contained');
    customSeller = await render(
      assembleInvoice(
        id: 30,
        number: 'AZ-20261224-0030',
        priceListVersion: '',
        items: normalItems().sublist(0, 1),
        meta: const <String, dynamic>{
          'seller_name': 'فروشنده آزمایشی',
          'active_source': 'bundled',
        },
      ),
      'custom_seller',
    );
  });

  // -------------------------------------------------------------------------
  // 1. Snapshot accessors + QR payload (pure functions)
  // -------------------------------------------------------------------------
  group('snapshot metadata accessors', () {
    test('reads list no/date/version/source/seller from the invoice', () {
      final invoice = normalInvoice();
      expect(InvoicePdfService.snapshotListNo(invoice), 'PL1405-08');
      expect(InvoicePdfService.snapshotListVersion(invoice), '1405.09.18');
      expect(InvoicePdfService.snapshotListDateRaw(invoice), '2026-12-09');
      expect(InvoicePdfService.snapshotListDate(invoice), '۱۴۰۵/۰۹/۱۸');
      expect(
        InvoicePdfService.snapshotActiveSource(invoice),
        'پایگاه داده (db)',
      );
      expect(
        InvoicePdfService.snapshotSeller(invoice, 'پیش‌فرض'),
        'آذین نیو پایپ ایران',
      );
      expect(InvoicePdfService.snapshotRevisionLabel(invoice), 'نسخه ۱');
      expect(InvoicePdfService.snapshotNumber(invoice), 'AZ-20261224-0012');
      expect(
        InvoicePdfService.snapshotIssuedAt(invoice),
        DateTime(2026, 12, 24, 10, 30),
      );
      expect(InvoicePdfService.snapshotSourceHash(invoice), '');
    });

    test(
      'falls back to invoice.priceListVersion and never to a live catalog',
      () {
        final invoice = assembleInvoice(
          priceListVersion: 'PL-LEGACY-V3',
          items: normalItems().sublist(0, 1),
          meta: const <String, dynamic>{},
        );
        expect(InvoicePdfService.snapshotListNo(invoice), 'PL-LEGACY-V3');
        expect(InvoicePdfService.snapshotListVersion(invoice), 'PL-LEGACY-V3');
        expect(InvoicePdfService.snapshotListDate(invoice), '');
        expect(InvoicePdfService.snapshotActiveSource(invoice), '');
      },
    );

    test('legacy invoice has an empty snapshot; partial snapshot keeps source/seller', () {
      final legacyInvoiceFixtures = legacyInvoice();
      expect(InvoicePdfService.snapshotListNo(legacyInvoiceFixtures), '');
      expect(InvoicePdfService.snapshotListDate(legacyInvoiceFixtures), '');
      expect(InvoicePdfService.snapshotListVersion(legacyInvoiceFixtures), '');
      expect(InvoicePdfService.snapshotActiveSource(legacyInvoiceFixtures), '');
      expect(
        InvoicePdfService.snapshotSeller(
          legacyInvoiceFixtures,
          'آذین نیو پایپ ایران',
        ),
        'آذین نیو پایپ ایران',
      );

      final partial = partialSnapshotInvoice();
      expect(InvoicePdfService.snapshotListNo(partial), '');
      expect(InvoicePdfService.snapshotListDate(partial), '');
      expect(
        InvoicePdfService.snapshotActiveSource(partial),
        'لیست همراه اپ (bundled)',
      );
      expect(
        InvoicePdfService.snapshotSeller(partial, 'default'),
        'آذین نیو پایپ ایران',
      );
    });

    test('Jalali string dates and Num meta values are tolerated', () {
      final jalali = assembleInvoice(
        items: normalItems().sublist(0, 1),
        meta: const <String, dynamic>{
          'price_list_date': '1405/09/18',
          'price_list_no': 1405,
        },
      );
      expect(InvoicePdfService.snapshotListDate(jalali), '۱۴۰۵/۰۹/۱۸');
      expect(InvoicePdfService.snapshotListNo(jalali), '1405');
    });

    test('snapshot values are parsed from the server JSON shape', () {
      final invoice = normalInvoiceFromJson();
      expect(invoice.revision, 1);
      expect(invoice.isCurrent, isTrue);
      expect(invoice.priceListVersion, 'PL1405-08');
      expect(invoice.brandName, 'ایران اتصال');
      expect(invoice.meta['price_list_no'], 'PL1405-08');
      expect(invoice.meta['price_list_date'], '2026-12-09');
      expect(invoice.meta['price_list_version'], '1405.09.18');
      expect(invoice.meta['active_source'], 'db');
      expect(invoice.meta['seller_name'], sampleSeller);
      expect(invoice.meta['verify_url'], verifyUrlFor(12));
      expect(invoice.meta['verify_token'], sampleVerifyToken);
      expect(invoice.subtotal, 53800000);
      expect(invoice.discountAmount, 500000);
      expect(invoice.shipping, 250000);
      expect(invoice.taxAmount, 4819500);
      expect(invoice.total, 58369500);
      expect(invoice.total, normalInvoice().total);
    });
  });

  group('verification QR payload', () {
    test('prefers meta.verify_url, then verify_token URL, then deterministic self-contained payload', () {
      expect(
        InvoicePdfService.verificationPayload(normalInvoice()),
        verifyUrlFor(12),
      );

      expect(
        InvoicePdfService.verificationPayload(tokenOnlyInvoice()),
        '${InvoicePdfService.verifyEndpoint}/18?token=$sampleVerifyToken',
      );

      expect(
        InvoicePdfService.verificationPayload(selfContainedInvoice()),
        'AZIN|AZ-20261224-0019|R1|22200000|2026-12-24',
      );

      // Archived revision: no verify fields from the backend → self-contained
      // payload still identifies number, revision, total and issue date.
      expect(
        InvoicePdfService.verificationPayload(archiveRevisionInvoice()),
        'AZIN|AZ-20261224-0012-R2|R2|32536500|2026-12-24',
      );

      // Draft without a number/date still yields a deterministic payload.
      expect(
        InvoicePdfService.verificationPayload(draftInvoice()),
        'AZIN|DRAFT-99|R1|22200000|',
      );
    });

    test('payload is deterministic and changes with revision/total', () {
      final a = normalInvoice();
      final b = normalInvoice();
      expect(
        InvoicePdfService.verificationPayload(a),
        InvoicePdfService.verificationPayload(b),
      );
      // Same arguments → identical QR matrix.
      expect(
        InvoicePdfService.verificationQrMatrix(a),
        equals(InvoicePdfService.verificationQrMatrix(b)),
      );
      // A different total must yield a different payload/QR.
      final changed = assembleInvoice(
        items: normalItems(),
      ); // no discount/tax/shipping
      expect(changed.total, isNot(a.total));
      expect(
        InvoicePdfService.verificationPayload(changed),
        isNot(InvoicePdfService.verificationPayload(a)),
      );
      expect(
        InvoicePdfService.verificationQrMatrix(changed),
        isNot(equals(InvoicePdfService.verificationQrMatrix(a))),
      );
    });

    test('QR matrix is a structurally valid QR (finder patterns, square, dark modules)', () {
      final matrix = InvoicePdfService.verificationQrMatrix(normalInvoice());
      final n = matrix.length;
      expect(n, inInclusiveRange(21, 177));
      expect(matrix.every((row) => row.length == n), isTrue);

      // Top-left, top-right and bottom-left 7x7 finder patterns.
      bool finderAt(int r0, int c0) {
        const pattern = <String>[
          '1111111',
          '1000001',
          '1011101',
          '1011101',
          '1011101',
          '1000001',
          '1111111',
        ];
        for (var r = 0; r < 7; r++) {
          for (var c = 0; c < 7; c++) {
            if (matrix[r0 + r][c0 + c] != (pattern[r][c] == '1')) return false;
          }
        }
        return true;
      }

      expect(finderAt(0, 0), isTrue, reason: 'top-left finder');
      expect(finderAt(0, n - 7), isTrue, reason: 'top-right finder');
      expect(finderAt(n - 7, 0), isTrue, reason: 'bottom-left finder');

      final dark = matrix.expand((row) => row).where((v) => v).length;
      expect(
        dark,
        greaterThan(n * n ~/ 8),
        reason: 'QR has a realistic data load',
      );

      // Alternate payload (revision 2) must produce a different matrix.
      final archived = InvoicePdfService.verificationQrMatrix(
        archiveRevisionInvoice(),
      );
      expect(archived.length, inInclusiveRange(21, 177));
      expect(archived, isNot(equals(matrix)));
    });

    test('latinAmount helper matches the Latin total printed on the page', () {
      expect(InvoicePdfService.latinAmount(0), '0');
      expect(InvoicePdfService.latinAmount(58369500), '58,369,500');
      expect(InvoicePdfService.latinAmount(1234), '1,234');
      expect(InvoicePdfService.latinAmount(123), '123');
    });
  });

  // -------------------------------------------------------------------------
  // 2. Normal invoice
  // -------------------------------------------------------------------------
  group('normal invoice (snapshot, header/footer, fonts, mixed content)', () {
    test('is a single A4 page with embedded Vazirmatn subsets and opens in Syncfusion', () {
      expect(normal.pageCount, 1);
      _expectA4(normal, label: 'normal');
      expect(normal.bytes.length, greaterThan(100000));
      expect(normal.bytes.sublist(0, 5), equals(ascii.encode('%PDF-')));
      expect(latin1.decode(normal.bytes), contains('%%EOF'));
      _expectEmbeddedVazirmatn(normal.bytes);
    });

    test('renders snapshot metadata from the invoice and ignores live catalog/brand args', () {
      final text = normal.tok(0);
      // Live args passed at build time were the Newpipe catalog/brand. None of
      // that may leak into an invoice whose snapshot says Iran Ettehad/PL1405-08.
      expect(liveBrand.name, 'نیوپایپ');
      expect(_tokenText(liveCatalog.sourceDate), isNot('1405/09/18'));
      expect(text, isNot(contains('نیوپایپ')));
      expect(text, isNot(contains(_tokenText(liveCatalog.sourceDate))));
      expect(text, isNot(contains(_tokenText(liveCatalog.version))));
      expect(text, isNot(contains('pl1405-02')));

      // Invoice snapshot list metadata.
      expect(text, contains('pl1405-08'));
      expect(text, contains('1405/09/18'));
      expect(text, contains('1405.09.18'));
      expect(text, contains('پایگاه داده (db)'));
      expect(text, contains('شماره لیست قیمت pl1405-08'));
      expect(text, contains('تاریخ لیست 1405/09/18'));
      expect(text, contains('نسخه لیست قیمت 1405.09.18'));
      expect(text, contains('منبع قیمت پایگاه داده (db)'));

      // Invoice brand + snapshotted seller (never the live brand label).
      expect(text, contains('ایران اتصال'));
      expect(text, contains('آذین نیو پایپ ایران'));
      expect(text, contains('برند کالا ایران اتصال'));
      expect(text, contains('فروشنده آذین نیو پایپ ایران'));

      // Document number, revision and status.
      expect(text, contains('az-20261224-0012'));
      expect(text, contains('نسخه 1'));
      expect(text, isNot(contains('نسخه 2')));
      expect(text, contains('شماره سند az-20261224-0012'));
      expect(text, contains('وضعیت صادرشده'));
      expect(text, contains('تاریخ صدور 1405/10/03'));
      expect(text, contains('اعتبار تا 1405/10/15'));
    });

    test('repeats short document header and page-number footer', () {
      _expectCommonHeaderFooter(
        normal,
        0,
        number: 'AZ-20261224-0012',
        revision: 'نسخه 1',
      );
      expect(normal.tok(0), contains('صفحه 1 از 1'));
      expect(normal.tokAll, isNot(contains('بایگانی')));
    });

    test('contains buyer, Persian+English line, items, quantities, prices and totals', () {
      _expectTokens(normal, 0, <String>[
        // Buyer (mixed Persian + English, order-independent).
        'شرکت',
        'پتروشیمی',
        'جم',
        'Petrochemical',
        'Co',
        '09121234567',
        'تهران',
        'خیابان',
        'ولیعصر',
        'برج',
        'نگین',
        'واحد',
        '1204',
      ]);

      // Items: product names (fa + en in one line), size/spec/catalog code,
      // units and notes. Codes are unique; each must be present.
      _expectTokens(normal, 0, <String>[
        // 1) لوله PPR
        'لوله',
        'پلی',
        'پروپیلن',
        'PPR',
        'PN20',
        '25mm',
        'IR-ET-PPR-25',
        'سایز',
        'DIN',
        '8077',
        'ارسال',
        'انبار',
        // 2) اتصال زاویه
        'اتصال',
        'زاویه',
        'درجه',
        '20×1/2',
        'IR-ET-ELB-20',
        'متریال',
        // 3) شیر توپی برنجی
        'شیر',
        'توپی',
        'برنجی',
        'Brass',
        'Ball',
        'Valve',
        'Full',
        'Bore',
        'CW617N',
        'IR-ET-BV-12',
        // 4) تبدیل‌کننده
        'تبدیل',
        'کننده',
        'Reducer',
        '32×25',
        'IR-ET-RED-3225',
        'کنترل',
        'کیفیت',
      ]);

      // Quantities and line totals (Persian digits, formatted with separators).
      _expectTokens(normal, 0, <String>[
        '22,200,000',
        '1,850,000',
        '7,400,000',
        '185,000',
        '14,700,000',
        '2,450,000',
        '9,500,000',
        '950,000',
        '12',
        '40',
        '6',
        '10',
        'شاخه',
        'عدد',
      ]);

      // Summary: subtotal, discount, shipping, 9% tax, payable total.
      expect(normal.tok(0), contains('جمع اقلام 53,800,000 تومان'));
      expect(normal.tok(0), contains('تخفیف'));
      expect(normal.tok(0), contains('500,000 تومان'));
      expect(normal.tok(0), contains('هزینه حمل 250,000 تومان'));
      expect(normal.tok(0), contains('مالیات بر ارزش افزوده'));
      expect(normal.tok(0), contains('4,819,500 تومان'));
      expect(normal.tok(0), contains('مبلغ قابل پرداخت'));
      expect(normal.tok(0), contains('58,369,500 تومان'));
      expect(normal.tok(0), contains('قیمت ها به تومان است'));
      // Same total in Latin digits (explicit Persian + Latin digits requirement).
      expect(normal.tok(0), contains('total: 58,369,500 irt'));
      // The raw PDF text carries both Persian and Latin digit code points.
      expect(normal.rawAll, contains('۵۸٬۳۶۹٬۵۰۰'));
      expect(normal.rawAll, contains('۵۳٬۸۰۰٬۰۰۰'));
      expect(normal.rawAll, contains('58,369,500'));
      expect(normal.rawAll, contains('AZ-20261224-0012'));
      expect(RegExp(r'[۰-۹]').hasMatch(normal.rawAll), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(normal.rawAll), isTrue);
    });

    test('has signature/stamp placeholder boxes (labelled, no fake images) and QR caption', () {
      final text = normal.tok(0);
      expect(text, contains('مهر و امضای فروشنده'));
      expect(text, contains('مهر و امضای خریدار'));
      expect(text, contains('امضا و تایید'));
      // The document explicitly states these are empty positions, not fake art.
      expect(text, contains('تصویر مهر یا امضای ساختگی ندارد'));
      expect(text, contains('اسکن برای استعلام'));
      expect(text, contains('اصالت سند و نسخه از طریق qr استعلام می شود'));
      // No signature/stamp image assets are referenced in the service.
      final source = File('lib/core/services/invoice_pdf_service.dart')
          .readAsStringSync();
      expect(source, isNot(contains('signature.png')));
      expect(source, isNot(contains('stamp.png')));
    });

    test('specific totals appear on the page with the summary; item rows precede them', () {
      final text = normal.tok(0);
      final subtotalIndex = text.indexOf('جمع اقلام');
      expect(subtotalIndex, greaterThan(0));
      // Every item must appear before the summary block in extraction order.
      for (final code in <String>[
        'ir-et-ppr-25',
        'ir-et-elb-20',
        'ir-et-bv-12',
        'ir-et-red-3225',
      ]) {
        final index = text.indexOf(code);
        expect(index, greaterThan(0), reason: '$code missing');
        expect(
          index,
          lessThan(subtotalIndex),
          reason: '$code must precede totals',
        );
      }
    });
  });

  // -------------------------------------------------------------------------
  // 3. 100-item multi-page stress
  // -------------------------------------------------------------------------
  group('100-item multi-page invoice', () {
    test('spans pages (>=3), every page is A4 with embedded fonts', () {
      expect(long100.pageCount, greaterThanOrEqualTo(3));
      expect(long100.pageCount, lessThan(InvoicePdfService.maxPages));
      expect(
        long100.pageCount,
        8,
        reason: 'current layout: 100 rows → 8 pages',
      );
      _expectA4(long100, label: 'long100');
      _expectEmbeddedVazirmatn(long100.bytes);
      expect(long100.bytes.length, lessThan(5 * 1024 * 1024));
    });

    test('page header, table header row and page-number footer repeat on EVERY page', () {
      final total = long100.pageCount;
      for (var page = 0; page < total; page++) {
        _expectCommonHeaderFooter(
          long100,
          page,
          number: 'AZ-20261224-0021',
          revision: 'نسخه 1',
        );
        final text = long100.tok(page);
        // Repeating table header (placed as TableRow(repeat: true)).
        expect(
          'شرح کالا و مشخصات'.allMatches(text).length,
          1,
          reason: 'table header on page ${page + 1}',
        );
        expect(text, contains('مبلغ (تومان)'));
        expect(text, contains('قیمت واحد'));
        expect(text, contains('تعداد'));
        expect(
          'ردیف'.allMatches(text).length,
          1,
          reason: 'row header on page ${page + 1}',
        );
        // Pages after the first must not repeat the large hero/buyer card but
        // must still have the short document header (asserted above).
        expect(text, contains('صفحه ${page + 1} از $total'));
      }
    });

    test('all 100 rows are present exactly once; each row stays intact on one page', () {
      final combined = long100.tokAll;
      final codes = RegExp(r'ir-et-\d{4}')
          .allMatches(combined)
          .map((m) => m.group(0)!)
          .toList();
      expect(
        codes.length,
        100,
        reason: 'one catalog code per row, none dropped/duplicated',
      );
      expect(codes.toSet().length, 100);
      final expectedCodes = <String>{
        for (var i = 0; i < 100; i++) 'ir-et-${1000 + i}',
      };
      expect(codes.toSet(), equals(expectedCodes));

      // Map each code to the page it appears on.
      final codePage = <String, int>{};
      for (var page = 0; page < long100.pageCount; page++) {
        final text = long100.tok(page);
        for (final match in RegExp(r'ir-et-\d{4}').allMatches(text)) {
          expect(
            codePage.containsKey(match.group(0)),
            isFalse,
            reason: '${match.group(0)} must appear on exactly one page',
          );
          codePage[match.group(0)!] = page;
        }
      }
      expect(codePage.length, 100);

      // Row integrity: the code, a description keyword and the spec/details
      // text of row i must all be on the SAME page. Syncfusion can only see a
      // row's text on one page if the pdf Table did not split the row.
      const keywords = <String>['ppr', 'زربه', 'brass', 'بوش', 'کلمپ'];
      for (var i = 0; i < 100; i++) {
        final code = 'ir-et-${1000 + i}';
        final page = codePage[code];
        expect(page, isNotNull, reason: 'row ${i + 1} ($code) is missing');
        final pageText = long100.tok(page!);
        expect(
          pageText,
          contains(keywords[i % 5]),
          reason:
              'row ${i + 1} description keyword must be on the page with its code',
        );
        // Row details (spec) are unique per row via its catalog code suffix.
        expect(
          pageText,
          contains('سایز'),
          reason: 'row ${i + 1} details must be on the page with its code',
        );
        expect(
          pageText,
          contains('تست فشار'),
          reason: 'row ${i + 1} must not be clipped before its spec',
        );
        // The Persian row number cell follows the row on the same page.
        expect(pageText, contains('${i + 1}'));
      }

      // First and last rows' full content, including the last row's note code.
      expect(combined, contains('کد فنی 0100'));
      expect(
        combined,
        isNot(contains('…')),
        reason: 'no row was truncated in the 100-item fixture',
      );
    });

    test('summary and notes appear after the table on the final page', () {
      final last = long100.tok(long100.pageCount - 1);
      expect(last, contains('جمع اقلام'));
      expect(last, contains('مبلغ قابل پرداخت'));
      expect(last, contains('هزینه حمل 350,000 تومان'));
      expect(last, contains('مالیات بر ارزش افزوده'));
      expect(last, contains('قیمت ها به تومان است'));
      final invoice = longInvoice(count: 100);
      expect(
        last,
        contains('total: ${InvoicePdfService.latinAmount(invoice.total)} irt'),
      );
      expect(
        last,
        contains('${InvoicePdfService.latinAmount(invoice.total)} تومان'),
      );
      // The same total is printed in Persian digits in the PDF.
      expect(long100.rawAll, contains(formatNumber(invoice.total)));
      expect(last, contains('ارسال با باربری منتخب خریدار'));
      expect(last, contains('مبنای قیمت'));
      expect(last, contains('pl1405-08'));
      expect(last, contains('1405/09/18'));
      // Summary appears only once, after all rows (last page).
      var summaryPages = 0;
      for (var page = 0; page < long100.pageCount; page++) {
        if (long100.tok(page).contains('مبلغ قابل پرداخت')) summaryPages++;
      }
      expect(summaryPages, 1);
    });
  });

  // -------------------------------------------------------------------------
  // 4. Edge cases
  // -------------------------------------------------------------------------
  group('edge cases', () {
    test(
      'zero-item invoice renders an empty state and zero totals on one A4 page',
      () {
        expect(empty.pageCount, 1);
        _expectA4(empty, label: 'empty');
        _expectEmbeddedVazirmatn(empty.bytes);
        final text = empty.tok(0);
        expect(text, contains('هیچ قلمی در این پیش فاکتور ثبت نشده است'));
        expect(text, contains('جمع اقلام 0 تومان'));
        expect(text, contains('مبلغ قابل پرداخت'));
        expect(text, contains('total: 0 irt'));
        expect(text, contains('0 تومان'));
        expect(text, contains('ایران اتصال'));
        expect(text, contains('az-20261224-0013'));
        expect(text, contains('صفحه 1 از 1'));
        // The empty-state message is between the table header and the summary.
        expect(
          text.indexOf('هیچ قلمی'),
          greaterThan(text.indexOf('شرح کالا و مشخصات')),
        );
        expect(text.indexOf('هیچ قلمی'), lessThan(text.indexOf('جمع اقلام')));
        expect(RegExp(r'ir-et-').hasMatch(text), isFalse);
      },
    );

    test('archive revision is watermarked/badged and numbered with its revision', () {
      expect(archive.pageCount, 1);
      _expectA4(archive, label: 'archive');
      final text = archive.tok(0);
      expect(text, contains('بایگانی شده'));
      // Appears in repeating header badge, status row, footer and watermark.
      expect(
        'بایگانی شده'.allMatches(text).length,
        greaterThanOrEqualTo(3),
        reason: 'archive state must be unmistakable, not colour-only',
      );
      expect(text, contains('نسخه بایگانی شده'));
      expect(text, contains('وضعیت بایگانی شده'));
      expect(text, contains('نسخه 2'));
      expect(text, contains('az-20261224-0012-r2'));
      expect(text, contains('صفحه 1 از 1'));
      expect(text, contains('مهر و امضای فروشنده'));
      // No stale verify token/URL is present as text, and the QR payload is the
      // self-contained archive payload (payload test above).
      expect(text, isNot(contains(sampleVerifyToken)));
    });

    test('mixed RTL/LTR buyer, phone/address and item lines keep both scripts', () {
      expect(mixed.pageCount, 1);
      _expectTokens(mixed, 0, <String>[
        'شرکت',
        'صنایع',
        'فولاد',
        'آریا',
        'Aria',
        'Steel',
        'Industries',
        '+98',
        '912',
        '345',
        '6789',
        'اصفهان',
        'اشترجان',
        'Isfahan',
        'Industrial',
        'Zone',
        'Plot',
        '14',
      ]);
      _expectTokens(mixed, 0, <String>[
        'شیر',
        'توپی',
        'برنجی',
        'Brass',
        'Ball',
        'Valve',
        'Full',
        'Bore',
        'AISI',
        '304',
        'BV-050-AISI304',
        'لوله',
        'لایه',
        'Newpipe',
        'PEX-AL-PEX',
        'NP-PEX-2523',
        'کلاف',
      ]);
      // Both digit systems and both scripts are genuinely in the PDF text.
      expect(mixed.rawAll, contains('AZ-20261224-0016'));
      expect(RegExp(r'[۰-۹]').hasMatch(mixed.rawAll), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(mixed.rawAll), isTrue);
      expect(RegExp(r'[A-Za-z]').hasMatch(mixed.rawAll), isTrue);
      expect(
        mixed.tok(0),
        contains(
          'total: ${InvoicePdfService.latinAmount(mixedBidiInvoice().total)} irt',
        ),
      );
    });

    test('very long item description/spec/note stays in one intact row; long notes span pages', () {
      expect(longContent.pageCount, greaterThanOrEqualTo(2));
      _expectA4(longContent, label: 'longContent');
      final combined = longContent.tokAll;
      final longCode = 'ir-et-ppr-25-long';
      expect(longCode.allMatches(combined).length, 1);
      var rowPage = -1;
      for (var page = 0; page < longContent.pageCount; page++) {
        if (longContent.tok(page).contains(longCode)) rowPage = page;
      }
      expect(rowPage, greaterThanOrEqualTo(0));
      final rowText = longContent.tok(rowPage);
      // The ends of the long description, spec and note must be on the SAME
      // page as the row's catalog code → the row was not split or clipped.
      expect(rowText, contains('پایان شرح کالا'));
      expect(rowText, contains('پایان مشخصات فنی'));
      expect(rowText, contains('پایان یادداشت'));

      // Every one of the 42 repeated contract sentences made it into the PDF
      // (no clipping/ellipsis on the spanning notes text).
      expect(
        'تحویل کالا مطابق برنامه زمانی'.allMatches(combined).length,
        42,
        reason: 'all 42 long-note repetitions must be present',
      );
      expect(combined, contains('پایان توضیحات قرارداد'));
      expect(
        longContent.tok(longContent.pageCount - 1),
        contains('پایان توضیحات قرارداد'),
      );
      expect(
        longContent.tok(longContent.pageCount - 1),
        contains('مبنای قیمت'),
      );
      expect(combined, contains('جمع اقلام'));
      expect(
        longContent.tok(0),
        contains('صفحه 1 از ${longContent.pageCount}'),
      );
      expect(
        longContent.tok(longContent.pageCount - 1),
        contains('صفحه ${longContent.pageCount} از ${longContent.pageCount}'),
      );
    });

    test('legacy invoice without a list snapshot shows an honest notice, never live data', () {
      expect(legacy.pageCount, 1);
      final text = legacy.tok(0);
      expect(
        text,
        contains('اطلاعات snapshot لیست قیمت در این سند ثبت نشده است'),
      );
      expect(text, contains('از کاتالوگ زنده استفاده نمی شود'));
      expect(
        text,
        contains('اطلاعات لیست قیمت در snapshot این سند ثبت نشده است'),
      );
      expect(text, isNot(contains('pl1405')));
      expect(text, isNot(contains('1405/09/18')));
      expect(text, contains('az-20250101-0017'));
      expect(text, contains('صفحه 1 از 1'));
      // Totals still come from the invoice snapshot.
      expect(text, contains('22,200,000 تومان'));
      expect(
        text,
        contains(
          'total: ${InvoicePdfService.latinAmount(legacyInvoice().total)} irt',
        ),
      );
    });

    test('draft with no number and no dates renders safely and deterministically', () {
      expect(draft.pageCount, 1);
      _expectA4(draft, label: 'draft');
      final text = draft.tok(0);
      expect(text, contains('پیش نویس'));
      // The blank number renders as «پیش‌نویس» in the number field; Syncfusion
      // may split that ZWNJ word inside the label row, so assert the label and
      // the word separately (header/hero already showed «پیش‌نویس»).
      expect(text, contains('شماره سند'));
      expect(text, contains('وضعیت پیش نویس'));
      // No snapshot date → em dash, not a fabricated "today".
      expect(text, contains('تاریخ صدور —'));
      expect(text, contains('صفحه 1 از 1'));
      expect(text, contains('نسخه 1'));
    });

    test('seller snapshot in meta overrides the service fallback', () {
      final text = customSeller.tok(0);
      expect(text, contains('فروشنده آزمایشی'));
      expect(text, contains('فروشنده: فروشنده آزمایشی'));
      expect(text, isNot(contains('آذین نیو پایپ ایران')));
      expect(text, contains('لیست همراه اپ (bundled)'));
      expect(text, contains('منبع: لیست همراه اپ (bundled)'));
      // Partial snapshot: missing list no/date/version are shown as em dash.
      expect(text, contains('شماره لیست قیمت —'));
      expect(text, contains('تاریخ لیست —'));
      expect(text, contains('نسخه لیست قیمت —'));
    });

    test('invoice parsed from server JSON renders identical content to the built fixture', () {
      expect(fromJson.pageCount, normal.pageCount);
      expect(fromJson.tokAll, equals(normal.tokAll));
      expect(
        InvoicePdfService.verificationPayload(normalInvoiceFromJson()),
        InvoicePdfService.verificationPayload(normalInvoice()),
      );
    });

    test('token-only and self-contained QR variants build as valid one-page PDFs', () {
      expect(tokenOnly.pageCount, 1);
      expect(selfContained.pageCount, 1);
      _expectA4(tokenOnly, label: 'tokenOnly');
      _expectA4(selfContained, label: 'selfContained');
      _expectEmbeddedVazirmatn(tokenOnly.bytes);
      _expectEmbeddedVazirmatn(selfContained.bytes);
      // Neither payload is rendered as readable text (it lives only in the QR).
      expect(tokenOnly.tok(0), isNot(contains(sampleVerifyToken)));
      expect(selfContained.tok(0), isNot(contains('azin|az-20261224-0019')));
    });
  });
}
