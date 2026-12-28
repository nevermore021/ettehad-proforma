import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class _PersianDigitsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalized = normalizeDigits(newValue.text);
    return newValue.copyWith(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
  }
}

/// Phone + one-time-code sign-in screen.
///
/// Layout rules (v2):
/// * The background's top safe area is applied by [AppBackground]; this
///   screen adds the bottom safe area explicitly and lets the Scaffold resize
///   for the keyboard (`resizeToAvoidBottomInset: true`).
/// * Content lives in ONE scroll view. On tall screens it is vertically
///   centered inside a safe minimum height; on short screens / with a large
///   keyboard it scrolls instead of overflowing or drawing under system bars.
/// * All spacing/type tokens come from the shared design system; compact
///   spacing is selected only from real available height (never hard-coded
///   device sizes).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mobileController = TextEditingController();
  final _codeController = TextEditingController();
  final _codeFocus = FocusNode();
  final _scrollController = ScrollController();
  Timer? _timer;
  int _remaining = 0;
  bool _sending = false;
  bool _verifying = false;
  bool _codeStep = false;
  OtpStart? _otp;
  String? _error;
  String _mobile = '';

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    _mobileController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    if (seconds <= 0) {
      setState(() => _remaining = 0);
      return;
    }
    setState(() => _remaining = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_remaining <= 1) {
        timer.cancel();
        setState(() => _remaining = 0);
      } else {
        setState(() => _remaining--);
      }
    });
  }

  /// Brings the primary action into view once the keyboard has finished
  /// resizing the viewport (short phones otherwise keep it below the fold).
  void _revealActionAfterKeyboard() {
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.maxScrollExtent <= position.pixels) return;
      _scrollController.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _requestCode({bool resend = false}) async {
    FocusScope.of(context).unfocus();
    final mobile = normalizeMobile(_mobileController.text);
    if (!isValidIranianMobile(mobile)) {
      setState(
        () => _error = 'شماره موبایل را درست وارد کنید؛ نمونه: ۰۹۱۲۱۲۳۴۵۶۷',
      );
      return;
    }
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(appControllerProvider.notifier)
          .requestCode(mobile);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _mobile = mobile;
        _otp = result;
        _codeStep = true;
        _codeController.clear();
      });
      _startCooldown(
        result.expiresIn >= 120 ? 90 : (result.expiresIn < 30 ? 30 : 60),
      );
      showAppSnack(context, result.message);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _codeFocus.requestFocus();
        _revealActionAfterKeyboard();
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error.message;
      });
      if (error.retryAfter != null) {
        _startCooldown(error.retryAfter!.inSeconds.clamp(15, 900));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'ارسال درخواست ممکن نشد؛ اتصال اینترنت را بررسی کنید.';
      });
    }
  }

  Future<void> _verify() async {
    FocusScope.of(context).unfocus();
    final code = normalizeDigits(_codeController.text)
        .replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'کد تأیید ۶ رقمی است؛ همه ارقام را وارد کنید.');
      return;
    }
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      await ref.read(appControllerProvider.notifier).verifyCode(_mobile, code);
      if (!mounted) return;
      setState(() => _verifying = false);
      // RootGate swaps to the home shell when the user is set.
      showAppSnack(
        context,
        'خوش آمدید؛ ورود با موفقیت انجام شد.',
        success: true,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = error.message;
      });
      if (error.statusCode == 410 || error.code.contains('expired')) {
        _startCooldown(0);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = 'تأیید کد ممکن نشد؛ کمی بعد دوباره تلاش کنید.';
      });
    }
  }

  void _changeNumber() {
    _timer?.cancel();
    setState(() {
      _codeStep = false;
      _codeController.clear();
      _otp = null;
      _error = null;
      _remaining = 0;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    // AppBackground already consumed the top inset; bottom is handled here.
    return Scaffold(
      key: const Key('auth-screen'),
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          top: false,
          bottom: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 640;
              final topPad = compact ? 8.0 : 14.0;
              final bottomPad = compact ? 12.0 : 18.0;
              final minContentHeight =
                  (constraints.maxHeight - topPad - bottomPad).clamp(
                    0.0,
                    double.infinity,
                  );
              return SingleChildScrollView(
                key: const Key('auth-scroll'),
                controller: _scrollController,
                physics: const ClampingScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(20, topPad, 20, bottomPad),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minContentHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Center(
                            child: AppLogo(size: compact ? 68 : 84, glow: true),
                          ),
                          SizedBox(height: compact ? 8 : 12),
                          Semantics(
                            header: true,
                            child: Text(
                              'پیش‌فاکتور',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.displayMedium
                                  ?.copyWith(
                                    fontSize: compact ? 25 : 28,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.white,
                                    height: 1.25,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'سامانه هوشمند قیمت و صدور پیش‌فاکتور',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppColors.silver,
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                          ),
                          SizedBox(height: compact ? 14 : 20),
                          if (appState.offline)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: InfoBanner(
                                message: 'در حال حاضر اتصال به سرور برقرار نیست. برای ورود، اینترنت خود را بررسی کنید.',
                                icon: Icons.wifi_off_rounded,
                                color: AppColors.warning,
                              ),
                            ),
                          GlassCard(
                            padding: EdgeInsets.all(compact ? 15 : 18),
                            borderColor: AppColors.borderStrong,
                            color: AppColors.surface.withValues(alpha: 0.9),
                            child: Form(
                              key: _formKey,
                              child: AnimatedSize(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.topCenter,
                                child: _codeStep
                                    ? _buildCodeStep(context, compact: compact)
                                    : _buildMobileStep(
                                        context,
                                        compact: compact,
                                      ),
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 10 : 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.lock_outline_rounded,
                                size: 13,
                                color: AppColors.textLow,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  'ورود امن فقط با شماره موبایل؛ بدون ایمیل و رمز عبور',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: AppColors.textLow,
                                        fontSize: 10.5,
                                        height: 1.5,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: TextButton.icon(
                              key: const Key('auth-report-issue'),
                              onPressed: _sending || _verifying
                                  ? null
                                  : () => showReportIssueSheet(
                                      context,
                                      page: '/auth',
                                    ),
                              icon: const Icon(
                                Icons.bug_report_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                'گزارش مشکل در ورود',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.blue300,
                                minimumSize: const Size(44, 36),
                                tapTargetSize: MaterialTapTargetSize.padded,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMobileStep(BuildContext context, {required bool compact}) {
    return Column(
      key: const ValueKey('mobile-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.blue500.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'گام ۱ از ۲',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.blue300,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Spacer(),
            const Icon(
              Icons.verified_user_outlined,
              size: 18,
              color: AppColors.gold,
            ),
          ],
        ),
        SizedBox(height: compact ? 8 : 12),
        Semantics(
          header: true,
          child: Text(
            'ورود یا ثبت‌نام',
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontSize: 20, color: AppColors.white, height: 1.35),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'شماره موبایل خود را وارد کنید. حساب شما فقط با همین شماره ساخته می‌شود.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.textMid, height: 1.65),
        ),
        SizedBox(height: compact ? 10 : 14),
        TextFormField(
          key: const Key('auth-mobile-field'),
          controller: _mobileController,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          autofillHints: const [AutofillHints.telephoneNumber],
          maxLength: 13,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩+\-\s]')),
            _PersianDigitsFormatter(),
          ],
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 17,
            letterSpacing: 1.4,
            color: AppColors.white,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '۰۹۱۲۱۲۳۴۵۶۷',
            prefixIcon: const Padding(
              padding: EdgeInsetsDirectional.only(start: 14, end: 6),
              child: Icon(Icons.phone_iphone_rounded, color: AppColors.blue300),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 46),
            suffixText: 'موبایل',
            suffixStyle: const TextStyle(
              fontFamily: 'Vazirmatn',
              color: AppColors.textLow,
              fontSize: 11,
            ),
            helperText: 'شماره را با ۰۹ آغاز کنید؛ مثال: ۰۹۱۲۱۲۳۴۵۶۷',
            helperStyle: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10.5,
              color: AppColors.textLow,
            ),
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onFieldSubmitted: (_) => _requestCode(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          InlineError(message: _error!),
        ],
        SizedBox(height: compact ? 10 : 14),
        GradientButton(
          key: const Key('auth-request-button'),
          label: 'دریافت کد تأیید',
          icon: Icons.sms_outlined,
          loading: _sending,
          onPressed: _sending ? null : _requestCode,
        ),
        SizedBox(height: compact ? 9 : 12),
        InfoBanner(
          message: 'کد ۶ رقمی یک‌بارمصرف است؛ به ایمیل مدیر و تلگرام پشتیبانی ارسال می‌شود و برای پیگیری در پنل مدیر هم ثبت می‌گردد. اگر پیام را ندیدید، از پشتیبانی بخواهید.',
          icon: Icons.mark_email_read_outlined,
          color: AppColors.gold,
          background: AppColors.gold.withValues(alpha: 0.07),
        ),
      ],
    );
  }

  Widget _buildCodeStep(BuildContext context, {required bool compact}) {
    final otp = _otp;
    final channels = <String>[];
    if (otp?.emailSent ?? false) channels.add('ایمیل مدیر');
    if (otp?.telegramSent ?? false) channels.add('تلگرام');
    final sentTo = channels.isEmpty ? 'پنل مدیر سایت' : channels.join(' و ');
    return Column(
      key: const ValueKey('code-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 6,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.gold.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'گام ۲ از ۲',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.gold,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SoftButton(
              key: const Key('auth-change-mobile'),
              label: 'ویرایش شماره',
              icon: Icons.edit_outlined,
              expand: false,
              height: 36,
              onPressed: _verifying ? null : _changeNumber,
            ),
          ],
        ),
        SizedBox(height: compact ? 8 : 10),
        Semantics(
          header: true,
          child: Text(
            'کد تأیید را وارد کنید',
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontSize: 20, color: AppColors.white, height: 1.35),
          ),
        ),
        const SizedBox(height: 5),
        RichText(
          textDirection: TextDirection.rtl,
          text: TextSpan(
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textMid, height: 1.7),
            children: [
              TextSpan(
                text:
                    'کد ۶ رقمی به $sentTo ارسال شد. کد دریافت‌شده برای شماره ',
              ),
              TextSpan(
                text: faDigits(_mobile),
                style: const TextStyle(
                  color: AppColors.blue300,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const TextSpan(text: ' را اینجا وارد کنید.'),
            ],
          ),
        ),
        SizedBox(height: compact ? 10 : 14),
        TextField(
          key: const Key('auth-code-field'),
          controller: _codeController,
          focusNode: _codeFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          autofillHints: const [AutofillHints.oneTimeCode],
          maxLength: 6,
          autofocus: false,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
            _PersianDigitsFormatter(),
            LengthLimitingTextInputFormatter(6),
          ],
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 28,
            letterSpacing: 12,
            fontWeight: FontWeight.w800,
            color: AppColors.white,
            height: 1.3,
          ),
          decoration: const InputDecoration(
            counterText: '',
            hintText: '••••••',
            hintStyle: TextStyle(
              letterSpacing: 9,
              color: AppColors.textLow,
              fontSize: 23,
              fontFamily: 'Vazirmatn',
            ),
            contentPadding: EdgeInsets.symmetric(vertical: 13, horizontal: 10),
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _verify(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          InlineError(message: _error!),
        ],
        SizedBox(height: compact ? 10 : 14),
        GradientButton(
          key: const Key('auth-verify-button'),
          label: 'تأیید و ورود',
          icon: Icons.login_rounded,
          loading: _verifying,
          onPressed: _verifying ? null : _verify,
        ),
        SizedBox(height: compact ? 6 : 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: _remaining > 0
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'ارسال دوباره کد تا ${faDigits(_remaining)} ثانیه دیگر',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textMid,
                          fontSize: 11.5,
                        ),
                      ),
                    )
                  : TextButton.icon(
                      key: const Key('auth-resend-button'),
                      onPressed: _sending
                          ? null
                          : () => _requestCode(resend: true),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(
                        _sending ? 'در حال ارسال…' : 'ارسال دوباره کد',
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.blue300,
                        minimumSize: const Size(44, 40),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        textStyle: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
            ),
          ],
        ),
        SizedBox(height: compact ? 4 : 6),
        InfoBanner(
          message: 'کد یک‌بارمصرف است و پس از چند تلاش ناموفق یا پایان زمان اعتبار، باطل می‌شود. اگر کد را دریافت نکردید، ابتدا پوشه هرزنامه (Spam) ایمیل را بررسی کنید یا دوباره درخواست دهید.',
          icon: Icons.support_agent_rounded,
          color: AppColors.info,
        ),
      ],
    );
  }
}
