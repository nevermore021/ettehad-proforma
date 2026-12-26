import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/size_engine.dart';
import '../../core/providers.dart';
import '../../core/state/app_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';

/// Opens a sheet to register an off-catalog size as a «سایز سفارشی».
/// Returns the created custom-size id on success.
Future<int?> showCustomSizeSheet(
  BuildContext context, {
  required SizeQuery parsed,
  required String originalInput,
}) async {
  final id = await showAppSheet<int>(
    context,
    _CustomSizeSheet(parsed: parsed, originalInput: originalInput),
  );
  if (id != null && context.mounted) {
    showAppSnack(
      context,
      'سایز سفارشی با شماره ${faDigits(id)} برای بررسی مدیر ثبت شد.',
      success: true,
    );
  }
  return id;
}

class _CustomSizeSheet extends ConsumerStatefulWidget {
  const _CustomSizeSheet({required this.parsed, required this.originalInput});

  final SizeQuery parsed;
  final String originalInput;

  @override
  ConsumerState<_CustomSizeSheet> createState() => _CustomSizeSheetState();
}

class _CustomSizeSheetState extends ConsumerState<_CustomSizeSheet> {
  final TextEditingController _note = TextEditingController();
  final TextEditingController _spec = TextEditingController();
  final TextEditingController _source = TextEditingController();
  int? _selectedCandidate;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _spec.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final note = _note.text.trim();
    if (note.isEmpty) {
      setState(() => _error = 'توضیح سایز سفارشی الزامی است.');
      return;
    }
    final custom = CustomSize.fromQuery(
      widget.parsed,
      selectedCandidateIndex: _selectedCandidate,
      note: note,
      spec: _spec.text.trim(),
      sourceReference: _source.text.trim(),
    );
    final errors = custom.validate();
    if (errors.isNotEmpty) {
      setState(() => _error = errors.first);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(appControllerProvider.notifier)
          .submitCustomSize(custom);
      if (!mounted) return;
      Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = widget.parsed;
    final candidates = parsed.candidates;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'ثبت سایز سفارشی (خارج از لیست)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            'سایز اصلی: ${widget.originalInput}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (parsed.ambiguous && candidates.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'خوانش درست را انتخاب کنید (بدون حدس خودکار):',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < candidates.length; i++)
                  ChoiceChip(
                    label: Text(
                      candidates[i].reason.isEmpty
                          ? candidates[i].key
                          : candidates[i].reason,
                    ),
                    selected: _selectedCandidate == i,
                    onSelected: (_) => setState(() => _selectedCandidate = i),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('custom-size-note'),
            controller: _note,
            enabled: !_busy,
            maxLines: 3,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'توضیح سایز و دلیل خارج از لیست (الزامی)',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('custom-size-spec'),
            controller: _spec,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'مشخصات (اختیاری)'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('custom-size-source'),
            controller: _source,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'مرجع (عکس/فایل/لینک) (اختیاری)',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('custom-size-submit'),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'در حال ثبت…' : 'ثبت برای بررسی مدیر'),
          ),
        ],
      ),
    );
  }
}
