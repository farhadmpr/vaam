import 'package:flutter/material.dart';

import '../models/loan.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../utils/jalali_utils.dart';
import 'archived_loans_page.dart';
import 'loan_details_page.dart';
import 'loan_form_page.dart';

/// گزینه‌های فیلتر وضعیت وام‌ها در لیست
enum _LoanFilter {
  active('فعال'),
  finished('تمام‌شده'),
  all('همه');

  const _LoanFilter(this.label);

  final String label;
}

/// لیست همه وام‌های ثبت‌شده
class LoansPage extends StatefulWidget {
  const LoansPage({super.key});

  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  List<Loan> _loans = [];
  Map<int, LoanProgress> _progress = {};
  bool _loading = true;
  final _searchController = TextEditingController();
  bool _searchVisible = false;
  _LoanFilter _filter = _LoanFilter.active;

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

  LoanProgress _progressOf(Loan loan) =>
      _progress[loan.id] ?? const LoanProgress(total: 0, paid: 0);

  /// وام تمام‌شده: همه اقساط آن پرداخت شده باشد
  bool _isFinished(Loan loan) {
    final progress = _progressOf(loan);
    return progress.total > 0 && progress.paid == progress.total;
  }

  bool _matchesFilter(Loan loan) {
    switch (_filter) {
      case _LoanFilter.active:
        return !_isFinished(loan);
      case _LoanFilter.finished:
        return _isFinished(loan);
      case _LoanFilter.all:
        return true;
    }
  }

  /// وام‌های مطابق فیلتر وضعیت و عبارت جستجو (نام وام، بانک، توضیحات)
  List<Loan> get _filteredLoans {
    final query = _searchController.text;
    final searching = query.trim().isNotEmpty;
    return _loans
        .where(
          (loan) =>
              _matchesFilter(loan) && (!searching || loan.matchesQuery(query)),
        )
        .toList(growable: false);
  }

  Future<void> _refresh() async {
    final loans = await DatabaseService.instance.getLoans();
    final progress = await DatabaseService.instance.getLoanProgress();
    if (!mounted) return;
    setState(() {
      _loans = loans;
      _progress = progress;
      _loading = false;
    });
  }

