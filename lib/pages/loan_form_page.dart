import 'package:flutter/material.dart';
import 'package:persian_datetime_picker/persian_datetime_picker.dart';

import '../models/loan.dart';
import '../models/repeat_unit.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../services/settings_service.dart';
import '../utils/amount_input_formatter.dart';
import '../utils/jalali_utils.dart';

/// فرم ثبت وام جدید یا ویرایش وام موجود
class LoanFormPage extends StatefulWidget {
  final Loan? loan;

  const LoanFormPage({super.key, this.loan});

  @override
  State<LoanFormPage> createState() => _LoanFormPageState();
}

class _LoanFormPageState extends State<LoanFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _bankController = TextEditingController();
  final _amountController = TextEditingController();
  final _totalAmountController = TextEditingController();
  final _countController = TextEditingController();
  final _repeatCountController = TextEditingController(text: '1');
  final _descriptionController = TextEditingController();

  late Jalali _startDate;
  RepeatUnit _repeatUnit = RepeatUnit.month;
  bool _saving = false;

  /// یادآوری نوتیفیکیشن این وام و ساعت آن
  bool _notifyEnabled = true;
  int _notifyHour = Loan.defaultNotifyHour;
  int _notifyMinute = Loan.defaultNotifyMinute;

  /// روز نمایش یادآوری نسبت به روز سررسید (۰: روز قسط، ۱: یک روز قبل)
  int _notifyDaysBefore = 0;

  /// وضعیت «کلید اصلی» نوتیفیکیشن‌ها در صفحه تنظیمات (فقط برای نمایش هشدار)
  bool _globalNotificationsEnabled = true;

  bool get _isEditing => widget.loan != null;

  @override
  void initState() {
    super.initState();
    _globalNotificationsEnabled =
        SettingsService.instance.notificationsEnabled;
    final loan = widget.loan;
    if (loan != null) {
      _nameController.text = loan.name;
      _bankController.text = loan.bank;
      if (loan.totalAmount != null) {
        _totalAmountController.text = AmountInputFormatter.format(
          loan.totalAmount!.round().toString(),
        );
      }
      if (loan.amount != null) {
        _amountController.text = AmountInputFormatter.format(
          loan.amount!.round().toString(),
        );
      }
      _countController.text = loan.installmentCount.toString();
      _repeatCountController.text =
          '${loan.repeatCount < 1 ? 1 : loan.repeatCount}';
      _repeatUnit = loan.repeatUnit;
      _descriptionController.text = loan.description ?? '';
      _startDate = loan.startJalali;
      _notifyEnabled = loan.notifyEnabled;
      _notifyHour = loan.notifyHour;
      _notifyMinute = loan.notifyMinute;
      _notifyDaysBefore = loan.notifyDaysBefore;
    } else {
      _startDate = Jalali.now();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bankController.dispose();
    _amountController.dispose();
    _totalAmountController.dispose();
    _countController.dispose();
    _repeatCountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate() async {
    // نام ماه و سال شمسی نمایش داده می‌شود (مثل «شهریور ۱۴۰۵»)؛ این کار با
    // delegateهای PersianMaterialLocalizations که در main.dart تنظیم شده
    // انجام می‌شود.
    final picked = await showPersianDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: Jalali(1390, 1, 1),
      lastDate: Jalali(1450, 1, 1),
    );
    if (picked != null) {
      setState(() => _startDate = picked);
    }
  }

  /// انتخاب ساعت یادآوری اقساط همین وام
  Future<void> _pickNotifyTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _notifyHour, minute: _notifyMinute),
    );
    if (picked == null) return;
    setState(() {
      _notifyHour = picked.hour;
      _notifyMinute = picked.minute;
    });
  }

  /// پارس مبلغ با پشتیبانی از ارقام فارسی و جداکننده هزارگان
  double? _parseAmount(String raw) {
    final cleaned = JalaliUtils.toEnglishDigits(raw).replaceAll(
      RegExp(r'[,\u060C\u066C\s]'),
      '',
    );
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final name = _nameController.text.trim();

    // بررسی یکتا بودن نام وام
    final duplicate = await DatabaseService.instance.getLoanByName(name);
    if (duplicate != null && duplicate.id != widget.loan?.id) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('این نام قبلاً ثبت شده است؛ نام دیگری انتخاب کنید'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final count =
        int.parse(JalaliUtils.toEnglishDigits(_countController.text.trim()));
    final repeatCount = int.parse(
      JalaliUtils.toEnglishDigits(_repeatCountController.text.trim()),
    );
    final amount = _parseAmount(_amountController.text);
    final totalAmount = _parseAmount(_totalAmountController.text);
    final description = _descriptionController.text.trim();

    final loan = Loan(
      id: widget.loan?.id,
      name: name,
      bank: _bankController.text.trim(),
      startYear: _startDate.year,
      startMonth: _startDate.month,
      startDay: _startDate.day,
      installmentCount: count,
      repeatCount: repeatCount,
      repeatUnit: _repeatUnit,
      amount: amount,
      totalAmount: totalAmount,
      isArchived: widget.loan?.isArchived ?? false,
      description: description.isEmpty ? null : description,
      notifyEnabled: _notifyEnabled,
      notifyHour: _notifyHour,
      notifyMinute: _notifyMinute,
      notifyDaysBefore: _notifyDaysBefore,
      createdAt: widget.loan?.createdAt,
    );

    try {
      if (_isEditing) {
        await DatabaseService.instance.updateLoan(loan);
      } else {
        await DatabaseService.instance.createLoan(loan);
      }
      await NotificationService.instance.rescheduleAll();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('خطا در ذخیره‌سازی؛ لطفاً دوباره تلاش کنید'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'ویرایش وام' : 'ثبت وام جدید'),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('ذخیره', style: TextStyle(fontSize: 16)),
            ),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'نام وام *',
                hintText: 'مثلاً: وام مسکن',
              ),
              textInputAction: TextInputAction.next,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'نام وام الزامی است';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _bankController,
              decoration: const InputDecoration(
                labelText: 'نام بانک *',
                hintText: 'مثلاً: بانک ملت',
              ),
              textInputAction: TextInputAction.next,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'نام بانک الزامی است';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            // تاریخ شروع اقساط (شمسی)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _pickStartDate,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'تاریخ شروع اقساط (شمسی) *',
                  suffixIcon: const Icon(Icons.calendar_month_outlined),
                  errorStyle: const TextStyle(color: Colors.red),
                ),
                child: Text(JalaliUtils.formatJalali(_startDate)),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _countController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'تعداد اقساط *',
                hintText: 'مثلاً: 12',
              ),
              textInputAction: TextInputAction.next,
              validator: (value) {
                final count =
                    int.tryParse(JalaliUtils.toEnglishDigits(value ?? ''));
                if (count == null || count < 1 || count > 360) {
                  return 'تعداد اقساط باید عددی بین ۱ تا ۳۶۰ باشد';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            // دوره تکرار سررسیدها: هر چند روز/هفته/ماه
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _repeatCountController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'هر چند',
                      hintText: 'مثلاً: 3',
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final count = int.tryParse(
                          JalaliUtils.toEnglishDigits(value ?? ''));
                      if (count == null || count < 1 || count > 365) {
                        return 'بین ۱ تا ۳۶۵';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<RepeatUnit>(
                    initialValue: _repeatUnit,
                    decoration: const InputDecoration(labelText: 'واحد تکرار'),
                    items: [
                      for (final unit in RepeatUnit.values)
                        DropdownMenuItem(
                          value: unit,
                          child: Text(unit.label),
                        ),
                    ],
                    onChanged: (unit) {
                      if (unit != null) {
                        setState(() => _repeatUnit = unit);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _totalAmountController,
              keyboardType: TextInputType.number,
              inputFormatters: [AmountInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'مبلغ وام (تومان)',
                hintText: 'اختیاری - مثلاً: 50,000,000',
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              // نمایش اعداد با جداکننده هزارگان (کاما) هنگام تایپ
              inputFormatters: [AmountInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'مبلغ هر قسط (تومان)',
                hintText: 'اختیاری - مثلاً: 2,500,000',
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'توضیحات',
                hintText: 'اختیاری',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'سررسیدها بر اساس دوره تکرار انتخابی از تاریخ شروع محاسبه '
              'می‌شوند؛ مثلاً با انتخاب «هر 3 روز» هر ۳ روز یک قسط در نظر '
              'گرفته می‌شود.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            // یادآوری نوتیفیکیشن مخصوص همین وام
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    secondary:
                        const Icon(Icons.notifications_active_outlined),
                    title: const Text('نوتیفیکیشن یادآوری اقساط'),
                    subtitle: Text(
                      _notifyEnabled
                          ? (_notifyDaysBefore == 0
                              ? 'نمایش نوتیفیکیشن در روز سررسید هر قسط'
                              : 'نمایش نوتیفیکیشن یک روز قبل از سررسید هر قسط')
                          : 'برای اقساط این وام نوتیفیکیشنی ارسال نمی‌شود',
                    ),
                    value: _notifyEnabled,
                    onChanged: (value) =>
                        setState(() => _notifyEnabled = value),
                  ),
                  if (_notifyEnabled) ...[
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'روز نمایش نوتیفیکیشن',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 8),
                          SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(
                                value: 0,
                                label: Text('روز قسط'),
                              ),
                              ButtonSegment(
                                value: 1,
                                label: Text('یک روز قبل'),
                              ),
                            ],
                            selected: {_notifyDaysBefore},
                            showSelectedIcon: false,
                            onSelectionChanged: (values) => setState(
                              () => _notifyDaysBefore = values.first,
                            ),
                          ),
                          if (_notifyDaysBefore > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'اگر زمان یادآوری «یک روز قبل» گذشته باشد، '
                                'نوتیفیکیشن در روز سررسید ارسال می‌شود.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.schedule),
                      title: const Text('ساعت نمایش نوتیفیکیشن'),
                      subtitle: Text(
                        JalaliUtils.formatTime(_notifyHour, _notifyMinute),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: _pickNotifyTime,
                    ),
                  ],
                ],
              ),
            ),
            if (_notifyEnabled && !_globalNotificationsEnabled) ...[
              const SizedBox(height: 8),
              Text(
                '«یادآوری سررسید اقساط» در صفحه تنظیمات خاموش است؛ تا زمانی '
                'که آن را روشن نکنید هیچ نوتیفیکیشنی ارسال نمی‌شود.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

}
