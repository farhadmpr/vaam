import 'package:shamsi_date/shamsi_date.dart';

import '../utils/jalali_utils.dart';
import '../utils/search_utils.dart';
import 'repeat_unit.dart';

/// مدل وام بانکی
class Loan {
  /// ساعت/دقیقه پیش‌فرض یادآوری اقساط (۹ صبح) برای وام‌های جدید
  static const int defaultNotifyHour = 9;
  static const int defaultNotifyMinute = 0;

  final int? id;

  /// نام وام (باید یکتا باشد)
  final String name;

  /// نام بانک
  final String bank;

  /// تاریخ شروع اقساط (شمسی)
  final int startYear;
  final int startMonth;
  final int startDay;

  /// تعداد کل اقساط
  final int installmentCount;

  /// فاصله تکرار سررسیدها (مثلاً ۳ در «هر ۳ روز»)
  final int repeatCount;

  /// واحد دوره تکرار سررسیدها
  final RepeatUnit repeatUnit;

  /// مبلغ هر قسط (اختیاری)
  final double? amount;

  /// مبلغ کل وام (اختیاری)
  final double? totalAmount;

  /// آیا وام در آرشیو قرار دارد (از بخش‌های عادی حذف شده است)
  final bool isArchived;

  /// توضیحات (اختیاری)
  final String? description;

  /// آیا برای اقساط این وام نوتیفیکیشن یادآوری نمایش داده شود
  final bool notifyEnabled;

  /// ساعت یادآوری اقساط این وام (۲۴ ساعته)
  final int notifyHour;

  /// دقیقه یادآوری اقساط این وام
  final int notifyMinute;

  /// چند روز قبل از سررسید، نوتیفیکیشن نمایش داده شود
  /// (۰: همان روز قسط، ۱: یک روز قبل از روز قسط)
  final int notifyDaysBefore;

  final String? createdAt;

  const Loan({
    this.id,
    required this.name,
    required this.bank,
    required this.startYear,
    required this.startMonth,
    required this.startDay,
    required this.installmentCount,
    this.repeatCount = 1,
    this.repeatUnit = RepeatUnit.month,
    this.amount,
    this.totalAmount,
    this.isArchived = false,
    this.description,
    this.notifyEnabled = true,
    this.notifyHour = defaultNotifyHour,
    this.notifyMinute = defaultNotifyMinute,
    this.notifyDaysBefore = 0,
    this.createdAt,
  });

  Jalali get startJalali => Jalali(startYear, startMonth, startDay);

  /// برچسب ساعت یادآوری این وام (مثل «۰۹:۳۰»)
  String get notifyTimeLabel => JalaliUtils.formatTime(notifyHour, notifyMinute);

  /// برچسب روز یادآوری این وام («روز قسط» یا «یک روز قبل»)
  String get notifyDayLabel {
    if (notifyDaysBefore <= 0) return 'روز قسط';
    if (notifyDaysBefore == 1) return 'یک روز قبل';
    return '${JalaliUtils.toPersianDigits('$notifyDaysBefore')} روز قبل';
  }

  /// لحظه ارسال یادآوری برای قسطی با سررسید [dueDate]:
  /// «روز سررسید منهای [notifyDaysBefore] روز» در ساعت یادآوری همین وام
  DateTime notifyTimeFor(DateTime dueDate) => DateTime(
        dueDate.year,
        dueDate.month,
        dueDate.day - notifyDaysBefore,
        notifyHour,
        notifyMinute,
      );

  /// لحظه مؤثر ارسال یادآوری با در نظر گرفتن زمان فعلی [now]
  ///
  /// اگر لحظه یادآوری (روزِ قبل) گذشته باشد، یادآوری به «روز سررسید در همان
  /// ساعت» منتقل می‌شود؛ اگر آن هم گذشته باشد، نوتیفیکیشنی ارسال نمی‌شود
  /// (خروجی null).
  DateTime? notificationMoment(DateTime dueDate, DateTime now) {
    final primary = notifyTimeFor(dueDate);
    if (primary.isAfter(now)) return primary;
    if (notifyDaysBefore <= 0) return null;
    final fallback = DateTime(
      dueDate.year,
      dueDate.month,
      dueDate.day,
      notifyHour,
      notifyMinute,
    );
    return fallback.isAfter(now) ? fallback : null;
  }

