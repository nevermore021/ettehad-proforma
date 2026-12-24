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
    _mobileController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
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

  Future<void> _requestCode({bool resend = false}) async {
    FocusScope.of(context).unfocus();
    final mobile = normalizeMobile(_mobileController.text);
    if (!isValidIranianMobile(mobile)) {
      setState(
        () => _error = 'شماره موبایل را درست وارد کنید؛ نمونه: ۰۹۱۲۱۲۳۴۵۶۷',
      );
      return;
    }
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _codeFocus.requestFocus();
      });
      if (resend) {
        showAppSnack(context, 'کد تازه برای مدیر سایت ارسال شد.');
      }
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
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: AppBackground(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 22 + bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 40,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (constraints.maxHeight > 700)
                        const SizedBox(height: 18),
                      const Center(child: AppLogo(size: 86, glow: true)),
                      const SizedBox(height: 14),
                      Text(
                        'پیش‌فاکتور',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.displayMedium
                            ?.copyWith(
                              fontSize: 29,
                              fontWeight: FontWeight.w800,
                              color: AppColors.white,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'سامانه هوشمند قیمت و صدور پیش‌فاکتور',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.silver, fontSize: 12),
                      ),
                      const SizedBox(height: 24),
                      if (appState.offline)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: InfoBanner(
                            message: 'در حال حاضر اتصال به سرور برقرار نیست. برای ورود، اینترنت خود را بررسی کنید.',
                            icon: Icons.wifi_off_rounded,
                            color: AppColors.warning,
                          ),
                        ),
                      GlassCard(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                        borderColor: AppColors.borderStrong,
                        color: AppColors.surface.withValues(alpha: 0.9),
                        child: Form(
                          key: _formKey,
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: _codeStep
                                ? _buildCodeStep(context)
                                : _buildMobileStep(context),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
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
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.textLow,
                                    fontSize: 10.2,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileStep(BuildContext context) {
    return Column(
      key: const ValueKey('mobile-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
        const SizedBox(height: 12),
        Text(
          'ورود یا ثبت‌نام',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: 20, color: AppColors.white),
        ),
        const SizedBox(height: 5),
        Text(
          'شماره موبایل خود را وارد کنید. حساب شما فقط با همین شماره ساخته می‌شود.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.textMid, height: 1.7),
        ),
        const SizedBox(height: 16),
        TextFormField(
          key: const Key('auth-mobile-field'),
          controller: _mobileController,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          maxLength: 13,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩+\-\s]')),
            _PersianDigitsFormatter(),
          ],
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 17,
            letterSpacing: 1.6,
            color: AppColors.white,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '۰۹۱۲۱۲۳۴۵۶۷',
            prefixIcon: const Padding(
              padding: EdgeInsets.only(right: 14, left: 6),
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
          const SizedBox(height: 10),
          InlineError(message: _error!),
        ],
        const SizedBox(height: 16),
        GradientButton(
          key: const Key('auth-request-button'),
          label: 'دریافت کد تأیید',
          icon: Icons.sms_outlined,
          loading: _sending,
          onPressed: _sending ? null : _requestCode,
        ),
        const SizedBox(height: 14),
        InfoBanner(
          message: 'کد تأیید ۶ رقمی و یک‌بارمصرف است. این کد برای مدیر سایت ارسال می‌شود و پس از دریافت از پشتیبانی، آن را وارد می‌کنید.',
          icon: Icons.admin_panel_settings_outlined,
          color: AppColors.gold,
          background: AppColors.gold.withValues(alpha: 0.07),
        ),
      ],
    );
  }

  Widget _buildCodeStep(BuildContext context) {
    return Column(
      key: const ValueKey('code-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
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
            const Spacer(),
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
        const SizedBox(height: 12),
        Text(
          'کد تأیید را وارد کنید',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: 20, color: AppColors.white),
        ),
        const SizedBox(height: 6),
        RichText(
          textDirection: TextDirection.rtl,
          text: TextSpan(
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textMid, height: 1.75),
            children: [
              const TextSpan(
                text: 'کد ۶ رقمی برای مدیر سایت ارسال شد. پس از دریافت کد برای شماره ',
              ),
              TextSpan(
                text: faDigits(_mobile),
                style: const TextStyle(
                  color: AppColors.blue300,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const TextSpan(text: '، آن را اینجا وارد کنید.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('auth-code-field'),
          controller: _codeController,
          focusNode: _codeFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLength: 6,
          autofocus: false,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
            _PersianDigitsFormatter(),
            LengthLimitingTextInputFormatter(6),
          ],
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 30,
            letterSpacing: 14,
            fontWeight: FontWeight.w800,
            color: AppColors.white,
            height: 1.35,
          ),
          decoration: const InputDecoration(
            counterText: '',
            hintText: '••••••',
            hintStyle: TextStyle(
              letterSpacing: 10,
              color: AppColors.textLow,
              fontSize: 24,
              fontFamily: 'Vazirmatn',
            ),
            contentPadding: EdgeInsets.symmetric(vertical: 15, horizontal: 10),
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _verify(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          InlineError(message: _error!),
        ],
        const SizedBox(height: 16),
        GradientButton(
          key: const Key('auth-verify-button'),
          label: 'تأیید و ورود',
          icon: Icons.login_rounded,
          loading: _verifying,
          onPressed: _verifying ? null : _verify,
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_remaining > 0)
              Text(
                'ارسال دوباره کد تا ${faDigits(_remaining)} ثانیه دیگر',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textMid, fontSize: 11),
              )
            else
              TextButton.icon(
                key: const Key('auth-resend-button'),
                onPressed: _sending ? null : () => _requestCode(resend: true),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: Text(_sending ? 'در حال ارسال…' : 'ارسال دوباره کد'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.blue300,
                  textStyle: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        InfoBanner(
          message: 'کد را از مدیر سایت / پشتیبانی دریافت کنید. کد یک‌بارمصرف است و پس از چند تلاش ناموفق یا پایان زمان اعتبار، باطل می‌شود.',
          icon: Icons.support_agent_rounded,
          color: AppColors.info,
        ),
      ],
    );
  }
}
