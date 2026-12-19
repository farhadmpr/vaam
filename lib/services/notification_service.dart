import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/installment.dart';
import '../models/loan.dart';
import '../utils/jalali_utils.dart';
import 'database_service.dart';
import 'settings_service.dart';

/// سرویس نوتیفیکیشن: یادآوری سررسید اقساط پرداخت‌نشده
///
/// رفتار یادآوری‌ها:
/// - لحظه یادآوری هر قسطِ پرداخت‌نشده «روز تعیین‌شده (روز قسط / چند روز قبل)
///   در ساعت یادآوری همان وام» است.
/// - تا پیش از آن لحظه، نوتیفیکیشن به‌صورت یک‌باره دقیقاً در همان لحظه
///   زمان‌بندی می‌شود؛ از آن لحظه به بعد نوتیفیکیشن در نوار وضعیت می‌ماند و
///   هر روز در همان ساعت به‌صورت بی‌صدا دوباره پست می‌شود تا اگر کاربر آن را
///   حذف کرد دوباره برگردد.
/// - با باز شدن یا بازگشت به برنامه نیز نوتیفیکیشن‌های فعال دوباره پست
///   می‌شوند (بی‌صدا).
/// - نوتیفیکیشن فقط در سه حالت حذف می‌شود: پرداخت شدن قسط، حذف وام/قسط، یا
///   تغییر زمان یادآوری/سررسید (که در این حالت در زمان جدید دوباره زمان‌بندی
///   می‌شود). برای همین شناسه‌های مدیریت‌شده در SharedPreferences نگه‌داری
///   می‌شوند تا حتی قسط‌های حذف‌شده هم قابل پاک‌سازی باشند.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  // کانال‌های مجزا برای هر نوع نوتیفیکیشن (اندروید ۸ به بالا تنظیمات کانال
  // را در اولین نمایش قفل می‌کند، بنابراین هر نوع کانال خودش را دارد)
  static const String _channelDefault = 'loan_reminders_default';
  static const String _channelSound = 'loan_reminders_sound';
  static const String _channelVibration = 'loan_reminders_vibration';
  static const String _channelSilent = 'loan_reminders_silent';

  static const String _payloadPrefix = 'loan:';

  /// شناسه نوتیفیکیشن‌های تحت مدیریت سرویس (زمان‌بندی‌شده یا نمایش‌داده‌شده)
  static const String _managedIdsKey = 'notify_managed_ids';

  /// شناسه قسط‌هایی که هشدار (صدا/لرزش) اولین نمایش آن‌ها در چرخه فعلی انجام
  /// شده است؛ نمایش‌های بعدی بی‌صدا هستند.
  static const String _alertedIdsKey = 'notify_alerted_ids';

  /// سقف تعداد نوتیفیکیشن‌های هم‌زمان برای جلوگیری از فشار روی AlarmManager
  static const int _maxNotifications = 100;

  /// ساخت payload برای باز کردن جزئیات وام پس از لمس نوتیفیکیشن
  static String loanPayload(int loanId) => '$_payloadPrefix$loanId';

  /// استخراج شناسه وام از payload
  static int? loanIdFromPayload(String? payload) {
    if (payload == null || !payload.startsWith(_payloadPrefix)) return null;
    return int.tryParse(payload.substring(_payloadPrefix.length));
  }

  Future<void> init({
    void Function(NotificationResponse response)? onTap,
  }) async {
    if (_initialized) return;

    // راه‌اندازی پایگاه داده مناطق زمانی و تنظیم منطقه محلی دستگاه
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // در صورت خطا، tz.local روی UTC باقی می‌ماند
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinInit = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
    );

    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) => onTap?.call(response),
    );

    // درخواست مجوزها (اندروید ۱۳ به بالا برای نمایش و اندروید ۱۲ به بالا
    // برای زمان‌بندی دقیق)
    if (defaultTargetPlatform == TargetPlatform.android) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      try {
        await android?.requestNotificationsPermission();
      } catch (_) {}
      try {
        await android?.requestExactAlarmsPermission();
      } catch (_) {}
    }

    _initialized = true;
  }

  /// توضیحات نوتیفیکیشن اندروید.
  /// - [silent]: بدون صدا و لرزش (برای نمایش‌های مجدد و تکرار روزانه)
  /// - [persistent]: با لمس نوتیفیکیشن حذف نشود و به‌روزرسانی‌ها بی‌صدا باشد
  AndroidNotificationDetails _androidDetails({
    bool silent = false,
    bool persistent = false,
  }) {
    const channelName = 'یادآوری اقساط وام';
    const channelDescription = 'نوتیفیکیشن سررسید اقساط وام‌های بانکی';
    const bigText = BigTextStyleInformation('');

    final type = silent
        ? NotificationType.silent
        : SettingsService.instance.notificationType;

    final String channelId;
    final bool playSound;
    final bool enableVibration;
    switch (type) {
      case NotificationType.sound:
        channelId = _channelSound;
        playSound = true;
        enableVibration = false;
      case NotificationType.vibration:
        channelId = _channelVibration;
        playSound = false;
        enableVibration = true;
      case NotificationType.silent:
        channelId = _channelSilent;
        playSound = false;
        enableVibration = false;
      case NotificationType.systemDefault:
        channelId = _channelDefault;
        playSound = true;
        enableVibration = true;
    }

    return AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      playSound: playSound,
      enableVibration: enableVibration,
      styleInformation: bigText,
      autoCancel: !persistent,
      onlyAlertOnce: persistent,
      ongoing: false,
    );
  }

  NotificationDetails _detailsFor({
    bool silent = false,
    bool persistent = false,
  }) =>
      NotificationDetails(
        android: _androidDetails(silent: silent, persistent: persistent),
        iOS: DarwinNotificationDetails(
          presentSound: !silent,
          presentBanner: true,
          presentList: true,
        ),
      );

  /// توضیحات پیش‌فرض (برای نوتیفیکیشن آزمایشی)
  NotificationDetails get _details => _detailsFor();

  Future<bool> get _canScheduleExact async {
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    final can = await android?.canScheduleExactNotifications();
    return can ?? false;
  }

  Set<int> _readIds(SharedPreferences sp, String key) {
    final raw = sp.getStringList(key) ?? const <String>[];
    return raw.map(int.tryParse).whereType<int>().toSet();
  }

  Future<void> _writeIds(
    SharedPreferences sp,
    String key,
    Set<int> ids,
  ) async {
    final sorted = ids.toList()..sort();
    await sp.setStringList(key, sorted.map((id) => '$id').toList());
  }

  Future<void> _cancelIds(Iterable<int> ids) async {
    for (final id in ids) {
      try {
        await _plugin.cancel(id: id);
      } catch (_) {
        // نادیده گرفتن خطای تک‌تک حذف‌ها
      }
    }
  }

  /// زمان تکرار بعدی (امروز یا فردا در ساعت یادآوری وام)
  tz.TZDateTime _nextDailyMoment(Loan loan, DateTime now) {
    final local = tz.TZDateTime.from(now, tz.local);
    final todayAt = tz.TZDateTime(
      tz.local,
      local.year,
      local.month,
      local.day,
      loan.notifyHour,
      loan.notifyMinute,
    );
    if (todayAt.isAfter(local)) return todayAt;
    return tz.TZDateTime(
      tz.local,
      local.year,
      local.month,
      local.day + 1,
      loan.notifyHour,
      loan.notifyMinute,
    );
  }

  /// همگام‌سازی نوتیفیکیشن‌ها با وضعیت فعلی اقساط:
  /// - اقساط پرداخت‌نشده‌ای که زمان یادآوری‌شان در آینده است یک‌باره دقیقاً در
  ///   همان لحظه زمان‌بندی می‌شوند.
  /// - اقساطی که زمان یادآوری‌شان رسیده نمایش داده می‌شوند و روزانه بی‌صدا
  ///   تکرار می‌شوند تا پرداخت شوند یا وام/زمانشان تغییر کند.
  /// - نوتیفیکیشن قسط‌های پرداخت‌شده، حذف‌شده یا خاموش‌شده حذف می‌شود.
  ///
  /// فراخوانی‌های هم‌زمان پشت سر هم اجرا می‌شوند تا وضعیت ذخیره‌شده خراب نشود.
  Future<void> rescheduleAll() async {
    if (!_initialized) return;
    if (_rescheduling != null) {
      _rescheduleQueued = true;
      return _rescheduling!;
    }
    final run = _rescheduleLoop();
    _rescheduling = run;
    try {
      await run;
    } finally {
      _rescheduling = null;
    }
  }

  Future<void>? _rescheduling;
  bool _rescheduleQueued = false;

  Future<void> _rescheduleLoop() async {
    do {
      _rescheduleQueued = false;
      await _rescheduleOnce();
    } while (_rescheduleQueued);
  }

  Future<void> _rescheduleOnce() async {
    final sp = await SharedPreferences.getInstance();
    final hasManaged = sp.containsKey(_managedIdsKey);
    final previousManaged = _readIds(sp, _managedIdsKey);
    final alerted = _readIds(sp, _alertedIdsKey);

    // اولین اجرا پس از به‌روزرسانی: پاک‌سازی نوتیفیکیشن‌های نسخه قبلی که
    // شناسه‌هایشان دنبال نمی‌شد
    if (!hasManaged) {
      try {
        await _plugin.cancelAll();
      } catch (_) {}
    }

    // فقط زمان‌بندی‌های در انتظار پاک می‌شوند؛ نوتیفیکیشن‌های نمایش‌داده‌شده
    // دست‌نخورده می‌مانند و پایین‌تر بر اساس وضعیت قسط‌ها مدیریت می‌شوند
    try {
      await _plugin.cancelAllPendingNotifications();
    } catch (_) {}

    final settings = SettingsService.instance;
    if (!settings.notificationsEnabled) {
      await _cancelIds(previousManaged);
      await _writeIds(sp, _managedIdsKey, const {});
      await _writeIds(sp, _alertedIdsKey, const {});
      return;
    }

    final unpaid = await DatabaseService.instance.getUnpaidInstallments();
    final now = DateTime.now();

    final keep = <int>{};
    final nextAlerted = <int>{};

    for (final item in unpaid) {
      // یادآوری این وام خاموش است
      if (!item.loan.notifyEnabled) continue;
      final id = item.installment.id;
      final loanId = item.loan.id;
      if (id == null || loanId == null) continue;
      if (keep.length >= _maxNotifications) break;

      final due = item.installment.dueDateTime;
      final moment = item.loan.notificationMoment(due, now);
      final title = _titleFor(item);
      final body = _bodyFor(item);
      final payload = loanPayload(loanId);

      // اگر لحظه یادآوری واقعاً در آینده باشد (نه چند میلی‌ثانیه دیگر که ممکن
      // است اعتبارسنجی «تاریخ باید در آینده باشد» پلاگین را رد کند)
      final isFuture = moment != null &&
          moment.isAfter(DateTime.now().add(const Duration(seconds: 1)));

      if (isFuture) {
        // یادآوری در آینده است؛ فقط یک‌بار دقیقاً در همان روز و ساعت مقرر
        // زمان‌بندی می‌شود (نباید از matchDateTimeComponents استفاده شود چون
        // پلاگین تاریخ را نادیده می‌گیرد و از همان روز شروع به تکرار روزانه
        // می‌کند). اگر قبلاً نمایش داده شده بود (تغییر زمان)، حذف می‌شود تا
        // در زمان جدید ظاهر شود.
        try {
          await _plugin.cancel(id: id);
        } catch (_) {}
        final ok = await _scheduleOnce(
          id: id,
          title: title,
          body: body,
          when: tz.TZDateTime.from(moment, tz.local),
          payload: payload,
        );
        if (ok) {
          keep.add(id);
          // نخستین نمایش در زمان مقرر هشدار می‌دهد؛ نمایش‌های بعدی (مثلاً
          // پس از حذف دستی و باز کردن برنامه) بی‌صدا خواهند بود
          nextAlerted.add(id);
        }
        continue;
      }

      // لحظه یادآوری رسیده است: نوتیفیکیشن باید نمایش داده شود.
      // نخستین نمایش در هر چرخه هشدار می‌دهد؛ نمایش‌های بعدی بی‌صدا هستند.
      keep.add(id);
      final alreadyAlerted = alerted.contains(id);
      try {
        await _plugin.show(
          id: id,
          title: title,
          body: body,
          notificationDetails:
              _detailsFor(silent: alreadyAlerted, persistent: true),
          payload: payload,
        );
      } catch (_) {
        // در صورت خطا در نمایش، در اجرای بعدی دوباره تلاش می‌شود
      }
      nextAlerted.add(id);

      // تکرار روزانه بی‌صدا در ساعت یادآوری وام تا زمان پرداخت
      await _scheduleRepeating(
        id: id,
        title: title,
        body: body,
        first: _nextDailyMoment(item.loan, now),
        payload: payload,
        silent: true,
      );
    }

    // حذف نوتیفیکیشن قسط‌های پرداخت‌شده، حذف‌شده یا خاموش‌شده
    final stale = previousManaged.difference(keep);
    await _cancelIds(stale);

    await _writeIds(sp, _managedIdsKey, keep);
    await _writeIds(sp, _alertedIdsKey, nextAlerted);
  }

  String _titleFor(UnpaidInstallment item) =>
      'قسط ${JalaliUtils.toPersianDigits('${item.installment.number}')} '
      'از ${JalaliUtils.toPersianDigits('${item.loan.installmentCount}')} '
      '— ${item.loan.name}';

  String _bodyFor(UnpaidInstallment item) {
    final due = item.installment.dueDateTime;
    final body = StringBuffer('بانک ${item.loan.bank}');
    if (item.loan.notifyDaysBefore > 0) {
      body.write(' • یادآوری ${item.loan.notifyDayLabel}');
    }
    body.write(' • سررسید: ${JalaliUtils.formatDateTime(due)}');
    if (item.loan.amount != null) {
      body.write(
          ' • مبلغ: ${JalaliUtils.formatAmount(item.loan.amount!)} تومان');
    }
    return body.toString();
  }

  /// زمان‌بندی یک‌باره نوتیفیکیشن (بدون تکرار) در لحظه [when]
  Future<bool> _scheduleOnce({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime when,
    required String payload,
  }) async {
    final details = _detailsFor(silent: false, persistent: true);
    final scheduleMode = (await _canScheduleExact)
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        payload: payload,
      );
      return true;
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
        return true;
      } catch (_) {
        return false;
      }
    }
  }

  /// زمان‌بندی نوتیفیکیشن تکرارشونده روزانه (در ساعت یادآوری وام) از تاریخ
  /// [first] — فقط برای اقساطی که زمان یادآوری‌شان رسیده است.
  ///
  /// توجه: پلاگین با [DateTimeComponents.time] فقط ساعت/دقیقه را تطبیق می‌دهد
  /// و تاریخ [first] را در محاسبه اولین اجرا نادیده می‌گیرد؛ بنابراین این تابع
  /// نباید برای یادآوری‌های آینده استفاده شود.
  Future<bool> _scheduleRepeating({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime first,
    required String payload,
    required bool silent,
  }) async {
    final details = _detailsFor(silent: silent, persistent: true);
    final scheduleMode = (await _canScheduleExact)
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: first,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: payload,
      );
      return true;
    } catch (_) {
      // در صورت خطای زمان‌بندی دقیق، با حالت inexact تلاش می‌شود
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: first,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: payload,
        );
        return true;
      } catch (_) {
        // نادیده گرفتن؛ در اجرای بعدی برنامه دوباره زمان‌بندی می‌شود
        return false;
      }
    }
  }

  /// نوتیفیکیشن آزمایشی برای بررسی تنظیمات
  Future<void> showTestNotification() async {
    await _plugin.show(
      id: 2147480001,
      title: 'نوتیفیکیشن آزمایشی',
      body: 'تنظیمات نوتیفیکیشن با موفقیت اعمال شد ✅',
      notificationDetails: _details,
    );
  }

  /// اگر برنامه با لمس نوتیفیکیشن اجرا شده باشد، شناسه وام برمی‌گرداند
  Future<int?> launchLoanId() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return loanIdFromPayload(details?.notificationResponse?.payload);
  }
}