  /// برچسب خوانا برای دوره تکرار (مثل «هر ۳ روز» یا «هر ماه»)
  String get repeatLabel {
    final count = repeatCount < 1 ? 1 : repeatCount;
    if (count == 1) return 'هر ${repeatUnit.label}';
    return 'هر ${JalaliUtils.toPersianDigits('$count')} ${repeatUnit.label}';
  }

  /// بررسی تطابق وام با عبارت جستجو بر اساس نام وام، نام بانک و توضیحات
  /// (جستجوی چندواژه‌ای: همه واژه‌ها باید در متن وام باشند)
  bool matchesQuery(String rawQuery) {
    final words = SearchUtils.queryWords(rawQuery);
    if (words.isEmpty) return true;
    final haystack = SearchUtils.normalize('$name $bank ${description ?? ''}');
    return words.every(haystack.contains);
  }

  factory Loan.fromMap(Map<String, Object?> map) {
    return Loan(
      id: map['id'] as int?,
      name: map['name'] as String,
      bank: map['bank'] as String,
      startYear: map['start_year'] as int,
      startMonth: map['start_month'] as int,
      startDay: map['start_day'] as int,
      installmentCount: map['installment_count'] as int,
      repeatCount: (map['repeat_count'] as int?) ?? 1,
      repeatUnit: RepeatUnit.fromName(map['repeat_unit'] as String?),
      amount: (map['amount'] as num?)?.toDouble(),
      totalAmount: (map['total_amount'] as num?)?.toDouble(),
      isArchived: (map['is_archived'] as num?)?.toInt() == 1,
      description: map['description'] as String?,
      notifyEnabled: (map['notify_enabled'] as int?) != 0,
      notifyHour: (map['notify_hour'] as int?) ?? defaultNotifyHour,
      notifyMinute: (map['notify_minute'] as int?) ?? defaultNotifyMinute,
      notifyDaysBefore: (map['notify_days_before'] as int?) ?? 0,
      createdAt: map['created_at'] as String?,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name.trim(),
      'bank': bank.trim(),
      'start_year': startYear,
      'start_month': startMonth,
      'start_day': startDay,
      'installment_count': installmentCount,
      'repeat_count': repeatCount < 1 ? 1 : repeatCount,
      'repeat_unit': repeatUnit.name,
      'amount': amount,
      'total_amount': totalAmount,
      'is_archived': isArchived ? 1 : 0,
      'description': (description == null || description!.trim().isEmpty)
          ? null
          : description!.trim(),
      'notify_enabled': notifyEnabled ? 1 : 0,
      'notify_hour': notifyHour.clamp(0, 23),
      'notify_minute': notifyMinute.clamp(0, 59),
      'notify_days_before': notifyDaysBefore.clamp(0, 30),
      if (createdAt != null) 'created_at': createdAt,
    };
  }

  Loan copyWith({
    int? id,
    String? name,
    String? bank,
    int? startYear,
    int? startMonth,
    int? startDay,
    int? installmentCount,
    int? repeatCount,
    RepeatUnit? repeatUnit,
    double? amount,
    bool clearAmount = false,
    double? totalAmount,
    bool clearTotalAmount = false,
    bool? isArchived,
    String? description,
    bool clearDescription = false,
    bool? notifyEnabled,
    int? notifyHour,
    int? notifyMinute,
    int? notifyDaysBefore,
    String? createdAt,
  }) {
    return Loan(
      id: id ?? this.id,
      name: name ?? this.name,
      bank: bank ?? this.bank,
      startYear: startYear ?? this.startYear,
      startMonth: startMonth ?? this.startMonth,
      startDay: startDay ?? this.startDay,
      installmentCount: installmentCount ?? this.installmentCount,
      repeatCount: repeatCount ?? this.repeatCount,
      repeatUnit: repeatUnit ?? this.repeatUnit,
      amount: clearAmount ? null : (amount ?? this.amount),
      totalAmount:
          clearTotalAmount ? null : (totalAmount ?? this.totalAmount),
      isArchived: isArchived ?? this.isArchived,
      description: clearDescription
          ? null
          : (description ?? this.description),
      notifyEnabled: notifyEnabled ?? this.notifyEnabled,
      notifyHour: notifyHour ?? this.notifyHour,
      notifyMinute: notifyMinute ?? this.notifyMinute,
      notifyDaysBefore: notifyDaysBefore ?? this.notifyDaysBefore,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
