import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;
import 'package:vaam/models/loan.dart';
import 'package:vaam/services/backup_service.dart';
import 'package:vaam/services/database_service.dart';

Loan _loan(String name, {int count = 3}) {
  return Loan(
    name: name,
    bank: 'بانک ملت',
    startYear: 1404,
    startMonth: 8,
    startDay: 15,
    installmentCount: count,
  );
}

void main() {
  // پیاده‌سازی ffi درون‌حافظه‌ای: هر فایل تست دیتابیس مجزای خودش را دارد
  // و تداخلی با فایل‌های تست دیگر (که موازی اجرا می‌شوند) ایجاد نمی‌کند
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  DatabaseService.instance.useInMemoryDatabaseForTest();

  setUpAll(() async {
    await DatabaseService.instance.resetForTest();
  });

  tearDownAll(() async {
    await DatabaseService.instance.resetForTest();
  });

  test('backup json round trip preserves all data', () async {
    final loanA = await DatabaseService.instance.createLoan(
      _loan('وام الف', count: 3).copyWith(
        // تنظیمات یادآوری مخصوص این وام هم باید در پشتیبان حفظ شود
        notifyEnabled: false,
        notifyHour: 20,
        notifyMinute: 15,
        notifyDaysBefore: 1,
      ),
    );
    await DatabaseService.instance.createLoan(_loan('وام ب', count: 2));

    // یک قسط را پرداخت‌شده علامت بزن
    final installmentsA =
        await DatabaseService.instance.getInstallments(loanA);
    await DatabaseService.instance.setInstallmentPaid(installmentsA[0].id!, true);
    // ساخت پشتیبان
    final json = await BackupService.instance.buildBackupJson();
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['app'], 'vaam');
    expect(map['backupVersion'], 2);
    expect(map['loans'], hasLength(2));
    expect(map['installments'], hasLength(5));

    // حذف همه اطلاعات فعلی
    await DatabaseService.instance.deleteLoan(loanA);
    await DatabaseService.instance.deleteLoan(2);
    expect(await DatabaseService.instance.getLoans(), isEmpty);
    expect(await DatabaseService.instance.getAllInstallments(), isEmpty);

    // بازیابی از پشتیبان
    final summary = await BackupService.instance.restoreFromJson(json);
    expect(summary.loans, 2);
    expect(summary.installments, 5);

    // داده‌ها باید کامل برگشته باشند (حتی وضعیت پرداخت)
    final loans = await DatabaseService.instance.getLoans();
    expect(loans, hasLength(2));
    final restoredA = await DatabaseService.instance.getInstallments(loanA);
    expect(restoredA, hasLength(3));
    expect(restoredA[0].isPaid, isTrue);
    expect(restoredA[1].isPaid, isFalse);

    // تنظیمات یادآوری هر وام هم باید برگشته باشد
    final restoredLoanA = loans.firstWhere((l) => l.name == 'وام الف');
    expect(restoredLoanA.notifyEnabled, isFalse);
    expect(restoredLoanA.notifyHour, 20);
    expect(restoredLoanA.notifyMinute, 15);
    expect(restoredLoanA.notifyDaysBefore, 1);
    expect(restoredLoanA.notifyDayLabel, 'یک روز قبل');
    final restoredLoanB = loans.firstWhere((l) => l.name == 'وام ب');
    expect(restoredLoanB.notifyEnabled, isTrue);
    expect(restoredLoanB.notifyHour, Loan.defaultNotifyHour);

    final unpaid = await DatabaseService.instance.getUnpaidInstallments();
    expect(unpaid, hasLength(4));
  });

  test('restoreFromJson replaces existing data completely', () async {
    // پشتیبان در وضعیت فعلی (۲ وام) گرفته می‌شود
    final json = await BackupService.instance.buildBackupJson();

    // وام اضافه‌ای بساز که در پشتیبان نیست
    final extra = await DatabaseService.instance.createLoan(_loan('وام اضافه'));
    expect((await DatabaseService.instance.getLoans()), hasLength(3));

    await BackupService.instance.restoreFromJson(json);

    // فقط وام‌های موجود در پشتیبان باید باقی بمانند
    final loans = await DatabaseService.instance.getLoans();
    expect(loans, hasLength(2));
    expect(loans.any((l) => l.name == 'وام اضافه'), isFalse);
    // اقساط وام حذف‌شده هم باید حذف شده باشند
    expect(await DatabaseService.instance.getInstallments(extra), isEmpty);
  });

  test('restoreFromJson throws on invalid content', () async {
    expect(
      () => BackupService.instance.restoreFromJson('این یک JSON نیست'),
      throwsFormatException,
    );
    expect(
      () => BackupService.instance.restoreFromJson('{"app": "other-app"}'),
      throwsFormatException,
    );
    expect(
      () => BackupService.instance.restoreFromJson('{"app": "vaam", "loans": "no"}'),
      throwsFormatException,
    );
  });

  test('backup preserves archived loans and total amount', () async {
    final archived = (await DatabaseService.instance.getLoans())
        .firstWhere((loan) => loan.name == 'وام ب');
    await DatabaseService.instance.updateLoan(
      archived.copyWith(totalAmount: 12000000),
    );
    await DatabaseService.instance.setLoanArchived(archived.id!, true);

    final json = await BackupService.instance.buildBackupJson();
    final map = jsonDecode(json) as Map<String, dynamic>;
    final loansJson = (map['loans'] as List).cast<Map<String, dynamic>>();
    final archivedJson = loansJson.firstWhere(
      (item) => item['name'] == 'وام ب',
    );
    expect(archivedJson['is_archived'], 1);
    expect(archivedJson['total_amount'], 12000000);

    // بازیابی باید وضعیت آرشیو و مبلغ وام را حفظ کند
    await DatabaseService.instance.setLoanArchived(archived.id!, false);
    await BackupService.instance.restoreFromJson(json);

    expect(await DatabaseService.instance.getArchivedLoans(), hasLength(1));
    final active = await DatabaseService.instance.getLoans();
    expect(active.any((loan) => loan.name == 'وام ب'), isFalse);
    final restored = await DatabaseService.instance.getLoan(archived.id!);
    expect(restored!.isArchived, isTrue);
    expect(restored.totalAmount, 12000000);

    // پاک‌سازی برای تست‌های بعدی
    await DatabaseService.instance.deleteLoan(archived.id!);
  });

  test('restoreFromJson accepts legacy version 1 backup', () async {
    const legacyJson = '''
    {
      "app": "vaam",
      "backupVersion": 1,
      "exportedAt": "2026-01-01T00:00:00.000",
      "loans": [
        {
          "id": 7,
          "name": "وام نسخه قبل",
          "bank": "بانک قدیمی",
          "start_year": 1404,
          "start_month": 8,
          "start_day": 15,
          "installment_count": 2,
          "repeat_count": 1,
          "repeat_unit": "month",
          "amount": 500000,
          "description": null,
          "notify_enabled": 1,
          "notify_hour": 9,
          "notify_minute": 0,
          "notify_days_before": 0,
          "created_at": "2025-01-01T00:00:00.000"
        }
      ],
      "installments": [
        {
          "id": 1,
          "loan_id": 7,
          "number": 1,
          "due_date": "2025-11-06T00:00:00.000",
          "is_paid": 0,
          "paid_at": null
        },
        {
          "id": 2,
          "loan_id": 7,
          "number": 2,
          "due_date": "2025-12-06T00:00:00.000",
          "is_paid": 0,
          "paid_at": null
        }
      ]
    }
    ''';

    final summary = await BackupService.instance.restoreFromJson(legacyJson);
    expect(summary.loans, 1);
    expect(summary.installments, 2);

    final loans = await DatabaseService.instance.getLoans();
    expect(loans, hasLength(1));
    final loan = loans.single;
    expect(loan.name, 'وام نسخه قبل');
    expect(loan.amount, 500000);
    expect(loan.totalAmount, isNull);
    expect(loan.isArchived, isFalse);
    expect(await DatabaseService.instance.getInstallments(loan.id!), hasLength(2));
  });
}
