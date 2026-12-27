import 'package:flutter/material.dart';

import '../models/loan.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../utils/jalali_utils.dart';
import 'loan_details_page.dart';

/// لیست وام‌های موجود در آرشیو با امکان جستجو، مشاهده، بازگشت و حذف
class ArchivedLoansPage extends StatefulWidget {
  const ArchivedLoansPage({super.key});

  @override
  State<ArchivedLoansPage> createState() => _ArchivedLoansPageState();
}

class _ArchivedLoansPageState extends State<ArchivedLoansPage> {
  List<Loan> _loans = [];
  Map<int, LoanProgress> _progress = {};
  bool _loading = true;
  final _searchController = TextEditingController();
  bool _searchVisible = false;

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

  /// وام‌های آرشیوشده مطابق عبارت جستجو (نام وام، بانک، توضیحات)
  List<Loan> get _filteredLoans {
    final query = _searchController.text;
    if (query.trim().isEmpty) return _loans;
    return _loans
        .where((loan) => loan.matchesQuery(query))
        .toList(growable: false);
  }

  Future<void> _refresh() async {
    final loans = await DatabaseService.instance.getArchivedLoans();
    final progress = await DatabaseService.instance.getLoanProgress();
    if (!mounted) return;
    setState(() {
      _loans = loans;
      _progress = progress;
      _loading = false;
    });
  }

  Future<void> _openDetails(int loanId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => LoanDetailsPage(loanId: loanId)),
    );
    await _refresh();
  }

  Future<void> _restoreLoan(Loan loan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('بازگشت به حالت عادی'),
        content: Text(
          'وام «${loan.name}» از آرشیو به حالت عادی برگردد؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('بازگرداندن'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await DatabaseService.instance.setLoanArchived(loan.id!, false);
    } on StateError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }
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
            : const Text('آرشیو'),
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
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildCountLabel(filtered.length),
                Expanded(child: _buildBody(filtered)),
              ],
            ),
    );
  }

  /// تعداد وام‌های آرشیوشده نمایش‌داده‌شده (مطابق جستجوی فعلی)
  Widget _buildCountLabel(int count) {
    final digits = JalaliUtils.toPersianDigits('$count');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          '$digits وام آرشیوشده',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  Widget _buildBody(List<Loan> filtered) {
    if (_loans.isEmpty) {
      return _buildEmptyState(
        icon: Icons.archive_outlined,
        title: 'هنوز وامی در آرشیو وجود ندارد',
        subtitle: 'وام‌هایی که از حالت عادی به آرشیو منتقل شوند اینجا نمایش داده می‌شوند',
      );
    }
    if (filtered.isEmpty) {
      return _buildEmptyState(
        icon: Icons.search_off,
        title: 'نتیجه‌ای برای جستجو یافت نشد',
        subtitle: 'عبارت دیگری را امتحان کنید',
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) => _tile(filtered[index]),
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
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
        const SizedBox(height: 8),
        Center(
          child: Text(subtitle, textAlign: TextAlign.center),
        ),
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
          child: Icon(
            Icons.archive_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        title: Text(
          loan.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loan.bank),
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
            if (value == 'restore') {
              _restoreLoan(loan);
            } else if (value == 'delete') {
              _deleteLoan(loan);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'restore',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.unarchive_outlined),
                title: Text('بازگشت به حالت عادی'),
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
