import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;
import 'package:vaam/main.dart';
import 'package:vaam/models/loan.dart';
import 'package:vaam/pages/paid_installments_page.dart';
import 'package:vaam/services/database_service.dart';
import 'package:vaam/services/settings_service.dart';
import 'package:vaam/utils/jalali_utils.dart';

/// ساخت وام تک‌قسطی با سررسید در روز مشخصی از ماه جاری شمسی و ثبت آن به‌عنوان پرداخت‌شده
Future<void> _createPaidLoan(
  String name,
  int day, {
  String bank = 'بانک تست',
  double? amount,
}) async {
  final now = Jalali.now();
  final id = await DatabaseService.instance.createLoan(
    Loan(
      name: name,
      bank: bank,
      startYear: now.year,
      startMonth: now.month,
      startDay: day,
      installmentCount: 1,
      amount: amount,
    ),
  );
  final items = await DatabaseService.instance.getInstallments(id);
  await DatabaseService.instance.setInstallmentPaid(items.first.id!, true);
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  DatabaseService.instance.useInMemoryDatabaseForTest();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SettingsService.instance.notificationsEnabled = false;
    await DatabaseService.instance.resetForTest();
  });

  tearDownAll(() async {
    await DatabaseService.instance.resetForTest();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    // صفحه بلند تا همه کارت‌های لیست هم‌زمان ساخته شوند
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const VaamApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// یافتن خانه روز در تقویم انتخاب تاریخ (با ارقام فارسی یا انگلیسی)
  Finder dayCell(int day) => find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data == JalaliUtils.toPersianDigits('$day') ||
                widget.data == '$day'),
      );

  Future<void> openPaidTab(WidgetTester tester) async {
    await tester.tap(find.text('پرداخت‌شده'));
    await tester.pumpAndSettle();
  }

  Finder inPaidPage(Finder matching) => find.descendant(
    of: find.byType(PaidInstallmentsPage),
    matching: matching,
  );

  testWidgets('paid tab lists all paid installments by due date descending', (
    tester,
  ) async {
    await _createPaidLoan('وام روز پنجم', 5);
    await _createPaidLoan('وام روز پانزدهم', 15);
    await _createPaidLoan('وام روز بیست‌وپنجم', 25);
    // یک قسط پرداخت‌نشده نباید در این صفحه دیده شود
    final now = Jalali.now();
    await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام پرداخت‌نشده',
        bank: 'بانک تست',
        startYear: now.year,
        startMonth: now.month,
        startDay: 10,
        installmentCount: 1,
      ),
    );

    await pumpApp(tester);
    await openPaidTab(tester);

    expect(find.text('اقساط پرداخت‌شده'), findsOneWidget);
    expect(find.text('وام پرداخت‌نشده'), findsNothing);

    // ترتیب نزولی سررسید: ۲۵ ← ۱۵ ← ۵
    final y25 = tester.getTopLeft(find.text('وام روز بیست‌وپنجم')).dy;
    final y15 = tester.getTopLeft(find.text('وام روز پانزدهم')).dy;
    final y5 = tester.getTopLeft(find.text('وام روز پنجم')).dy;
    expect(y25, lessThan(y15));
    expect(y15, lessThan(y5));

    // خلاصه: ۳ قسط پرداخت‌شده
    expect(find.text('قسط پرداخت‌شده'), findsOneWidget);
  });

  testWidgets('paid tab search filters by loan fields', (tester) async {
    await _createPaidLoan('وام مسکن شهری', 5, bank: 'بانک ملت');
    await _createPaidLoan('وام خودرو', 15, bank: 'بانک سامان');

    await pumpApp(tester);
    await openPaidTab(tester);

    await tester.tap(inPaidPage(find.byIcon(Icons.search)));
    await tester.pump();
    await tester.enterText(inPaidPage(find.byType(TextField)), 'خودرو');
    await tester.pumpAndSettle();

    expect(find.text('وام خودرو'), findsOneWidget);
    expect(find.text('وام مسکن شهری'), findsNothing);

    await tester.enterText(inPaidPage(find.byType(TextField)), 'ملت');
    await tester.pumpAndSettle();
    expect(find.text('وام مسکن شهری'), findsOneWidget);
    expect(find.text('وام خودرو'), findsNothing);

    await tester.tap(inPaidPage(find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    expect(find.text('وام مسکن شهری'), findsOneWidget);
    expect(find.text('وام خودرو'), findsOneWidget);
  });

  testWidgets('tapping a paid installment asks and reverts with undo', (
    tester,
  ) async {
    await _createPaidLoan('وام برگشت‌پذیر', 15, amount: 100000);

    await pumpApp(tester);
    await openPaidTab(tester);

    // لمس قسط ⇒ سوال تأیید
    await tester.tap(find.text('وام برگشت‌پذیر'));
    await tester.pumpAndSettle();
    expect(find.text('برگرداندن به پرداخت‌نشده'), findsOneWidget);
    expect(find.textContaining('به حالت پرداخت‌نشده برگردد'), findsOneWidget);

    // انصراف: وضعیت تغییری نمی‌کند
    await tester.tap(find.text('انصراف'));
    await tester.pumpAndSettle();
    expect(find.text('وام برگشت‌پذیر'), findsOneWidget);
    expect((await DatabaseService.instance.getPaidInstallments()).length, 1);

    // تأیید برگرداندن
    await tester.tap(find.text('وام برگشت‌پذیر'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'برگرداندن'));
    await tester.pumpAndSettle();

    expect(find.text('وام برگشت‌پذیر'), findsNothing);
    expect(find.text('قسط پرداخت‌شده‌ای ثبت نشده است'), findsOneWidget);
    expect(await DatabaseService.instance.getPaidInstallments(), isEmpty);
    expect(
      find.textContaining('پرداخت قسط «وام برگشت‌پذیر» لغو شد'),
      findsOneWidget,
    );

    // دکمه برگرداندن در SnackBar: قسط دوباره پرداخت‌شده می‌شود
    await tester.tap(find.widgetWithText(SnackBarAction, 'برگرداندن'));
    await tester.pumpAndSettle();
    expect(find.text('وام برگشت‌پذیر'), findsOneWidget);
    expect((await DatabaseService.instance.getPaidInstallments()).length, 1);

    // برگرداندن دوباره و بررسی به‌روزرسانی صفحه اصلی
    await tester.tap(find.text('وام برگشت‌پذیر'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'برگرداندن'));
    await tester.pumpAndSettle();
    expect(await DatabaseService.instance.getPaidInstallments(), isEmpty);
    await tester.tap(find.text('اقساط'));
    await tester.pumpAndSettle();
    expect(find.text('وام برگشت‌پذیر'), findsOneWidget);
  });

  testWidgets('paid tab filters by from/to due date range', (tester) async {
    await _createPaidLoan('وام روز پنجم', 5);
    await _createPaidLoan('وام روز پانزدهم', 15);
    await _createPaidLoan('وام روز بیست‌وپنجم', 25);

    await pumpApp(tester);
    await openPaidTab(tester);

    // فیلتر «از تاریخ» = روز ۱۵ ماه جاری
    await tester.tap(find.text('از تاریخ'));
    await tester.pumpAndSettle();
    await tester.tap(dayCell(15).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأیید'));
    await tester.pumpAndSettle();

    expect(find.text('وام روز پنجم'), findsNothing);
    expect(find.text('وام روز پانزدهم'), findsOneWidget);
    expect(find.text('وام روز بیست‌وپنجم'), findsOneWidget);

    // پاک کردن فیلتر
    await tester.tap(find.text('همه زمان‌ها'));
    await tester.pumpAndSettle();
    expect(find.text('وام روز پنجم'), findsOneWidget);

    // فیلتر «تا تاریخ» = روز ۱۵ ماه جاری
    await tester.tap(find.text('تا تاریخ'));
    await tester.pumpAndSettle();
    await tester.tap(dayCell(15).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأیید'));
    await tester.pumpAndSettle();

    expect(find.text('وام روز پنجم'), findsOneWidget);
    expect(find.text('وام روز پانزدهم'), findsOneWidget);
    expect(find.text('وام روز بیست‌وپنجم'), findsNothing);
  });
}
