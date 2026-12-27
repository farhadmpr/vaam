import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;
import 'package:vaam/main.dart';
import 'package:vaam/models/loan.dart';
import 'package:vaam/models/repeat_unit.dart';
import 'package:vaam/services/database_service.dart';
import 'package:vaam/services/settings_service.dart';

void main() {
  // پیاده‌سازی ffi بدون ایزولیت تا در FakeAsync تست ویجت کار کند
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  // دیتابیس درون‌حافظه‌ای: بدون file IO ناهمگام که در FakeAsync متوقف می‌ماند
  DatabaseService.instance.useInMemoryDatabaseForTest();

  setUpAll(() async {
    await DatabaseService.instance.resetForTest();
  });

  /// ساخت مجدد درخت ویجت تا تنظیمات جدید خوانده شود
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const VaamApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// اسکرول تا انتهای لیست تا آیتم‌های تنبلِ پایین (مثل پیام مخفی‌شدن)
  /// ساخته شوند
  Future<void> scrollToBottom(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, -30000));
    await tester.pumpAndSettle();
  }

  /// اسکرول فرم ثبت وام تا بخش‌های پایین (تنظیمات یادآوری) ساخته شوند
  Future<void> scrollFormToBottom(WidgetTester tester) async {
    final listView = find.descendant(
      of: find.byType(Form),
      matching: find.byType(ListView),
    );
    await tester.drag(listView, const Offset(0, -1200));
    await tester.pumpAndSettle();
  }

  testWidgets('app builds and shows the home page', (tester) async {
    await tester.pumpWidget(const VaamApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // عنوان صفحه اصلی
    expect(find.text('اقساط وام'), findsOneWidget);

    // لودینگ باید تمام شده باشد
    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: 'Loading indicator should disappear after data loads',
    );

    // چون دیتابیس خالی است، حالت خالی نمایش داده می‌شود
    expect(find.text('قسط پرداخت‌نشده‌ای وجود ندارد 🎉'), findsOneWidget);
  });

  testWidgets('home page limits the visible installments', (tester) async {
    // ۱۲ وام تک‌قسطی با سررسید آینده
    for (var i = 1; i <= 12; i++) {
      await DatabaseService.instance.createLoan(
        Loan(
          name: 'وام تست $i',
          bank: 'بانک تست',
          startYear: 1410,
          startMonth: 1,
          startDay: 10,
          installmentCount: 1,
        ),
      );
    }

    // پیش‌فرض: ۱۰ قسط نزدیک نمایش داده می‌شود و ۲ قسط مخفی می‌ماند
    SettingsService.instance.homeLimit = SettingsService.defaultHomeLimit;
    await pumpApp(tester);
    // خلاصه: کل اقساط پرداخت‌نشده
    expect(find.text('۱۲'), findsOneWidget);
    await scrollToBottom(tester);
    // پیام مخفی‌شدن: ۱۲ - ۱۰ = ۲
    expect(find.textContaining('۲ قسط دیگر'), findsOneWidget);

    // تغییر محدودیت به ۵ قسط: ۷ قسط مخفی می‌شود
    SettingsService.instance.homeLimit = 5;
    await pumpApp(tester);
    await scrollToBottom(tester);
    expect(find.textContaining('۷ قسط دیگر'), findsOneWidget);

    // با محدودیت بزرگ‌تر از تعداد اقساط، پیام مخفی‌شدن نمایش داده نمی‌شود
    SettingsService.instance.homeLimit = 50;
    await pumpApp(tester);
    await scrollToBottom(tester);
    expect(find.textContaining('قسط دیگر'), findsNothing);
  });

  testWidgets('home page search filters installments', (tester) async {
    // دو وام با نام/توضیحات متمایز (تست قبلی ۱۲ «وام تست» ساخته است)
    await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام مسکن شهری',
        bank: 'بانک ملت',
        startYear: 1410,
        startMonth: 2,
        startDay: 10,
        installmentCount: 1,
        description: 'تسهیل خرید ملک',
      ),
    );
    await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام خودرو',
        bank: 'بانک سامان',
        startYear: 1410,
        startMonth: 3,
        startDay: 10,
        installmentCount: 1,
        description: 'خرید خودرو صفر',
      ),
    );

    await pumpApp(tester);

    // باز کردن جستجو و تایپ عبارت
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'خودرو');
    await tester.pumpAndSettle();

    // فقط وام خودرو باید دیده شود
    expect(find.text('وام خودرو'), findsOneWidget);
    expect(find.text('وام مسکن شهری'), findsNothing);

    // جستجو بر اساس توضیحات
    await tester.enterText(find.byType(TextField), 'خرید ملک');
    await tester.pumpAndSettle();
    expect(find.text('وام مسکن شهری'), findsOneWidget);
    expect(find.text('وام خودرو'), findsNothing);

    // بستن جستجو: عبارت پاک و همه اقساط برمی‌گردند
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('۱۴'), findsOneWidget); // ۱۲ تست + ۲ جدید
  });

  testWidgets('loans page search filters loans', (tester) async {
    await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام آلفا',
        bank: 'بانک آلفا',
        startYear: 1410,
        startMonth: 4,
        startDay: 10,
        installmentCount: 1,
      ),
    );

    await pumpApp(tester);

    // رفتن به صفحه وام‌ها
    await tester.tap(find.byIcon(Icons.account_balance_outlined));
    await tester.pumpAndSettle();

    // باز کردن جستجو و تایپ
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'آلفا');
    await tester.pumpAndSettle();
    expect(find.text('وام آلفا'), findsOneWidget);
    expect(find.text('وام تست 1'), findsNothing);

    // بستن جستجو: «وام آلفا» به‌عنوان اولین وام (ترتیب الفبایی) دیده می‌شود
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('وام آلفا'), findsOneWidget);
  });

  testWidgets('loans page filters active and finished loans', (tester) async {
    // یک وام تمام‌شده (تک‌قسط پرداخت‌شده) و یک وام فعال (قسط پرداخت‌نشده)
    final finishedId = await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام تسویه‌شده',
        bank: 'بانک تسویه',
        startYear: 1410,
        startMonth: 5,
        startDay: 10,
        installmentCount: 1,
      ),
    );
    final finishedItems = await DatabaseService.instance.getInstallments(
      finishedId,
    );
    await DatabaseService.instance.setInstallmentPaid(
      finishedItems.first.id!,
      true,
    );
    await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام در جریان',
        bank: 'بانک جاری',
        startYear: 1410,
        startMonth: 5,
        startDay: 10,
        installmentCount: 1,
      ),
    );

    await pumpApp(tester);

    // رفتن به صفحه وام‌ها
    await tester.tap(find.byIcon(Icons.account_balance_outlined));
    await tester.pumpAndSettle();

    // سه گزینه فیلتر وجود دارد و پیش‌فرض «فعال» است
    expect(find.text('فعال'), findsOneWidget);
    expect(find.text('تمام‌شده'), findsOneWidget);
    expect(find.text('همه'), findsOneWidget);

    // در حالت پیش‌فرض، وام تمام‌شده با جستجو هم پیدا نمی‌شود
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'تسویه');
    await tester.pumpAndSettle();
    expect(find.text('وام تسویه‌شده'), findsNothing);
    expect(find.text('نتیجه‌ای برای جستجو یافت نشد'), findsOneWidget);
    // شمارنده با جستجو هم‌خوان است: در فیلتر فعال، موردی مطابق نیست
    expect(find.text('۰ وام فعال'), findsOneWidget);

    // انتخاب «تمام‌شده»: وام تسویه‌شده نمایش داده می‌شود
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تمام‌شده'));
    await tester.pumpAndSettle();
    expect(find.text('وام تسویه‌شده'), findsOneWidget);
    expect(find.text('وام در جریان'), findsNothing);
    expect(find.text('۱ وام تمام‌شده'), findsOneWidget);

    // «همه»: هر دو وام (با جستجو) قابل مشاهده‌اند
    await tester.tap(find.text('همه'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'در جریان');
    await tester.pumpAndSettle();
    expect(find.text('وام در جریان'), findsOneWidget);
    expect(find.text('۱ وام'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'تسویه');
    await tester.pumpAndSettle();
    expect(find.text('وام تسویه‌شده'), findsOneWidget);
    expect(find.text('۱ وام'), findsOneWidget);

    // بازگشت به «فعال»: وام تمام‌شده دیگر در نتیجه جستجو نیست
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فعال'));
    await tester.pumpAndSettle();
    expect(find.textContaining('وام فعال'), findsOneWidget);
    expect(find.textContaining('وام تمام‌شده'), findsNothing);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'تسویه');
    await tester.pumpAndSettle();
    expect(find.text('وام تسویه‌شده'), findsNothing);
    expect(find.text('۰ وام فعال'), findsOneWidget);
  });

  testWidgets('loan form creates loan with custom repeat interval', (
    tester,
  ) async {
    await pumpApp(tester);

    // باز کردن فرم وام جدید
    await tester.tap(find.text('وام جدید'));
    await tester.pumpAndSettle();

    // پر کردن فیلدها: نام، بانک، تعداد اقساط و دوره تکرار (هر ۳ روز)
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'وام تکرار ۳ روزه');
    await tester.enterText(fields.at(1), 'بانک تست');
    await tester.enterText(fields.at(2), '4'); // تعداد اقساط
    await tester.enterText(fields.at(3), '3'); // هر چند

    // انتخاب واحد «روز» از فهرست
    await tester.tap(find.byType(DropdownButtonFormField<RepeatUnit>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('روز').last);
    await tester.pumpAndSettle();

    // ذخیره
    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();

    // بررسی وام و اقساط تولیدشده در دیتابیس
    final loans = await DatabaseService.instance.getLoans();
    final loan = loans.firstWhere((l) => l.name == 'وام تکرار ۳ روزه');
    expect(loan.repeatUnit, RepeatUnit.day);
    expect(loan.repeatCount, 3);
    final items = await DatabaseService.instance.getInstallments(loan.id!);
    expect(items, hasLength(4));
    for (var i = 1; i < items.length; i++) {
      expect(
        DateTime.parse(items[i].dueDate)
            .difference(DateTime.parse(items[i - 1].dueDate)),
        const Duration(days: 3),
      );
    }
  });

  testWidgets('loan form sets notification on/off and time per loan', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('وام جدید'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'وام با یادآوری');
    await tester.enterText(fields.at(1), 'بانک تست');
    await tester.enterText(fields.at(2), '2');

    // پیش‌فرض: یادآوری فعال است، روز «روز قسط» و ساعت پیش‌فرض (۹:۰۰)
    await scrollFormToBottom(tester);
    expect(find.text('نوتیفیکیشن یادآوری اقساط'), findsOneWidget);
    expect(find.text('روز نمایش نوتیفیکیشن'), findsOneWidget);
    expect(find.text('روز قسط'), findsOneWidget);
    expect(find.text('یک روز قبل'), findsOneWidget);
    expect(find.text('ساعت نمایش نوتیفیکیشن'), findsOneWidget);
    expect(find.text('۰۹:۰۰'), findsOneWidget);

    // خاموش کردن یادآوری: ردیف روز و ساعت پنهان می‌شود
    await tester.tap(find.text('نوتیفیکیشن یادآوری اقساط'));
    await tester.pumpAndSettle();
    expect(find.text('روز نمایش نوتیفیکیشن'), findsNothing);
    expect(find.text('ساعت نمایش نوتیفیکیشن'), findsNothing);

    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();

    final loans = await DatabaseService.instance.getLoans();
    final loan = loans.firstWhere((l) => l.name == 'وام با یادآوری');
    expect(loan.notifyEnabled, isFalse);
    expect(loan.notifyDaysBefore, 0);

    // روشن کردن دوباره یادآوری و ثبت وام دوم
    await tester.tap(find.text('وام جدید'));
    await tester.pumpAndSettle();
    final newFields = find.byType(TextFormField);
    await tester.enterText(newFields.at(0), 'وام دوم');
    await tester.enterText(newFields.at(1), 'بانک تست');
    await tester.enterText(newFields.at(2), '1');
    await scrollFormToBottom(tester);
    expect(find.text('۰۹:۰۰'), findsOneWidget);

    // انتخاب «یک روز قبل» برای وام دوم
    await tester.ensureVisible(find.text('یک روز قبل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('یک روز قبل'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('نوتیفیکیشن در روز سررسید ارسال می‌شود'),
      findsOneWidget,
    );

    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();

    final second = (await DatabaseService.instance.getLoans())
        .firstWhere((l) => l.name == 'وام دوم');
    expect(second.notifyEnabled, isTrue);
    expect(second.notifyHour, Loan.defaultNotifyHour);
    expect(second.notifyMinute, Loan.defaultNotifyMinute);
    expect(second.notifyDaysBefore, 1);
    expect(second.notifyDayLabel, 'یک روز قبل');
  });

  testWidgets('archived loans page shows count, search and restore', (
    tester,
  ) async {
    final archivedId = await DatabaseService.instance.createLoan(
      Loan(
        name: 'وام آرشیوی تست',
        bank: 'بانک آرشیو',
        startYear: 1410,
        startMonth: 6,
        startDay: 10,
        installmentCount: 1,
        totalAmount: 15000000,
      ),
    );
    await DatabaseService.instance.setLoanArchived(archivedId, true);

    await pumpApp(tester);

    // رفتن به صفحه وام‌ها و سپس آرشیو
    await tester.tap(find.byIcon(Icons.account_balance_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.archive_outlined));
    await tester.pumpAndSettle();

    expect(find.text('آرشیو'), findsOneWidget);
    expect(find.text('۱ وام آرشیوشده'), findsOneWidget);
    expect(find.text('وام آرشیوی تست'), findsOneWidget);

    // جستجو در آرشیو
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'آرشیو');
    await tester.pumpAndSettle();
    expect(find.text('۱ وام آرشیوشده'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ناموجود');
    await tester.pumpAndSettle();
    expect(find.text('۰ وام آرشیوشده'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'آرشیوی');
    await tester.pumpAndSettle();

    // مشاهده جزئیات وام آرشیوی (فقط خواندنی)
    await tester.tap(find.text('وام آرشیوی تست'));
    await tester.pumpAndSettle();
    expect(find.text('مبلغ وام'), findsOneWidget);
    expect(find.text('آرشیوشده'), findsOneWidget);
    final checkbox = tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile),
    );
    expect(checkbox.onChanged, isNull);

    // بازگرداندن به حالت عادی
    await tester.tap(find.byIcon(Icons.unarchive_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بازگرداندن'));
    await tester.pumpAndSettle();

    expect(find.text('۰ وام آرشیوشده'), findsOneWidget);
    expect(find.text('هنوز وامی در آرشیو وجود ندارد'), findsOneWidget);

    await DatabaseService.instance.deleteLoan(archivedId);
  });

  testWidgets('settings page has no global notification time field', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    // کلید اصلی یادآوری وجود دارد…
    expect(find.text('یادآوری سررسید اقساط'), findsOneWidget);
    // …ولی تنظیم ساعت سراسری حذف شده است
    expect(find.text('ساعت نمایش نوتیفیکیشن'), findsNothing);

    // تنظیمات دیگر سر جای خود هستند
    expect(find.text('نوع نوتیفیکیشن'), findsOneWidget);
    expect(find.text('ارسال نوتیفیکیشن آزمایشی'), findsOneWidget);
  });
}