  Future<void> _openForm([Loan? loan]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => LoanFormPage(loan: loan)),
    );
    if (saved == true) await _refresh();
  }

  Future<void> _openDetails(int loanId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => LoanDetailsPage(loanId: loanId)),
    );
    await _refresh();
  }

  Future<void> _openArchive() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const ArchivedLoansPage()),
    );
    await _refresh();
  }

  Future<void> _archiveLoan(Loan loan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('آرشیو وام'),
        content: Text(
          'وام «${loan.name}» به آرشیو منتقل شود؟ '
          'در این حالت از لیست وام‌ها، اقساط، آمار و یادآوری‌ها حذف می‌شود.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('آرشیو'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await DatabaseService.instance.setLoanArchived(loan.id!, true);
    await NotificationService.instance.rescheduleAll();
    await _refresh();
  }

  Future<void> _deleteLoan(Loan loan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف وام'),
        content: Text('وام «${loan.name}» و تمام اقساط آن حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await DatabaseService.instance.deleteLoan(loan.id!);
    await NotificationService.instance.rescheduleAll();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredLoans;
    return Scaffold(
      appBar: AppBar(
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
            : const Text('وام‌ها'),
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
          else ...[
            IconButton(
              tooltip: 'جستجو',
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _searchVisible = true),
            ),
            IconButton(
              tooltip: 'آرشیو',
              icon: const Icon(Icons.archive_outlined),
              onPressed: _openArchive,
            ),
          ],
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('وام جدید'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildFilterBar(),
                _buildCountLabel(filtered.length),
                Expanded(child: _buildBody(filtered)),
              ],
            ),
    );
  }

  /// برچسب تعداد وام‌های نمایش‌داده‌شده بر اساس فیلتر انتخاب‌شده
  String _countLabel(int count) {
    final digits = JalaliUtils.toPersianDigits('$count');
    switch (_filter) {
      case _LoanFilter.active:
        return '$digits وام فعال';
      case _LoanFilter.finished:
        return '$digits وام تمام‌شده';
      case _LoanFilter.all:
        return '$digits وام';
    }
  }

  Widget _buildCountLabel(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          _countLabel(count),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// نوار انتخاب وضعیت وام‌ها (پیش‌فرض: وام‌های فعال)
  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: SegmentedButton<_LoanFilter>(
        segments: [
          for (final filter in _LoanFilter.values)
            ButtonSegment(value: filter, label: Text(filter.label)),
        ],
        selected: {_filter},
        showSelectedIcon: false,
        expandedInsets: EdgeInsets.zero,
        onSelectionChanged: (values) => setState(() => _filter = values.first),
      ),
    );
  }

  Widget _buildBody(List<Loan> filtered) {
    if (_loans.isEmpty) {
      return ListView(
        children: [
          SizedBox(height: MediaQuery.of(context).size.height * 0.25),
          const Center(child: Text('هنوز وامی ثبت نشده است')),
        ],
      );
    }
    if (filtered.isEmpty) {
      if (_searchController.text.trim().isNotEmpty) {
        return _buildNoResults();
      }
      return _buildEmptyFilter();
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) => _tile(filtered[index]),
      ),
    );
  }

  /// پیام خالی بودن لیست برای فیلتر انتخاب‌شده (بدون جستجو)
  Widget _buildEmptyFilter() {
    switch (_filter) {
      case _LoanFilter.active:
        return _buildEmptyState(
          icon: Icons.task_alt,
          title: 'وام فعالی وجود ندارد',
          subtitle: 'همه اقساط همه وام‌ها پرداخت شده است',
        );
      case _LoanFilter.finished:
        return _buildEmptyState(
          icon: Icons.inbox_outlined,
          title: 'هنوز وام تمام‌شده‌ای وجود ندارد',
          subtitle:
              'وامی که همه اقساطش پرداخت شده باشد اینجا نمایش داده می‌شود',
        );
      case _LoanFilter.all:
        return _buildEmptyState(
          icon: Icons.inbox_outlined,
          title: 'وامی وجود ندارد',
          subtitle: null,
        );
    }
  }

  Widget _buildNoResults() => _buildEmptyState(
    icon: Icons.search_off,
    title: 'نتیجه‌ای برای جستجو یافت نشد',
    subtitle: 'عبارت دیگری را امتحان کنید',
  );

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String? subtitle,
  }) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Icon(
          icon,
          size: 72,
          color: theme.colorScheme.primary.withValues(alpha: 0.4),
        ),
        const SizedBox(height: 16),
        Center(child: Text(title, style: theme.textTheme.titleMedium)),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Center(child: Text(subtitle)),
        ],
      ],
    );
  }

  Widget _tile(Loan loan) {
    final progress = _progressOf(loan);
    return Card(
      child: ListTile(
        onTap: () => _openDetails(loan.id!),
        leading: CircleAvatar(
          backgroundColor:
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
          child: Icon(Icons.account_balance,
              color: Theme.of(context).colorScheme.primary),
        ),
        title: Text(loan.name,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loan.bank),
            const SizedBox(height: 4),
            Text(
              loan.notifyEnabled
                  ? 'یادآوری: ${loan.notifyDayLabel} • ساعت ${loan.notifyTimeLabel}'
                  : 'یادآوری خاموش',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value:
                        progress.total == 0 ? 0 : progress.paid / progress.total,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${JalaliUtils.toPersianDigits('${progress.paid}')}/${JalaliUtils.toPersianDigits('${progress.total}')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') {
              _openForm(loan);
            } else if (value == 'archive') {
              _archiveLoan(loan);
            } else if (value == 'delete') {
              _deleteLoan(loan);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'edit',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.edit_outlined),
                title: Text('ویرایش'),
              ),
            ),
            PopupMenuItem(
              value: 'archive',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.archive_outlined),
                title: Text('آرشیو'),
              ),
            ),
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline),
                title: Text('حذف'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
