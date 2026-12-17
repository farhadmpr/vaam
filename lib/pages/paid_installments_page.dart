import 'package:flutter/material.dart';
import 'package:persian_datetime_picker/persian_datetime_picker.dart';

import '../models/installment.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../utils/jalali_utils.dart';

/// صفحه اقساط پرداخت‌شده همه وام‌ها: مرتب از دورترین سررسید به نزدیک‌ترین،
/// با جستجو و فیلتر بازه تاریخ سررسید (شمسی)
class PaidInstallmentsPage extends StatefulWidget {
  const PaidInstallmentsPage({super.key});

  @override
  State<PaidInstallmentsPage> createState() => PaidInstallmentsPageState();
}

class PaidInstallmentsPageState extends State<PaidInstallmentsPage> {
  List<PaidInstallment> _items = [];
  bool _loading = true;
  final _searchController = TextEditingController();
  bool _searchVisible = false;
  Jalali? _fromDate;
  Jalali? _toDate;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// بارگذاری دوباره لیست (برای به‌روزرسانی هنگام ورود دوباره به تب)
  Future<void> refresh() => _refresh();

  Future<void> _refresh() async {
    final items = await DatabaseService.instance.getPaidInstallments();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _pickFromDate() async {
    final picked = await showPersianDatePicker(
      context: context,
      initialDate: _fromDate ?? _toDate ?? Jalali.now(),
      firstDate: Jalali(1390, 1, 1),
      lastDate: Jalali(1450, 1, 1),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _fromDate = picked;
      // اگر تاریخ شروع بعد از تاریخ پایان باشد، پایان هم به همان روز منتقل می‌شود
      if (_toDate != null &&
          picked.toDateTime().isAfter(_toDate!.toDateTime())) {
        _toDate = picked;
      }
    });
  }

