import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class LeadScreen extends ConsumerStatefulWidget {
  const LeadScreen({super.key, this.initialBrand});
  final Brand? initialBrand;

  @override
  ConsumerState<LeadScreen> createState() => _LeadScreenState();
}

class _LeadScreenState extends ConsumerState<LeadScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mobileController = TextEditingController();
  final _nameController = TextEditingController();
  final _noteController = TextEditingController();
  late String _brandSlug;
  LeadChannel _channel = LeadChannel.sms;
  bool _consent = false;
  bool _submitting = false;
  LeadResult? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appControllerProvider);
    final user = state.user;
    if (user != null) {
      _mobileController.text = normalizeDigits(user.mobile);
      _nameController.text = user.name;
    }
    final preferred = widget.initialBrand?.slug ?? state.selectedBrand;
    _brandSlug = preferred.isNotEmpty ? preferred : '';
  }

  @override
  void dispose() {
    _mobileController.dispose();
    _nameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // `_submitting` disables the button, but two taps dispatched before the
    // rebuild still invoke this method. Ignore the second one so the sales
    // team never receives a duplicate contact request.
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final state = ref.read(appControllerProvider);
    final brand = state.brands.where((b) => b.slug == _brandSlug).firstOrNull;
    try {
      final result = await ref
          .read(appControllerProvider.notifier)
          .submitLead(
            LeadDraft(
              mobile: normalizeMobile(_mobileController.text),
              name: _nameController.text.trim(),
              brandId: _brandSlug,
              brandName: brand?.name ?? '',
              channel: _channel,
              note: _noteController.text.trim(),
              consent: _consent,
            ),
          );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _result = result;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error =
            'ثبت درخواست ممکن نشد؛ اتصال اینترنت را بررسی و دوباره تلاش کنید.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    return Scaffold(
      backgroundColor: AppColors.navy900,
      appBar: AppBar(
        backgroundColor: AppColors.navy900,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'بازگشت',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_forward_rounded,
            color: AppColors.silverBright,
          ),
        ),
        title: Text(
          _result == null ? 'دریافت لیست قیمت و مشاوره' : 'درخواست ثبت شد',
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: const [ReportIssueAction(page: '/lead')],
      ),
      body: AppBackground(
        child: _result != null
            ? _buildSuccess(context, _result!)
            : _buildForm(context, state),
      ),
    );
  }

  Widget _buildForm(BuildContext context, AppState state) {
    final brands = state.brands;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        GlassCard(
          padding: const EdgeInsets.all(15),
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF25304A), Color(0xFF121B2D)],
          ),
          borderColor: AppColors.gold.withValues(alpha: 0.28),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBadge(
                icon: Icons.support_agent_rounded,
                color: AppColors.gold,
                size: 46,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'لیست قیمت رسمی را از ما بخواهید',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontSize: 14.5, color: Colors.white),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'شماره خود را ثبت کنید تا کارشناسان فروش آذین نیو پایپ ایران برای ارسال لیست قیمت، استعلام کالا یا مشاوره فنی با شما تماس بگیرند.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10.8,
                        height: 1.8,
                        color: AppColors.silver,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: const EdgeInsets.all(15),
          radius: 22,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اطلاعات تماس',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 12.8),
                ),
                const SizedBox(height: 11),
                TextFormField(
                  key: const Key('lead-mobile'),
                  controller: _mobileController,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[0-9۰-۹٠-٩+\-\s]'),
                    ),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'شماره موبایل *',
                    hintText: '۰۹۱۲۱۲۳۴۵۶۷',
                    prefixIcon: Icon(
                      Icons.phone_iphone_rounded,
                      color: AppColors.textMid,
                    ),
                  ),
                  validator: (value) {
                    if (!isValidIranianMobile(normalizeMobile(value ?? ''))) {
                      return 'شماره موبایل معتبر وارد کنید (مثال: ۰۹۱۲۱۲۳۴۵۶۷)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('lead-name'),
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'نام و نام خانوادگی (اختیاری)',
                    hintText: 'مثلاً محسن فتحی',
                    prefixIcon: Icon(
                      Icons.person_outline_rounded,
                      color: AppColors.textMid,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: const Key('lead-brand'),
                  value: brands.any((b) => b.slug == _brandSlug)
                      ? _brandSlug
                      : '',
                  isExpanded: true,
                  dropdownColor: AppColors.surfaceHigher,
                  icon: const Icon(Icons.expand_more_rounded),
                  decoration: const InputDecoration(
                    labelText: 'برند موردنظر',
                    prefixIcon: Icon(
                      Icons.sell_outlined,
                      color: AppColors.textMid,
                    ),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text(
                        'همه برندها / مشاوره عمومی',
                        style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12),
                      ),
                    ),
                    ...brands.map(
                      (brand) => DropdownMenuItem(
                        value: brand.slug,
                        child: Text(
                          brand.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _brandSlug = value ?? ''),
                ),
                const SizedBox(height: 14),
                Text(
                  'روش دریافت ترجیحی',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 12.8),
                ),
                const SizedBox(height: 3),
                Text(
                  'این گزینه ترجیح شما را ثبت می‌کند؛ ارسال خودکار پیام فقط پس از تنظیم سرویس‌دهنده در پنل مدیریت فعال می‌شود.',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: AppColors.textLow,
                    height: 1.65,
                  ),
                ),
                const SizedBox(height: 8),
                ...LeadChannel.values.map((channel) {
                  final selected = _channel == channel;
                  // Custom radio row: expose the chosen channel and the
                  // mutually-exclusive group to assistive tech.
                  return Semantics(
                    button: true,
                    selected: selected,
                    inMutuallyExclusiveGroup: true,
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Material(
                        color: selected
                            ? AppColors.blue500.withValues(alpha: 0.1)
                            : Colors.white.withValues(alpha: 0.025),
                        borderRadius: BorderRadius.circular(13),
                        child: InkWell(
                          key: Key('lead-channel-${channel.value}'),
                          onTap: () => setState(() => _channel = channel),
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: selected
                                    ? AppColors.blue400.withValues(alpha: 0.55)
                                    : AppColors.border,
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  channel == LeadChannel.sms
                                      ? Icons.sms_outlined
                                      : channel == LeadChannel.whatsapp
                                      ? Icons.chat_outlined
                                      : Icons.smart_toy_outlined,
                                  size: 19,
                                  color: selected
                                      ? AppColors.blue300
                                      : AppColors.textMid,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        channel.label,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontSize: 11.8,
                                              color: selected
                                                  ? AppColors.white
                                                  : AppColors.silverBright,
                                            ),
                                      ),
                                      Text(
                                        channel.hint,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              fontSize: 10.5,
                                              color: AppColors.textLow,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  size: 20,
                                  color: selected
                                      ? AppColors.blue300
                                      : AppColors.textLow,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 5),
                TextFormField(
                  key: const Key('lead-note'),
                  controller: _noteController,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'توضیحات (اختیاری)',
                    hintText:
                        'کالاهای موردنیاز، سایزها یا سؤال فنی خود را بنویسید…',
                    alignLabelWithHint: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 6),
                Material(
                  color: Colors.transparent,
                  child: CheckboxListTile(
                    key: const Key('lead-consent'),
                    value: _consent,
                    onChanged: (value) =>
                        setState(() => _consent = value ?? false),
                    activeColor: AppColors.blue400,
                    checkColor: Colors.white,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(
                      'موافقم لیست قیمت، پیشنهادهای ویژه و اطلاعات محصولات برای من ارسال شود.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontSize: 10.6, height: 1.65),
                    ),
                  ),
                ),
                Text(
                  'این رضایت اختیاری و جدا از ثبت درخواست است و می‌توانید بعداً آن را لغو کنید.',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: AppColors.textLow,
                    height: 1.6,
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  InlineError(message: _error!),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  key: const Key('lead-submit'),
                  label: 'ثبت درخواست',
                  icon: Icons.send_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
                const SizedBox(height: 8),
                Text(
                  'اطلاعات شما فقط برای پاسخ به همین درخواست در پنل مدیریت ذخیره می‌شود و در اختیار اشخاص غیرمرتبط قرار نمی‌گیرد.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: AppColors.textLow,
                    height: 1.65,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccess(BuildContext context, LeadResult result) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 18),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.success.withValues(alpha: 0.12),
              border: Border.all(
                color: AppColors.success.withValues(alpha: 0.4),
                width: 1.2,
              ),
            ),
            child: const Icon(
              Icons.check_rounded,
              color: AppColors.success,
              size: 44,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'درخواست شما ثبت شد',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 19),
        ),
        const SizedBox(height: 8),
        Text(
          result.message.trim().isEmpty
              ? 'درخواست شما در صف بررسی کارشناسان قرار گرفت. پس از بررسی، برای هماهنگی با شما تماس گرفته می‌شود.'
              : result.message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(height: 1.85, fontSize: 11.7),
        ),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _SuccessRow(
                label: 'شماره پیگیری',
                value: '#${faDigits(result.id)}',
              ),
              const SizedBox(height: 7),
              _SuccessRow(
                label: 'وضعیت',
                value: 'در انتظار بررسی کارشناس',
                valueColor: AppColors.goldText,
              ),
              const SizedBox(height: 7),
              const _SuccessRow(
                label: 'ارسال پیام',
                value: 'هنوز ارسال نشده — در انتظار بررسی',
                valueColor: AppColors.warning,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoBanner(
          message: 'این درخواست در پنل مدیریت ثبت شد و هیچ پیامک، واتساپ یا پیام بله‌ای به‌صورت خودکار ارسال نشده است. ارسال خودکار تنها پس از تنظیم سرویس‌دهنده در پنل سایت فعال می‌شود؛ تا آن زمان کارشناسان به‌صورت دستی با شما هماهنگ می‌کنند.',
          icon: Icons.info_outline_rounded,
          color: AppColors.info,
        ),
        const SizedBox(height: 14),
        GradientButton(
          label: 'بازگشت',
          icon: Icons.arrow_forward_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _result = null;
            _noteController.clear();
            _consent = false;
          }),
          child: const Text('ثبت درخواست دیگر'),
        ),
      ],
    );
  }
}

class _SuccessRow extends StatelessWidget {
  const _SuccessRow({
    required this.label,
    required this.value,
    this.valueColor,
  });
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 11.2,
              color: valueColor ?? AppColors.silverBright,
              fontWeight: FontWeight.w600,
              height: 1.6,
            ),
          ),
        ),
      ],
    );
  }
}