  Future<void> _pickToDate() async {
    final picked = await showPersianDatePicker(
      context: context,
      initialDate: _toDate ?? _fromDate ?? Jalali.now(),
      firstDate: Jalali(1390, 1, 1),
      lastDate: Jalali(1450, 1, 1),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _toDate = picked;
      // اگر تاریخ پایان قبل از تاریخ شروع باشد، شروع هم به همان روز منتقل می‌شود
      if (_fromDate != null &&
          picked.toDateTime().isBefore(_fromDate!.toDateTime())) {
        _fromDate = picked;
      }
    });
  }

  void _clearDateRange() {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
  }

  Future<void> _confirmRevert(PaidInstallment item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('برگرداندن به پرداخت‌نشده'),
        content: Text(
          'آیا می‌خواهید قسط «${item.loan.name}» با سررسید '
          '${JalaliUtils.formatDateTime(item.installment.dueDateTime)} '
          'به حالت پرداخت‌نشده برگردد؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('برگرداندن'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _revert(item);
  }

  Future<void> _revert(PaidInstallment item) async {
    final installmentId = item.installment.id!;
    await DatabaseService.instance.setInstallmentPaid(installmentId, false);
    await NotificationService.instance.rescheduleAll();
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('پرداخت قسط «${item.loan.name}» لغو شد'),
          action: SnackBarAction(
            label: 'برگرداندن',
            onPressed: () async {
              await DatabaseService.instance.setInstallmentPaid(
                installmentId,
                true,
              );
              await NotificationService.instance.rescheduleAll();
              await _refresh();
            },
          ),
        ),
      );
  }

  /// اقساط مطابق عبارت جستجو و بازه تاریخ سررسید
  List<PaidInstallment> get _filteredItems {
    final query = _searchController.text;
    final fromIso = _fromDate == null
        ? null
        : JalaliUtils.toIsoDate(_fromDate!.toDateTime());
    final toIso = _toDate == null
        ? null
        : JalaliUtils.toIsoDate(_toDate!.toDateTime());
    return _items
        .where((item) {
          if (query.trim().isNotEmpty && !item.loan.matchesQuery(query)) {
            return false;
          }
          final due = item.installment.dueDate;
          if (fromIso != null && due.compareTo(fromIso) < 0) return false;
          if (toIso != null && due.compareTo(toIso) > 0) return false;
          return true;
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;
    return Scaffold(
      appBar: _buildAppBar(),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _refresh, child: _buildBody(filtered)),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      title: _searchVisible
          ? TextField(
              controller: _searchController,
              autofocus: true,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'جستجو: نام وام، بانک، توضیحات',
                border: InputBorder.none,
                isDense: true,
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            )
          : const Text('اقساط پرداخت‌شده'),
      actions: [
        if (_searchVisible)
          IconButton(
            tooltip: 'بستن جستجو',
            icon: const Icon(Icons.close),
            onPressed: () {
              _searchController.clear();
              setState(() => _searchVisible = false);
            },
          )
        else
          IconButton(
            tooltip: 'جستجو',
            icon: const Icon(Icons.search),
            onPressed: () => setState(() => _searchVisible = true),
          ),
      ],
    );
  }

  Widget _buildBody(List<PaidInstallment> filtered) {
    final showSummary = _items.isNotEmpty;
    final headerCount = showSummary ? 2 : 1;
    final contentCount = _items.isEmpty || filtered.isEmpty
        ? 1
        : filtered.length;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: headerCount + contentCount,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildDateRangeFilter(),
          );
        }
        if (showSummary && index == 1) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildSummary(filtered),
          );
        }
        final contentIndex = index - headerCount;
        if (_items.isEmpty) return _buildEmpty();
        if (filtered.isEmpty) return _buildNoResults();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _buildTile(filtered[contentIndex]),
        );
      },
    );
  }

  Widget _buildDateRangeFilter() {
    final theme = Theme.of(context);
    final hasFilter = _fromDate != null || _toDate != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.date_range_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'بازه تاریخ سررسید',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (hasFilter)
                  TextButton(
                    onPressed: _clearDateRange,
                    child: const Text('همه زمان‌ها'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _dateButton(
                    label: 'از تاریخ',
                    date: _fromDate,
                    onPressed: _pickFromDate,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dateButton(
                    label: 'تا تاریخ',
                    date: _toDate,
                    onPressed: _pickToDate,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateButton({
    required String label,
    required Jalali? date,
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            date == null ? 'انتخاب' : JalaliUtils.formatJalali(date),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(List<PaidInstallment> items) {
    final theme = Theme.of(context);
    final totalAmount = items.fold<double>(
      0,
      (sum, item) => sum + (item.loan.amount ?? 0),
    );
    final hasAmount = items.any((item) => item.loan.amount != null);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            _stat(
              JalaliUtils.toPersianDigits('${items.length}'),
              'قسط پرداخت‌شده',
              Colors.green.shade700,
            ),
            if (hasAmount) ...[
              const SizedBox(width: 24),
              Expanded(
                child: _stat(
                  '${JalaliUtils.formatAmount(totalAmount)} تومان',
                  'مجموع مبلغ',
                  theme.colorScheme.primary,
                  valueSize: 16,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(
    String value,
    String label,
    Color color, {
    double valueSize = 20,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: valueSize,
            ),
          ),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _buildNoResults() {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.of(context).size.height * 0.18),
      child: Column(
        children: [
          Icon(
            Icons.search_off,
            size: 72,
            color: theme.colorScheme.primary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'نتیجه‌ای یافت نشد',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          const Center(child: Text('عبارت جستجو یا بازه تاریخ را تغییر دهید')),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.of(context).size.height * 0.18),
      child: Column(
        children: [
          Icon(
            Icons.task_alt,
            size: 72,
            color: theme.colorScheme.primary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'قسط پرداخت‌شده‌ای ثبت نشده است',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text(
              'اقساطی که در صفحه اصلی پرداخت‌شده علامت بزنید اینجا نمایش داده می‌شوند',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(PaidInstallment item) {
    final theme = Theme.of(context);
    final installment = item.installment;
    final paidAt = installment.paidAt == null
        ? null
        : DateTime.tryParse(installment.paidAt!);
    final green = Colors.green.shade700;
    return Card(
      child: ListTile(
        onTap: () => _confirmRevert(item),
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: green.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.check_circle, color: green, size: 28),
        ),
        title: Text(
          item.loan.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.loan.bank),
            Text(
              'قسط ${JalaliUtils.toPersianDigits('${installment.number}')} از '
              '${JalaliUtils.toPersianDigits('${item.loan.installmentCount}')}',
            ),
            Text(
              'سررسید: ${JalaliUtils.formatDateTime(installment.dueDateTime)}',
            ),
            if (paidAt != null)
              Text(
                'تاریخ پرداخت: ${JalaliUtils.formatDateTime(paidAt)}، '
                'ساعت ${JalaliUtils.formatTime(paidAt.hour, paidAt.minute)}',
              ),
            if (item.loan.amount != null)
              Text(
                'مبلغ: ${JalaliUtils.formatAmount(item.loan.amount!)} تومان',
              ),
          ],
        ),
        trailing: IconButton(
          tooltip: 'برگرداندن به پرداخت‌نشده',
          icon: Icon(Icons.undo, color: theme.colorScheme.error),
          onPressed: () => _confirmRevert(item),
        ),
      ),
    );
  }
}
