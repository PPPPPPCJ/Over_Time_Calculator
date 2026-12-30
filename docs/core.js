(function (root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory();
  } else {
    root.OvertimeCore = factory();
  }
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
  "use strict";

  const DISTANT_PAST_ISO = "0001-01-01T00:00:00Z";

  const ACCOUNTING_MODES = {
    standard: {
      id: "standard",
      title: "标准工时（底薪+加班）",
      shortTitle: "标准工时",
      summary: "月底薪自动换算时薪，按倍率汇总加班费与预计到手工资"
    },
    hourly: {
      id: "hourly",
      title: "小时工 / 临时工",
      shortTitle: "小时工",
      summary: "直接按小时单价乘以工时计算每日与本周期总收入"
    },
    compOff: {
      id: "compOff",
      title: "纯记调休",
      shortTitle: "记调休",
      summary: "隐藏金额，专注统计加班小时、可调休天数与调休余额"
    }
  };

  const RATE_TYPES = {
    weekday: { id: "weekday", label: "工作日", shortLabel: "平时" },
    weekend: { id: "weekend", label: "周末", shortLabel: "周末" },
    holiday: { id: "holiday", label: "节假日", shortLabel: "节日" }
  };

  const SHIFT_TAGS = [
    { id: "normal", label: "正常", badgeText: null },
    { id: "dayShift", label: "白班", badgeText: "白" },
    { id: "nightShift", label: "夜班", badgeText: "夜" },
    { id: "leave", label: "请假", badgeText: "假" },
    { id: "compOffUsed", label: "调休", badgeText: "调" },
    { id: "rest", label: "休息", badgeText: "休" }
  ];

  const SHIFT_TAG_MAP = Object.fromEntries(SHIFT_TAGS.map((t) => [t.id, t]));

  // ==================== 2025–2027 国务院法定节假日与补班表 ====================
  const HOLIDAY_SCHEDULE = (function buildHolidays() {
    const map = Object.create(null);
    function add(keys, kind, name) {
      const shortBadge =
        kind === "statutoryHoliday" ? name : kind === "holidayRest" ? "休" : "班";
      const recommendedRateType =
        kind === "statutoryHoliday"
          ? "holiday"
          : kind === "holidayRest"
          ? "weekend"
          : "weekday";
      for (const k of keys) {
        map[k] = { dateKey: k, kind, name, shortBadge, recommendedRateType };
      }
    }

    // 2025
    add(["2025-01-01"], "statutoryHoliday", "元旦");
    add(["2025-01-28", "2025-01-29", "2025-01-30", "2025-01-31"], "statutoryHoliday", "春节");
    add(["2025-02-01", "2025-02-02", "2025-02-03", "2025-02-04"], "holidayRest", "春节休");
    add(["2025-01-26", "2025-02-08"], "makeupWorkday", "补班");
    add(["2025-04-04"], "statutoryHoliday", "清明");
    add(["2025-04-05", "2025-04-06"], "holidayRest", "清明休");
    add(["2025-05-01", "2025-05-02"], "statutoryHoliday", "五一");
    add(["2025-05-03", "2025-05-04", "2025-05-05"], "holidayRest", "五一休");
    add(["2025-04-27"], "makeupWorkday", "补班");
    add(["2025-05-31"], "statutoryHoliday", "端午");
    add(["2025-06-01", "2025-06-02"], "holidayRest", "端午休");
    add(["2025-10-01", "2025-10-02", "2025-10-03"], "statutoryHoliday", "国庆");
    add(["2025-10-06"], "statutoryHoliday", "中秋");
    add(["2025-10-04", "2025-10-05", "2025-10-07", "2025-10-08"], "holidayRest", "国庆休");
    add(["2025-09-28", "2025-10-11"], "makeupWorkday", "补班");

    // 2026
    add(["2026-01-01"], "statutoryHoliday", "元旦");
    add(["2026-01-02", "2026-01-03"], "holidayRest", "元旦休");
    add(["2026-01-04"], "makeupWorkday", "补班");
    add(["2026-02-15"], "holidayRest", "春节休");
    add(["2026-02-16", "2026-02-17", "2026-02-18", "2026-02-19"], "statutoryHoliday", "春节");
    add(["2026-02-20", "2026-02-21", "2026-02-22", "2026-02-23"], "holidayRest", "春节休");
    add(["2026-02-14", "2026-02-28"], "makeupWorkday", "补班");
    add(["2026-04-04", "2026-04-06"], "holidayRest", "清明休");
    add(["2026-04-05"], "statutoryHoliday", "清明");
    add(["2026-05-01", "2026-05-02"], "statutoryHoliday", "五一");
    add(["2026-05-03", "2026-05-04", "2026-05-05"], "holidayRest", "五一休");
    add(["2026-05-09"], "makeupWorkday", "补班");
    add(["2026-06-19"], "statutoryHoliday", "端午");
    add(["2026-06-20", "2026-06-21"], "holidayRest", "端午休");
    add(["2026-09-25"], "statutoryHoliday", "中秋");
    add(["2026-09-26", "2026-09-27"], "holidayRest", "中秋休");
    add(["2026-10-01", "2026-10-02", "2026-10-03"], "statutoryHoliday", "国庆");
    add(["2026-10-04", "2026-10-05", "2026-10-06", "2026-10-07"], "holidayRest", "国庆休");
    add(["2026-09-20", "2026-10-10"], "makeupWorkday", "补班");

    // 2027
    add(["2027-01-01"], "statutoryHoliday", "元旦");
    add(["2027-01-02", "2027-01-03"], "holidayRest", "元旦休");
    add(["2027-02-05", "2027-02-06", "2027-02-07", "2027-02-08"], "statutoryHoliday", "春节");
    add(["2027-02-09", "2027-02-10", "2027-02-11", "2027-02-12", "2027-02-13"], "holidayRest", "春节休");
    add(["2027-01-31", "2027-02-14"], "makeupWorkday", "补班");
    add(["2027-04-03", "2027-04-04"], "holidayRest", "清明休");
    add(["2027-04-05"], "statutoryHoliday", "清明");
    add(["2027-05-01", "2027-05-02"], "statutoryHoliday", "五一");
    add(["2027-05-03", "2027-05-04", "2027-05-05"], "holidayRest", "五一休");
    add(["2027-05-08"], "makeupWorkday", "补班");
    add(["2027-06-09"], "statutoryHoliday", "端午");
    add(["2027-09-15"], "statutoryHoliday", "中秋");
    add(["2027-10-01", "2027-10-02", "2027-10-03"], "statutoryHoliday", "国庆");
    add(["2027-10-04", "2027-10-05", "2027-10-06", "2027-10-07"], "holidayRest", "国庆休");
    add(["2027-09-26", "2027-10-09"], "makeupWorkday", "补班");

    return map;
  })();

  function holidayInfo(dateKey) {
    return HOLIDAY_SCHEDULE[dateKey] || null;
  }

  // ==================== 默认设置与数据标准化 ====================
  const DEFAULT_SETTINGS = Object.freeze({
    mode: "standard",
    cycleStartDay: 1,
    baseSalary: 6000,
    useCustomHourlyRate: false,
    customHourlyRate: 30,
    weekdayMultiplier: 1.5,
    weekendMultiplier: 2.0,
    holidayMultiplier: 3.0,
    hourlyModeUsesMultipliers: false,
    hoursPerWorkday: 8.0,
    monthlyHealthLimitHours: 36.0,
    monthlyPaidOvertimeCapHours: 0.0,
    dailyPaidCutoffTime: null,
    dailyWeekdayPaidCapHours: 0.0,
    fixedMonthlyAllowance: 0,
    fixedMonthlyDeduction: 0,
    quickHourPresets: [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 8.0],
    showHoursInMenuBar: true,
    showMoneyOnCalendar: true,
    showShiftBadgeOnCalendar: true,
    showDesktopWidget: true,
    desktopWidgetSize: "medium",
    desktopWidgetAlwaysOnTop: false,
    desktopWidgetLocked: false,
    desktopWidgetOpacity: 0.32,
    desktopWidgetX: null,
    desktopWidgetY: null,
    autoAdvanceAfterQuickSelect: false
  });

  function clamp(val, min, max) {
    return Math.min(max, Math.max(min, val));
  }

  function finiteOr(val, fallback) {
    const n = Number(val);
    return Number.isFinite(n) ? n : fallback;
  }

  function normalizedCutoffTime(raw) {
    if (raw == null) return null;
    const cleaned = String(raw).trim().replace(/：/g, ":");
    if (!cleaned) return null;
    const m = /^(\d{1,2}):(\d{2})$/.exec(cleaned);
    if (!m) return null;
    const h = Number(m[1]);
    const mi = Number(m[2]);
    if (h < 0 || h > 23 || mi < 0 || mi > 59) return null;
    return `${String(h).padStart(2, "0")}:${String(mi).padStart(2, "0")}`;
  }

  function normalizeSettings(raw) {
    const src = raw && typeof raw === "object" ? raw : {};
    const mode = ACCOUNTING_MODES[src.mode] ? src.mode : DEFAULT_SETTINGS.mode;
    const rawPresets = Array.isArray(src.quickHourPresets)
      ? src.quickHourPresets
          .map((v) => Number(v))
          .filter((v) => Number.isFinite(v) && v > 0 && v <= 24)
      : [];
    return {
      mode,
      cycleStartDay: clamp(Math.round(finiteOr(src.cycleStartDay, DEFAULT_SETTINGS.cycleStartDay)), 1, 28),
      baseSalary: Math.max(0, finiteOr(src.baseSalary, DEFAULT_SETTINGS.baseSalary)),
      useCustomHourlyRate: Boolean(src.useCustomHourlyRate ?? DEFAULT_SETTINGS.useCustomHourlyRate),
      customHourlyRate: Math.max(0, finiteOr(src.customHourlyRate, DEFAULT_SETTINGS.customHourlyRate)),
      weekdayMultiplier: Math.max(0.1, finiteOr(src.weekdayMultiplier, DEFAULT_SETTINGS.weekdayMultiplier)),
      weekendMultiplier: Math.max(0.1, finiteOr(src.weekendMultiplier, DEFAULT_SETTINGS.weekendMultiplier)),
      holidayMultiplier: Math.max(0.1, finiteOr(src.holidayMultiplier, DEFAULT_SETTINGS.holidayMultiplier)),
      hourlyModeUsesMultipliers: Boolean(src.hourlyModeUsesMultipliers ?? DEFAULT_SETTINGS.hourlyModeUsesMultipliers),
      hoursPerWorkday: clamp(finiteOr(src.hoursPerWorkday, DEFAULT_SETTINGS.hoursPerWorkday), 1, 24),
      monthlyHealthLimitHours: clamp(finiteOr(src.monthlyHealthLimitHours, DEFAULT_SETTINGS.monthlyHealthLimitHours), 1, 300),
      monthlyPaidOvertimeCapHours: clamp(finiteOr(src.monthlyPaidOvertimeCapHours, DEFAULT_SETTINGS.monthlyPaidOvertimeCapHours), 0, 300),
      dailyPaidCutoffTime: normalizedCutoffTime(src.dailyPaidCutoffTime),
      dailyWeekdayPaidCapHours: clamp(finiteOr(src.dailyWeekdayPaidCapHours, DEFAULT_SETTINGS.dailyWeekdayPaidCapHours), 0, 24),
      fixedMonthlyAllowance: Math.max(0, finiteOr(src.fixedMonthlyAllowance, DEFAULT_SETTINGS.fixedMonthlyAllowance)),
      fixedMonthlyDeduction: Math.max(0, finiteOr(src.fixedMonthlyDeduction, DEFAULT_SETTINGS.fixedMonthlyDeduction)),
      quickHourPresets: rawPresets.length > 0 ? rawPresets.slice(0, 8) : [...DEFAULT_SETTINGS.quickHourPresets],
      showHoursInMenuBar: Boolean(src.showHoursInMenuBar ?? DEFAULT_SETTINGS.showHoursInMenuBar),
      showMoneyOnCalendar: Boolean(src.showMoneyOnCalendar ?? DEFAULT_SETTINGS.showMoneyOnCalendar),
      showShiftBadgeOnCalendar: Boolean(src.showShiftBadgeOnCalendar ?? DEFAULT_SETTINGS.showShiftBadgeOnCalendar),
      showDesktopWidget: Boolean(src.showDesktopWidget ?? DEFAULT_SETTINGS.showDesktopWidget),
      desktopWidgetSize: src.desktopWidgetSize === "small" ? "small" : "medium",
      desktopWidgetAlwaysOnTop: Boolean(src.desktopWidgetAlwaysOnTop ?? DEFAULT_SETTINGS.desktopWidgetAlwaysOnTop),
      desktopWidgetLocked: Boolean(src.desktopWidgetLocked ?? DEFAULT_SETTINGS.desktopWidgetLocked),
      desktopWidgetOpacity: clamp(finiteOr(src.desktopWidgetOpacity, DEFAULT_SETTINGS.desktopWidgetOpacity), 0, 1),
      desktopWidgetX: src.desktopWidgetX == null ? null : finiteOr(src.desktopWidgetX, null),
      desktopWidgetY: src.desktopWidgetY == null ? null : finiteOr(src.desktopWidgetY, null),
      autoAdvanceAfterQuickSelect: Boolean(src.autoAdvanceAfterQuickSelect ?? DEFAULT_SETTINGS.autoAdvanceAfterQuickSelect)
    };
  }

  function effectiveHourlyRate(settings) {
    if (settings.mode === "hourly") return settings.customHourlyRate;
    if (settings.mode === "compOff") return 0;
    if (settings.useCustomHourlyRate) return settings.customHourlyRate;
    if (settings.hoursPerWorkday <= 0) return 0;
    return settings.baseSalary / 21.75 / settings.hoursPerWorkday;
  }

  function multiplierFor(settings, rateType) {
    if (rateType === "weekend") return settings.weekendMultiplier;
    if (rateType === "holiday") return settings.holidayMultiplier;
    return settings.weekdayMultiplier;
  }

  function hasSameRateParameters(a, b) {
    return (
      a.mode === b.mode &&
      Math.abs(a.baseSalary - b.baseSalary) < 0.001 &&
      Boolean(a.useCustomHourlyRate) === Boolean(b.useCustomHourlyRate) &&
      Math.abs(a.customHourlyRate - b.customHourlyRate) < 0.001 &&
      Math.abs(a.weekdayMultiplier - b.weekdayMultiplier) < 0.001 &&
      Math.abs(a.weekendMultiplier - b.weekendMultiplier) < 0.001 &&
      Math.abs(a.holidayMultiplier - b.holidayMultiplier) < 0.001 &&
      Boolean(a.hourlyModeUsesMultipliers) === Boolean(b.hourlyModeUsesMultipliers) &&
      Math.abs(a.hoursPerWorkday - b.hoursPerWorkday) < 0.001 &&
      Math.abs((a.monthlyPaidOvertimeCapHours || 0) - (b.monthlyPaidOvertimeCapHours || 0)) < 0.001 &&
      normalizedCutoffTime(a.dailyPaidCutoffTime) === normalizedCutoffTime(b.dailyPaidCutoffTime) &&
      Math.abs((a.dailyWeekdayPaidCapHours || 0) - (b.dailyWeekdayPaidCapHours || 0)) < 0.001 &&
      Math.abs(a.fixedMonthlyAllowance - b.fixedMonthlyAllowance) < 0.001 &&
      Math.abs(a.fixedMonthlyDeduction - b.fixedMonthlyDeduction) < 0.001
    );
  }

  function toRateSnapshot(settings, lockedAtISO) {
    return {
      mode: settings.mode,
      baseSalary: settings.baseSalary,
      useCustomHourlyRate: settings.useCustomHourlyRate,
      customHourlyRate: settings.customHourlyRate,
      weekdayMultiplier: settings.weekdayMultiplier,
      weekendMultiplier: settings.weekendMultiplier,
      holidayMultiplier: settings.holidayMultiplier,
      hourlyModeUsesMultipliers: settings.hourlyModeUsesMultipliers,
      hoursPerWorkday: settings.hoursPerWorkday,
      monthlyPaidOvertimeCapHours: settings.monthlyPaidOvertimeCapHours || 0,
      dailyPaidCutoffTime: normalizedCutoffTime(settings.dailyPaidCutoffTime),
      dailyWeekdayPaidCapHours: settings.dailyWeekdayPaidCapHours || 0,
      fixedMonthlyAllowance: settings.fixedMonthlyAllowance,
      fixedMonthlyDeduction: settings.fixedMonthlyDeduction,
      lockedAt: lockedAtISO || new Date().toISOString()
    };
  }

  function applyingRateSnapshot(settings, snap) {
    return {
      ...settings,
      mode: ACCOUNTING_MODES[snap.mode] ? snap.mode : settings.mode,
      baseSalary: Math.max(0, finiteOr(snap.baseSalary, settings.baseSalary)),
      useCustomHourlyRate: Boolean(snap.useCustomHourlyRate),
      customHourlyRate: Math.max(0, finiteOr(snap.customHourlyRate, settings.customHourlyRate)),
      weekdayMultiplier: Math.max(0.1, finiteOr(snap.weekdayMultiplier, settings.weekdayMultiplier)),
      weekendMultiplier: Math.max(0.1, finiteOr(snap.weekendMultiplier, settings.weekendMultiplier)),
      holidayMultiplier: Math.max(0.1, finiteOr(snap.holidayMultiplier, settings.holidayMultiplier)),
      hourlyModeUsesMultipliers: Boolean(snap.hourlyModeUsesMultipliers),
      hoursPerWorkday: clamp(finiteOr(snap.hoursPerWorkday, settings.hoursPerWorkday), 1, 24),
      monthlyPaidOvertimeCapHours: clamp(finiteOr(snap.monthlyPaidOvertimeCapHours, 0), 0, 300),
      dailyPaidCutoffTime: normalizedCutoffTime(snap.dailyPaidCutoffTime),
      dailyWeekdayPaidCapHours: clamp(finiteOr(snap.dailyWeekdayPaidCapHours, 0), 0, 24),
      fixedMonthlyAllowance: Math.max(0, finiteOr(snap.fixedMonthlyAllowance, settings.fixedMonthlyAllowance)),
      fixedMonthlyDeduction: Math.max(0, finiteOr(snap.fixedMonthlyDeduction, settings.fixedMonthlyDeduction))
    };
  }

  function sharedSettingsSignature(s) {
    return JSON.stringify({
      mode: s.mode,
      cycleStartDay: s.cycleStartDay,
      baseSalary: s.baseSalary,
      useCustomHourlyRate: s.useCustomHourlyRate,
      customHourlyRate: s.customHourlyRate,
      weekdayMultiplier: s.weekdayMultiplier,
      weekendMultiplier: s.weekendMultiplier,
      holidayMultiplier: s.holidayMultiplier,
      hourlyModeUsesMultipliers: s.hourlyModeUsesMultipliers,
      hoursPerWorkday: s.hoursPerWorkday,
      monthlyHealthLimitHours: s.monthlyHealthLimitHours,
      monthlyPaidOvertimeCapHours: s.monthlyPaidOvertimeCapHours || 0,
      dailyPaidCutoffTime: normalizedCutoffTime(s.dailyPaidCutoffTime),
      dailyWeekdayPaidCapHours: s.dailyWeekdayPaidCapHours || 0,
      fixedMonthlyAllowance: s.fixedMonthlyAllowance,
      fixedMonthlyDeduction: s.fixedMonthlyDeduction,
      quickHourPresets: s.quickHourPresets,
      showMoneyOnCalendar: s.showMoneyOnCalendar,
      showShiftBadgeOnCalendar: s.showShiftBadgeOnCalendar
    });
  }

  function hasCustomSharedSettings(settings) {
    return sharedSettingsSignature(settings) !== sharedSettingsSignature(DEFAULT_SETTINGS);
  }

  // ==================== 日期与考勤周期工具 ====================
  function pad2(n) {
    return String(n).padStart(2, "0");
  }

  function dateKeyFromDate(d) {
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
  }

  function makeDate(year, month, day) {
    return new Date(year, month - 1, day, 12, 0, 0, 0);
  }

  function parseDateKey(key) {
    if (typeof key !== "string") return null;
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(key.trim());
    if (!m) return null;
    const y = Number(m[1]);
    const mo = Number(m[2]);
    const d = Number(m[3]);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    const dt = makeDate(y, mo, d);
    if (dt.getFullYear() !== y || dt.getMonth() + 1 !== mo || dt.getDate() !== d) return null;
    return dt;
  }

  function daysInMonth(year, month) {
    return new Date(year, month, 0).getDate();
  }

  // 1 = 周日, 2 = 周一 ... 7 = 周六 (aligns with Apple Calendar)
  function weekday(date) {
    return date.getDay() + 1;
  }

  function weekdayChineseLabel(date) {
    const labels = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"];
    return labels[weekday(date)] || "";
  }

  function isNaturalWeekend(date) {
    const wd = weekday(date);
    return wd === 1 || wd === 7;
  }

  function defaultRateTypeForKey(key) {
    const special = holidayInfo(key);
    if (special) return special.recommendedRateType;
    const dt = parseDateKey(key);
    if (!dt) return "weekday";
    return isNaturalWeekend(dt) ? "weekend" : "weekday";
  }

  function shiftDateKey(key, deltaDays) {
    const dt = parseDateKey(key);
    if (!dt) return null;
    dt.setDate(dt.getDate() + deltaDays);
    return dateKeyFromDate(dt);
  }

  function shiftYearMonth(year, month, delta) {
    const total = year * 12 + (month - 1) + delta;
    const nextYear = Math.floor(total / 12);
    const nextMonth = ((total % 12) + 12) % 12 + 1;
    return { year: nextYear, month: nextMonth };
  }

  function anchorYearMonth(date, cycleStartDay) {
    const y = date.getFullYear();
    const m = date.getMonth() + 1;
    const d = date.getDate();
    const clampedStart = clamp(Math.round(finiteOr(cycleStartDay, 1)), 1, 28);
    if (clampedStart > 1 && d >= clampedStart) {
      return m === 12 ? { year: y + 1, month: 1 } : { year: y, month: m + 1 };
    }
    return { year: y, month: m };
  }

  function cycleRange(anchorYear, anchorMonth, cycleStartDay) {
    const clampedStart = clamp(Math.round(finiteOr(cycleStartDay, 1)), 1, 28);
    let startDate;
    let endDate;
    let isNaturalMonth;

    if (clampedStart === 1) {
      startDate = makeDate(anchorYear, anchorMonth, 1);
      endDate = makeDate(anchorYear, anchorMonth, daysInMonth(anchorYear, anchorMonth));
      isNaturalMonth = true;
    } else {
      const prevMonth = anchorMonth === 1 ? 12 : anchorMonth - 1;
      const prevYear = anchorMonth === 1 ? anchorYear - 1 : anchorYear;
      const startDay = Math.min(clampedStart, daysInMonth(prevYear, prevMonth));
      const endDay = Math.min(clampedStart - 1, daysInMonth(anchorYear, anchorMonth));
      startDate = makeDate(prevYear, prevMonth, startDay);
      endDate = makeDate(anchorYear, anchorMonth, endDay);
      isNaturalMonth = false;
    }

    const startKey = dateKeyFromDate(startDate);
    const endKey = dateKeyFromDate(endDate);
    const cycleKey = `${String(anchorYear).padStart(4, "0")}-${pad2(anchorMonth)}`;
    return {
      anchorYear,
      anchorMonth,
      startDate,
      endDate,
      startKey,
      endKey,
      isNaturalMonth,
      cycleKey,
      shortSpanText: `${startKey.slice(5)} ~ ${endKey.slice(5)}`,
      title: `${anchorYear}年${anchorMonth}月`,
      subtitle: isNaturalMonth
        ? "自然月（1日 – 月底）"
        : `考勤周期 ${startKey.slice(5)} 至 ${endKey.slice(5)}`
    };
  }

  function calendarGridDays(cycle) {
    const result = [];
    const startWd = weekday(cycle.startDate);
    const leadingEmpty = (startWd + 5) % 7;
    for (let i = 0; i < leadingEmpty; i++) result.push(null);

    const cursor = new Date(cycle.startDate.getTime());
    while (dateKeyFromDate(cursor) <= cycle.endKey) {
      result.push(new Date(cursor.getTime()));
      cursor.setDate(cursor.getDate() + 1);
    }

    while (result.length % 7 !== 0) result.push(null);
    return result;
  }

  // ==================== DailyEntry 与调休防误点状态机 ====================
  function createEntry(dateKey, overrides) {
    const raw = overrides && typeof overrides === "object" ? overrides : {};
    const overtimeMinutes = Math.max(0, Math.round(finiteOr(raw.overtimeMinutes, 0)));
    const compOffUsedMinutes = Math.max(0, Math.round(finiteOr(raw.compOffUsedMinutes, 0)));
    const rateType = RATE_TYPES[raw.rateType] ? raw.rateType : defaultRateTypeForKey(dateKey);
    const shiftTag = SHIFT_TAG_MAP[raw.shiftTag] ? raw.shiftTag : "normal";
    return {
      dateKey,
      overtimeMinutes,
      rateType,
      shiftTag,
      compOffUsedMinutes,
      compOffUsedIsAutoFilled: compOffUsedMinutes > 0 ? Boolean(raw.compOffUsedIsAutoFilled) : false,
      convertOvertimeToCompOff: overtimeMinutes > 0 ? Boolean(raw.convertOvertimeToCompOff) : false,
      startTime: typeof raw.startTime === "string" && raw.startTime ? raw.startTime : null,
      endTime: typeof raw.endTime === "string" && raw.endTime ? raw.endTime : null,
      crossesMidnight: Boolean(raw.crossesMidnight),
      breakMinutes: Math.max(0, Math.round(finiteOr(raw.breakMinutes, 0))),
      allowance: Math.max(0, finiteOr(raw.allowance, 0)),
      deduction: Math.max(0, finiteOr(raw.deduction, 0)),
      note: typeof raw.note === "string" ? raw.note : "",
      updatedAt: typeof raw.updatedAt === "string" && raw.updatedAt ? raw.updatedAt : new Date().toISOString()
    };
  }

  function isEffectivelyEmpty(entry) {
    if (!entry) return true;
    return (
      entry.overtimeMinutes === 0 &&
      entry.compOffUsedMinutes === 0 &&
      entry.shiftTag === "normal" &&
      entry.allowance === 0 &&
      entry.deduction === 0 &&
      String(entry.note || "").trim() === ""
    );
  }

  function transitioningShiftTag(entry, newTag, defaultCompOffMinutes) {
    if (newTag === entry.shiftTag) {
      return {
        type: "applied",
        entry: { ...entry },
        autoFilledCompOffMinutes: 0,
        clearedAutoCompOffMinutes: 0
      };
    }

    if (newTag === "compOffUsed") {
      const next = { ...entry, shiftTag: "compOffUsed" };
      const autoMinutes = Math.max(0, Math.round(finiteOr(defaultCompOffMinutes, 0)));
      if (next.compOffUsedMinutes === 0 && autoMinutes > 0) {
        next.compOffUsedMinutes = autoMinutes;
        next.compOffUsedIsAutoFilled = true;
        return {
          type: "applied",
          entry: next,
          autoFilledCompOffMinutes: autoMinutes,
          clearedAutoCompOffMinutes: 0
        };
      }
      return {
        type: "applied",
        entry: next,
        autoFilledCompOffMinutes: 0,
        clearedAutoCompOffMinutes: 0
      };
    }

    if (entry.shiftTag === "compOffUsed" && entry.compOffUsedMinutes > 0) {
      if (entry.compOffUsedIsAutoFilled) {
        const cleared = entry.compOffUsedMinutes;
        const next = {
          ...entry,
          shiftTag: newTag,
          compOffUsedMinutes: 0,
          compOffUsedIsAutoFilled: false
        };
        return {
          type: "applied",
          entry: next,
          autoFilledCompOffMinutes: 0,
          clearedAutoCompOffMinutes: cleared
        };
      }
      return {
        type: "needsManualCompOffConfirmation",
        targetTag: newTag,
        manualCompOffMinutes: entry.compOffUsedMinutes
      };
    }

    const next = { ...entry, shiftTag: newTag };
    if (next.compOffUsedMinutes === 0) next.compOffUsedIsAutoFilled = false;
    return {
      type: "applied",
      entry: next,
      autoFilledCompOffMinutes: 0,
      clearedAutoCompOffMinutes: 0
    };
  }

  function resolvingManualCompOffShiftChange(entry, newTag, keepManualCompOff) {
    const next = {
      ...entry,
      shiftTag: newTag,
      compOffUsedIsAutoFilled: false
    };
    if (!keepManualCompOff) {
      next.compOffUsedMinutes = 0;
    }
    return next;
  }

  function updatingExtras(entry, newCompOffMinutes, allowance, deduction, note) {
    const clampedCompOff = Math.max(0, Math.round(finiteOr(newCompOffMinutes, 0)));
    const next = { ...entry };
    if (clampedCompOff === 0) {
      next.compOffUsedMinutes = 0;
      next.compOffUsedIsAutoFilled = false;
    } else if (clampedCompOff !== entry.compOffUsedMinutes) {
      next.compOffUsedMinutes = clampedCompOff;
      next.compOffUsedIsAutoFilled = false;
    } else {
      next.compOffUsedMinutes = clampedCompOff;
    }
    next.allowance = Math.max(0, finiteOr(allowance, 0));
    next.deduction = Math.max(0, finiteOr(deduction, 0));
    next.note = String(note || "").trim();
    return next;
  }

  // ==================== 算薪、汇总、趋势与 CSV 导出 ====================
  function round2(v) {
    return Math.round((v + Number.EPSILON) * 100) / 100;
  }

  function formatHours(minutes) {
    const m = Math.round(finiteOr(minutes, 0));
    const hours = m / 60;
    if (m % 60 === 0) return String(m / 60);
    if (m % 30 === 0) return hours.toFixed(1);
    return hours.toFixed(2);
  }

  function formatMoney(amount) {
    const n = finiteOr(amount, 0);
    if (Math.abs(n - Math.round(n)) < 0.005) return String(Math.round(n));
    return n.toFixed(2);
  }

  function parseTimeToMinutes(str) {
    const m = /^(\d{2}):(\d{2})$/.exec(String(str || "").trim());
    if (!m) return null;
    const h = Number(m[1]);
    const mi = Number(m[2]);
    if (h < 0 || h > 23 || mi < 0 || mi > 59) return null;
    return h * 60 + mi;
  }

  function formatClockTime(date) {
    return `${pad2(date.getHours())}:${pad2(date.getMinutes())}`;
  }

  function calculateTimeRange(startTime, endTime, breakMinutes) {
    const s = parseTimeToMinutes(startTime);
    if (s === null) throw new Error(`时间格式无效（需 HH:MM）：${startTime}`);
    const e = parseTimeToMinutes(endTime);
    if (e === null) throw new Error(`时间格式无效（需 HH:MM）：${endTime}`);
    if (s === e) throw new Error("开始时间与结束时间不能相同");
    const crossesMidnight = e < s;
    const rawMinutes = crossesMidnight ? 1440 - s + e : e - s;
    const clampedBreak = Math.max(0, Math.round(finiteOr(breakMinutes, 0)));
    if (clampedBreak >= rawMinutes) {
      throw new Error(`休息扣减（${clampedBreak} 分钟）必须小于总跨度（${rawMinutes} 分钟）`);
    }
    return {
      rawMinutes,
      durationMinutes: rawMinutes - clampedBreak,
      crossesMidnight
    };
  }

  function payForMinutes(minutes, rateType, settings) {
    if (!minutes || minutes <= 0) return 0;
    const hours = minutes / 60;
    if (settings.mode === "compOff") return 0;
    if (settings.mode === "standard") {
      return round2(hours * effectiveHourlyRate(settings) * multiplierFor(settings, rateType));
    }
    const mult = settings.hourlyModeUsesMultipliers ? multiplierFor(settings, rateType) : 1.0;
    return round2(hours * effectiveHourlyRate(settings) * mult);
  }

  function dailyCutoffSplit(entry, settings) {
    if (!entry || !entry.overtimeMinutes || entry.overtimeMinutes <= 0 || settings.mode === "compOff" || entry.convertOvertimeToCompOff) {
      return { eligibleMinutes: 0, dailyCutoffCompOffMinutes: 0 };
    }

    const cutoffStr = normalizedCutoffTime(settings.dailyPaidCutoffTime);
    if (entry.startTime && entry.endTime && cutoffStr) {
      const sMin = parseTimeToMinutes(entry.startTime);
      const eMin = parseTimeToMinutes(entry.endTime);
      const cutoffMin = parseTimeToMinutes(cutoffStr);
      if (sMin !== null && eMin !== null && cutoffMin !== null) {
        const rawEnd = entry.crossesMidnight || eMin < sMin ? eMin + 1440 : eMin;
        const rawBefore = Math.max(0, Math.min(rawEnd, cutoffMin) - sMin);
        const rawAfter = Math.max(0, rawEnd - Math.max(sMin, cutoffMin));
        const breakMin = Math.max(0, Math.round(finiteOr(entry.breakMinutes, 0)));
        const remainingBreak = Math.max(0, breakMin - rawBefore);
        const netAfter = Math.max(0, rawAfter - remainingBreak);
        const cutoffCompOff = Math.min(entry.overtimeMinutes, netAfter);
        return {
          eligibleMinutes: entry.overtimeMinutes - cutoffCompOff,
          dailyCutoffCompOffMinutes: cutoffCompOff
        };
      }
    }

    if (entry.rateType === "weekday" && settings.dailyWeekdayPaidCapHours > 0) {
      const capMin = Math.round(settings.dailyWeekdayPaidCapHours * 60);
      const eligible = Math.min(entry.overtimeMinutes, capMin);
      return {
        eligibleMinutes: eligible,
        dailyCutoffCompOffMinutes: entry.overtimeMinutes - eligible
      };
    }

    return { eligibleMinutes: entry.overtimeMinutes, dailyCutoffCompOffMinutes: 0 };
  }

  function payForEntry(entry, settings) {
    if (!entry || entry.overtimeMinutes <= 0 || entry.convertOvertimeToCompOff) return 0;
    const split = dailyCutoffSplit(entry, settings);
    return payForMinutes(split.eligibleMinutes, entry.rateType, settings);
  }

  function makeAllocation(
    dateKey,
    totalOvertimeMinutes,
    paidMinutes,
    manualCompOffMinutes,
    dailyCutoffCompOffMinutes,
    overflowCompOffMinutes,
    pay
  ) {
    const compOffEarnedMinutes = manualCompOffMinutes + dailyCutoffCompOffMinutes + overflowCompOffMinutes;
    return {
      dateKey,
      totalOvertimeMinutes,
      paidMinutes,
      manualCompOffMinutes,
      dailyCutoffCompOffMinutes,
      overflowCompOffMinutes,
      compOffEarnedMinutes,
      pay,
      isFullyConvertedToCompOff: totalOvertimeMinutes > 0 && paidMinutes === 0,
      isPartiallyConvertedToCompOff: paidMinutes > 0 && compOffEarnedMinutes > 0
    };
  }

  function allocateCycleEntries(cycleEntries, settings) {
    const sorted = (cycleEntries || [])
      .filter((e) => e && e.overtimeMinutes > 0)
      .sort((a, b) => (a.dateKey < b.dateKey ? -1 : a.dateKey > b.dateKey ? 1 : 0));
    const map = {};

    if (settings.mode === "compOff") {
      for (const e of sorted) {
        map[e.dateKey] = makeAllocation(e.dateKey, e.overtimeMinutes, 0, 0, 0, e.overtimeMinutes, 0);
      }
      return map;
    }

    const payable = [];
    for (const e of sorted) {
      if (e.convertOvertimeToCompOff) {
        map[e.dateKey] = makeAllocation(e.dateKey, e.overtimeMinutes, 0, e.overtimeMinutes, 0, 0, 0);
      } else {
        const split = dailyCutoffSplit(e, settings);
        payable.push({ entry: e, eligibleMin: split.eligibleMinutes, dailyCutoffMin: split.dailyCutoffCompOffMinutes });
      }
    }

    const capMinutes =
      settings.monthlyPaidOvertimeCapHours > 0
        ? Math.round(settings.monthlyPaidOvertimeCapHours * 60)
        : 0;

    if (capMinutes <= 0) {
      for (const item of payable) {
        map[item.entry.dateKey] = makeAllocation(
          item.entry.dateKey,
          item.entry.overtimeMinutes,
          item.eligibleMin,
          0,
          item.dailyCutoffMin,
          0,
          payForMinutes(item.eligibleMin, item.entry.rateType, settings)
        );
      }
      return map;
    }

    let holidayPaidMinutes = 0;
    for (const item of payable) {
      if (item.entry.rateType !== "holiday") continue;
      holidayPaidMinutes += item.eligibleMin;
      map[item.entry.dateKey] = makeAllocation(
        item.entry.dateKey,
        item.entry.overtimeMinutes,
        item.eligibleMin,
        0,
        item.dailyCutoffMin,
        0,
        payForMinutes(item.eligibleMin, item.entry.rateType, settings)
      );
    }

    let remainingCap = Math.max(0, capMinutes - holidayPaidMinutes);
    for (const item of payable) {
      if (item.entry.rateType === "holiday") continue;
      const paidMin = Math.min(item.eligibleMin, remainingCap);
      const overflowMin = item.eligibleMin - paidMin;
      remainingCap -= paidMin;
      map[item.entry.dateKey] = makeAllocation(
        item.entry.dateKey,
        item.entry.overtimeMinutes,
        paidMin,
        0,
        item.dailyCutoffMin,
        overflowMin,
        payForMinutes(paidMin, item.entry.rateType, settings)
      );
    }

    return map;
  }

  function effectiveSettings(cycle, globalSettings, cycleSnapshots) {
    const snaps = cycleSnapshots || {};
    const snap = snaps[cycle.cycleKey];
    if (snap) {
      return { settings: applyingRateSnapshot(globalSettings, snap), isLocked: true };
    }
    return { settings: globalSettings, isLocked: false };
  }

  function summarize(entries, cycle, globalSettings, cycleSnapshots) {
    const resolved = effectiveSettings(cycle, globalSettings, cycleSnapshots);
    const settings = resolved.settings;

    const allEntryList = Object.values(entries || {});
    const cycleEntries = allEntryList.filter(
      (entry) => entry.dateKey >= cycle.startKey && entry.dateKey <= cycle.endKey
    );
    const allocations = allocateCycleEntries(cycleEntries, settings);

    let totalMin = 0;
    let paidMin = 0;
    let manualCompEarned = 0;
    let dailyCutoffCompEarned = 0;
    let overflowCompEarned = 0;
    let weekdayMin = 0;
    let weekendMin = 0;
    let holidayMin = 0;
    let recordedDays = 0;
    let leaveDays = 0;
    let weightedHoursRaw = 0;
    let overtimePayRaw = 0;
    let dailyAllowance = 0;
    let dailyDeduction = 0;
    let cycleCompUsed = 0;

    for (const entry of cycleEntries) {
      if (entry.overtimeMinutes > 0) {
        recordedDays += 1;
        totalMin += entry.overtimeMinutes;
        const alloc = allocations[entry.dateKey];
        const entryPaidMin = alloc ? alloc.paidMinutes : 0;
        paidMin += entryPaidMin;
        manualCompEarned += alloc ? alloc.manualCompOffMinutes : 0;
        dailyCutoffCompEarned += alloc ? alloc.dailyCutoffCompOffMinutes : 0;
        overflowCompEarned += alloc ? alloc.overflowCompOffMinutes : 0;
        overtimePayRaw += alloc ? alloc.pay : 0;

        weightedHoursRaw += (entryPaidMin / 60) * multiplierFor(settings, entry.rateType);

        if (entry.rateType === "weekday") weekdayMin += entry.overtimeMinutes;
        else if (entry.rateType === "weekend") weekendMin += entry.overtimeMinutes;
        else if (entry.rateType === "holiday") holidayMin += entry.overtimeMinutes;
      }

      if (entry.shiftTag === "leave") leaveDays += 1;
      cycleCompUsed += entry.compOffUsedMinutes || 0;
      dailyAllowance += entry.allowance || 0;
      dailyDeduction += entry.deduction || 0;
    }

    const cycleCompEarned = manualCompEarned + dailyCutoffCompEarned + overflowCompEarned;

    // 跨周期精确累计可调休池余额（严格遵守每个历史周期各自的计薪模式与上限快照）
    const groupedByCycle = Object.create(null);
    let allTimeUsed = 0;
    for (const entry of allEntryList) {
      allTimeUsed += entry.compOffUsedMinutes || 0;
      if (!entry.overtimeMinutes || entry.overtimeMinutes <= 0) continue;
      const dt = parseDateKey(entry.dateKey);
      if (!dt) continue;
      const a = anchorYearMonth(dt, globalSettings.cycleStartDay);
      const cRange = cycleRange(a.year, a.month, globalSettings.cycleStartDay);
      if (!groupedByCycle[cRange.cycleKey]) {
        groupedByCycle[cRange.cycleKey] = { cycle: cRange, items: [] };
      }
      groupedByCycle[cRange.cycleKey].items.push(entry);
    }

    let allTimeEarned = 0;
    for (const bucket of Object.values(groupedByCycle)) {
      const eff = effectiveSettings(bucket.cycle, globalSettings, cycleSnapshots).settings;
      const allocs = allocateCycleEntries(bucket.items, eff);
      for (const a of Object.values(allocs)) {
        allTimeEarned += a.compOffEarnedMinutes;
      }
    }

    const overtimePay = round2(overtimePayRaw);
    const allowanceTotal = round2(dailyAllowance);
    const deductionTotal = round2(dailyDeduction);

    let estimatedTotalPay = 0;
    if (settings.mode === "standard") {
      estimatedTotalPay = round2(
        settings.baseSalary +
          overtimePay +
          settings.fixedMonthlyAllowance +
          allowanceTotal -
          settings.fixedMonthlyDeduction -
          deductionTotal
      );
    } else if (settings.mode === "hourly") {
      estimatedTotalPay = round2(
        overtimePay +
          settings.fixedMonthlyAllowance +
          allowanceTotal -
          settings.fixedMonthlyDeduction -
          deductionTotal
      );
    }

    const paidCapHours = settings.mode === "compOff" ? 0 : settings.monthlyPaidOvertimeCapHours || 0;
    const paidCapMinutes = paidCapHours > 0 ? Math.round(paidCapHours * 60) : 0;
    const limitBaseHours = paidCapHours > 0 ? paidCapHours : settings.monthlyHealthLimitHours;
    const limitMinutes = limitBaseHours * 60;
    const ratio = limitMinutes > 0 ? totalMin / limitMinutes : 0;
    const healthLevel = ratio > 1.0 ? "exceeded" : ratio >= 0.8 ? "warning" : "normal";

    return {
      cycle,
      totalOvertimeMinutes: totalMin,
      totalOvertimeHours: round2(totalMin / 60),
      paidOvertimeMinutes: paidMin,
      manualCompOffEarnedMinutes: manualCompEarned,
      dailyCutoffCompOffEarnedMinutes: dailyCutoffCompEarned,
      overflowCompOffEarnedMinutes: overflowCompEarned,
      paidCapHours,
      paidCapMinutes,
      weekdayMinutes: weekdayMin,
      weekendMinutes: weekendMin,
      holidayMinutes: holidayMin,
      recordedDaysCount: recordedDays,
      leaveDaysCount: leaveDays,
      weightedHours: round2(weightedHoursRaw),
      overtimePay,
      dailyAllowanceTotal: allowanceTotal,
      dailyDeductionTotal: deductionTotal,
      estimatedTotalPay,
      cycleCompOffEarnedMinutes: cycleCompEarned,
      cycleCompOffUsedMinutes: cycleCompUsed,
      allTimeRemainingCompOffMinutes: allTimeEarned - allTimeUsed,
      healthUsageRatio: ratio,
      healthLevel,
      isRateLocked: resolved.isLocked,
      effectiveBaseSalary: settings.baseSalary,
      entryAllocations: allocations
    };
  }

  function recordedEntries(cycle, entries) {
    return Object.values(entries || {})
      .filter(
        (e) => e.dateKey >= cycle.startKey && e.dateKey <= cycle.endKey && !isEffectivelyEmpty(e)
      )
      .sort((a, b) => (a.dateKey < b.dateKey ? -1 : a.dateKey > b.dateKey ? 1 : 0));
  }

  function recentCyclesTrend(entries, anchorYear, anchorMonth, count, settings, cycleSnapshots) {
    const safeCount = Math.max(1, count || 6);
    const result = [];
    for (let offset = -(safeCount - 1); offset <= 0; offset++) {
      const ym = shiftYearMonth(anchorYear, anchorMonth, offset);
      const c = cycleRange(ym.year, ym.month, settings.cycleStartDay);
      const sum = summarize(entries, c, settings, cycleSnapshots);
      result.push({
        cycleKey: c.cycleKey,
        anchorYear: ym.year,
        anchorMonth: ym.month,
        shortLabel: `${ym.month}月`,
        totalMinutes: sum.totalOvertimeMinutes,
        overtimePay: sum.overtimePay,
        recordedDays: sum.recordedDaysCount
      });
    }
    return result;
  }

  function summarizeYear(entries, year, settings, cycleSnapshots) {
    let totalMin = 0;
    let weekdayMin = 0;
    let weekendMin = 0;
    let holidayMin = 0;
    let recordedDays = 0;
    let totalPay = 0;
    let activeMonths = 0;

    for (let month = 1; month <= 12; month++) {
      const c = cycleRange(year, month, settings.cycleStartDay);
      const sum = summarize(entries, c, settings, cycleSnapshots);
      if (sum.totalOvertimeMinutes > 0 || sum.recordedDaysCount > 0) activeMonths += 1;
      totalMin += sum.totalOvertimeMinutes;
      weekdayMin += sum.weekdayMinutes;
      weekendMin += sum.weekendMinutes;
      holidayMin += sum.holidayMinutes;
      recordedDays += sum.recordedDaysCount;
      totalPay += sum.overtimePay;
    }

    return {
      year,
      totalMinutes: totalMin,
      weekdayMinutes: weekdayMin,
      weekendMinutes: weekendMin,
      holidayMinutes: holidayMin,
      recordedDaysCount: recordedDays,
      totalOvertimePay: round2(totalPay),
      activeMonthsCount: activeMonths,
      averageMonthlyHours: activeMonths > 0 ? round2(totalMin / 60 / activeMonths) : 0
    };
  }

  function sanitizeCsvCell(raw) {
    let val = String(raw == null ? "" : raw);
    if (val.length > 0 && ["=", "+", "-", "@", "\t", "\r"].includes(val[0])) {
      val = "'" + val;
    }
    return `"${val.replace(/"/g, '""')}"`;
  }

  function exportCSV(entries, cycle, globalSettings, cycleSnapshots) {
    const resolved = effectiveSettings(cycle, globalSettings, cycleSnapshots);
    const settings = resolved.settings;
    const summary = summarize(entries, cycle, globalSettings, cycleSnapshots);
    const headers = [
      "日期",
      "星期",
      "节假日/补班",
      "班次/状态",
      "工时(小时)",
      "计薪工时(小时)",
      "转调休(小时)",
      "加班类型",
      "倍率",
      "当日收入/加班费(元)",
      "使用调休(小时)",
      "补贴(元)",
      "扣款(元)",
      "起止时间",
      "备注"
    ];

    const sorted = recordedEntries(cycle, entries);
    const lines = [headers.map(sanitizeCsvCell).join(",")];

    for (const entry of sorted) {
      const dt = parseDateKey(entry.dateKey);
      const wd = dt ? weekdayChineseLabel(dt) : "";
      const hTag = holidayInfo(entry.dateKey)?.name || "";
      const shiftLabel = SHIFT_TAG_MAP[entry.shiftTag]?.label || "正常";
      const rateLabel = RATE_TYPES[entry.rateType]?.label || "工作日";
      const mult = multiplierFor(settings, entry.rateType);
      const alloc = summary.entryAllocations[entry.dateKey];
      const paidMin = alloc ? alloc.paidMinutes : 0;
      const compEarnedMin = alloc ? alloc.compOffEarnedMinutes : 0;
      const pay = alloc ? alloc.pay : 0;
      const timeSpan =
        entry.startTime && entry.endTime
          ? `${entry.startTime}-${entry.endTime}${entry.crossesMidnight ? "(+1天)" : ""}`
          : "";
      const row = [
        entry.dateKey,
        wd,
        hTag,
        shiftLabel,
        (entry.overtimeMinutes / 60).toFixed(2),
        (paidMin / 60).toFixed(2),
        (compEarnedMin / 60).toFixed(2),
        rateLabel,
        `${mult.toFixed(1)}x`,
        pay.toFixed(2),
        (entry.compOffUsedMinutes / 60).toFixed(2),
        (entry.allowance || 0).toFixed(2),
        (entry.deduction || 0).toFixed(2),
        timeSpan,
        entry.note || ""
      ];
      lines.push(row.map(sanitizeCsvCell).join(","));
    }

    lines.push(Array(headers.length).fill('""').join(","));
    const capParts = [];
    if (settings.mode !== "compOff" && summary.paidCapMinutes > 0) {
      capParts.push(`月上限${formatHours(summary.paidCapMinutes)}h`);
    }
    const cutoffStr = normalizedCutoffTime(settings.dailyPaidCutoffTime);
    if (settings.mode !== "compOff" && cutoffStr) {
      capParts.push(`最晚计薪${cutoffStr}`);
    }
    if (settings.mode !== "compOff" && settings.dailyWeekdayPaidCapHours > 0) {
      capParts.push(`平时日上限${formatHours(Math.round(settings.dailyWeekdayPaidCapHours * 60))}h`);
    }
    const capSuffix = capParts.length ? `，${capParts.join("/")}` : "";
    const rateBasis = resolved.isLocked
      ? `当期锁定快照(底薪¥${formatMoney(settings.baseSalary)}${capSuffix})`
      : `当前设置估算(底薪¥${formatMoney(settings.baseSalary)}${capSuffix})`;
    const splitDesc = `平时${formatHours(summary.weekdayMinutes)}h / 周末${formatHours(summary.weekendMinutes)}h / 节日${formatHours(summary.holidayMinutes)}h`;

    let summaryNote = "";
    if (settings.mode === "standard") {
      const remainStr =
        summary.cycleCompOffEarnedMinutes > 0 || summary.cycleCompOffUsedMinutes > 0
          ? `，累计可调休 ${formatHours(summary.allTimeRemainingCompOffMinutes)}h`
          : "";
      summaryNote = `预计到手 ¥${summary.estimatedTotalPay.toFixed(2)}（${rateBasis}${remainStr}）`;
    } else if (settings.mode === "hourly") {
      summaryNote = `周期总收入 ¥${summary.estimatedTotalPay.toFixed(2)}（小时工）`;
    } else {
      const remainDays = summary.allTimeRemainingCompOffMinutes / (settings.hoursPerWorkday * 60);
      summaryNote = `累计剩余可调休 ${remainDays.toFixed(2)} 天`;
    }

    const summaryRow = [
      "周期合计",
      `${cycle.startKey}至${cycle.endKey}`,
      `共${summary.recordedDaysCount}天`,
      ACCOUNTING_MODES[settings.mode].shortTitle,
      (summary.totalOvertimeMinutes / 60).toFixed(2),
      (summary.paidOvertimeMinutes / 60).toFixed(2),
      (summary.cycleCompOffEarnedMinutes / 60).toFixed(2),
      splitDesc,
      "",
      summary.overtimePay.toFixed(2),
      (summary.cycleCompOffUsedMinutes / 60).toFixed(2),
      summary.dailyAllowanceTotal.toFixed(2),
      summary.dailyDeductionTotal.toFixed(2),
      "",
      summaryNote
    ];
    lines.push(summaryRow.map(sanitizeCsvCell).join(","));
    return "\uFEFF" + lines.join("\r\n");
  }

  // ==================== 快照持久化与 LWW 跨端合并 ====================
  function createEmptySnapshot() {
    return {
      schemaVersion: 1,
      exportedAt: new Date().toISOString(),
      settings: normalizeSettings(DEFAULT_SETTINGS),
      settingsUpdatedAt: DISTANT_PAST_ISO,
      entries: {},
      deletedEntryDates: {},
      cycleRateSnapshots: {},
      activeTimer: null,
      activeTimerUpdatedAt: DISTANT_PAST_ISO
    };
  }

  function tsMs(iso) {
    if (!iso) return -8640000000000000;
    const ms = Date.parse(iso);
    return Number.isFinite(ms) ? ms : -8640000000000000;
  }

  function normalizeSnapshot(raw) {
    if (!raw || typeof raw !== "object") return createEmptySnapshot();
    const entries = {};
    if (raw.entries && typeof raw.entries === "object") {
      for (const [k, v] of Object.entries(raw.entries)) {
        if (!parseDateKey(k) || !v || typeof v !== "object") continue;
        entries[k] = createEntry(k, v);
      }
    }
    const deletedEntryDates = {};
    if (raw.deletedEntryDates && typeof raw.deletedEntryDates === "object") {
      for (const [k, v] of Object.entries(raw.deletedEntryDates)) {
        if (parseDateKey(k) && typeof v === "string") deletedEntryDates[k] = v;
      }
    }
    const cycleRateSnapshots = {};
    if (raw.cycleRateSnapshots && typeof raw.cycleRateSnapshots === "object") {
      for (const [k, v] of Object.entries(raw.cycleRateSnapshots)) {
        if (v && typeof v === "object") cycleRateSnapshots[k] = { ...v };
      }
    }
    let activeTimer = null;
    if (raw.activeTimer && typeof raw.activeTimer === "object" && raw.activeTimer.startedAt) {
      activeTimer = {
        startedAt: raw.activeTimer.startedAt,
        rateType: RATE_TYPES[raw.activeTimer.rateType] ? raw.activeTimer.rateType : "weekday",
        shiftTag: SHIFT_TAG_MAP[raw.activeTimer.shiftTag] ? raw.activeTimer.shiftTag : "normal",
        note: typeof raw.activeTimer.note === "string" ? raw.activeTimer.note : ""
      };
    }

    const settings = normalizeSettings(raw.settings);
    let settingsUpdatedAt =
      typeof raw.settingsUpdatedAt === "string" ? raw.settingsUpdatedAt : DISTANT_PAST_ISO;
    const exportedAt =
      typeof raw.exportedAt === "string" ? raw.exportedAt : new Date().toISOString();
    if (tsMs(settingsUpdatedAt) <= tsMs(DISTANT_PAST_ISO) && hasCustomSharedSettings(settings)) {
      settingsUpdatedAt = tsMs(exportedAt) > tsMs(DISTANT_PAST_ISO) ? exportedAt : new Date().toISOString();
    }

    return {
      schemaVersion: Math.max(1, Math.round(finiteOr(raw.schemaVersion, 1))),
      exportedAt,
      settings,
      settingsUpdatedAt,
      entries,
      deletedEntryDates,
      cycleRateSnapshots,
      activeTimer,
      activeTimerUpdatedAt:
        typeof raw.activeTimerUpdatedAt === "string" ? raw.activeTimerUpdatedAt : DISTANT_PAST_ISO
    };
  }

  function freezePastRecordedCycles(snapshot, oldSettings, nowDate) {
    const now = nowDate || new Date();
    const nowISO = now.toISOString();
    const curAnchor = anchorYearMonth(now, oldSettings.cycleStartDay);
    const curCycleKey = `${String(curAnchor.year).padStart(4, "0")}-${pad2(curAnchor.month)}`;
    const oldSnap = toRateSnapshot(oldSettings, nowISO);
    const nextSnaps = { ...(snapshot.cycleRateSnapshots || {}) };

    for (const entry of Object.values(snapshot.entries || {})) {
      if (isEffectivelyEmpty(entry)) continue;
      const dt = parseDateKey(entry.dateKey);
      if (!dt) continue;
      const a = anchorYearMonth(dt, oldSettings.cycleStartDay);
      const key = `${String(a.year).padStart(4, "0")}-${pad2(a.month)}`;
      if (key < curCycleKey && !nextSnaps[key]) {
        nextSnaps[key] = oldSnap;
      }
    }
    return nextSnaps;
  }

  function resolveDayState(entry, deletedAt) {
    if (!entry && !deletedAt) return null;
    if (entry && !deletedAt) return { kind: "entry", entry, ts: tsMs(entry.updatedAt) };
    if (!entry && deletedAt) return { kind: "deleted", deletedAt, ts: tsMs(deletedAt) };
    return tsMs(deletedAt) > tsMs(entry.updatedAt)
      ? { kind: "deleted", deletedAt, ts: tsMs(deletedAt) }
      : { kind: "entry", entry, ts: tsMs(entry.updatedAt) };
  }

  function dayStatesEqual(a, b) {
    return JSON.stringify(a) === JSON.stringify(b);
  }

  function mergeSnapshots(localRaw, remoteRaw) {
    const local = normalizeSnapshot(localRaw);
    const remote = normalizeSnapshot(remoteRaw);
    const mergedEntries = {};
    const mergedDeletes = {};
    let localChanged = false;
    let remoteChanged = false;

    const allKeys = new Set([
      ...Object.keys(local.entries),
      ...Object.keys(remote.entries),
      ...Object.keys(local.deletedEntryDates),
      ...Object.keys(remote.deletedEntryDates)
    ]);

    function apply(state, key) {
      if (state.kind === "entry") mergedEntries[key] = state.entry;
      else mergedDeletes[key] = state.deletedAt;
    }

    for (const key of allKeys) {
      if (!parseDateKey(key)) continue;
      const l = resolveDayState(local.entries[key], local.deletedEntryDates[key]);
      const r = resolveDayState(remote.entries[key], remote.deletedEntryDates[key]);
      if (!l && !r) continue;
      if (l && !r) {
        apply(l, key);
        remoteChanged = true;
      } else if (!l && r) {
        apply(r, key);
        localChanged = true;
      } else if (r.ts > l.ts) {
        apply(r, key);
        if (!dayStatesEqual(l, r)) localChanged = true;
      } else if (l.ts > r.ts) {
        apply(l, key);
        if (!dayStatesEqual(l, r)) remoteChanged = true;
      } else if (dayStatesEqual(l, r)) {
        apply(l, key);
      } else if (l.kind === "entry") {
        apply(l, key);
        remoteChanged = true;
      } else {
        apply(r, key);
        localChanged = true;
      }
    }

    // Settings merge
    let mergedSettings = local.settings;
    let mergedSettingsUpdatedAt = local.settingsUpdatedAt;
    const rSetTs = tsMs(remote.settingsUpdatedAt);
    const lSetTs = tsMs(local.settingsUpdatedAt);
    if (rSetTs > lSetTs) {
      mergedSettings = remote.settings;
      mergedSettingsUpdatedAt = remote.settingsUpdatedAt;
      if (JSON.stringify(mergedSettings) !== JSON.stringify(local.settings)) localChanged = true;
    } else if (lSetTs > rSetTs) {
      remoteChanged = true;
    } else {
      const lCust = hasCustomSharedSettings(local.settings);
      const rCust = hasCustomSharedSettings(remote.settings);
      if (!lCust && rCust) {
        mergedSettings = remote.settings;
        mergedSettingsUpdatedAt =
          tsMs(remote.exportedAt) > tsMs(DISTANT_PAST_ISO)
            ? remote.exportedAt
            : new Date().toISOString();
        localChanged = true;
        if (rSetTs <= tsMs(DISTANT_PAST_ISO)) remoteChanged = true;
      } else if (lCust && !rCust) {
        mergedSettingsUpdatedAt =
          tsMs(local.exportedAt) > tsMs(DISTANT_PAST_ISO)
            ? local.exportedAt
            : new Date().toISOString();
        remoteChanged = true;
      } else if (
        lCust &&
        rCust &&
        sharedSettingsSignature(local.settings) !== sharedSettingsSignature(remote.settings) &&
        tsMs(remote.exportedAt) > tsMs(local.exportedAt)
      ) {
        mergedSettings = remote.settings;
        mergedSettingsUpdatedAt = remote.exportedAt;
        localChanged = true;
      }
    }

    // Cycle rate snapshots merge
    const mergedCycleSnaps = { ...local.cycleRateSnapshots };
    for (const [cKey, rSnap] of Object.entries(remote.cycleRateSnapshots)) {
      const lSnap = mergedCycleSnaps[cKey];
      if (lSnap) {
        if (tsMs(rSnap.lockedAt) > tsMs(lSnap.lockedAt) && JSON.stringify(rSnap) !== JSON.stringify(lSnap)) {
          mergedCycleSnaps[cKey] = rSnap;
          localChanged = true;
        } else if (tsMs(lSnap.lockedAt) > tsMs(rSnap.lockedAt) && JSON.stringify(rSnap) !== JSON.stringify(lSnap)) {
          remoteChanged = true;
        }
      } else {
        mergedCycleSnaps[cKey] = rSnap;
        localChanged = true;
      }
    }
    for (const cKey of Object.keys(local.cycleRateSnapshots)) {
      if (!remote.cycleRateSnapshots[cKey]) remoteChanged = true;
    }

    // Active timer merge
    let mergedTimer = local.activeTimer;
    let mergedTimerUpdatedAt = local.activeTimerUpdatedAt;
    if (tsMs(remote.activeTimerUpdatedAt) > tsMs(local.activeTimerUpdatedAt)) {
      mergedTimer = remote.activeTimer;
      mergedTimerUpdatedAt = remote.activeTimerUpdatedAt;
      if (JSON.stringify(mergedTimer) !== JSON.stringify(local.activeTimer)) localChanged = true;
    } else if (tsMs(local.activeTimerUpdatedAt) > tsMs(remote.activeTimerUpdatedAt)) {
      remoteChanged = true;
    }

    return {
      merged: {
        schemaVersion: Math.max(local.schemaVersion, remote.schemaVersion),
        exportedAt: new Date().toISOString(),
        settings: mergedSettings,
        settingsUpdatedAt: mergedSettingsUpdatedAt,
        entries: mergedEntries,
        deletedEntryDates: mergedDeletes,
        cycleRateSnapshots: mergedCycleSnaps,
        activeTimer: mergedTimer,
        activeTimerUpdatedAt: mergedTimerUpdatedAt
      },
      localChanged,
      remoteChanged
    };
  }

  function importBackupSnapshot(currentRaw, incomingRaw, merge = true) {
    const current = normalizeSnapshot(currentRaw);
    const incoming = normalizeSnapshot(incomingRaw);
    let addedCount = 0;
    let updatedCount = 0;

    if (merge) {
      const nextEntries = { ...current.entries };
      const nextDeletes = { ...current.deletedEntryDates };
      for (const [k, entry] of Object.entries(incoming.entries)) {
        const existing = nextEntries[k];
        if (existing) {
          if (tsMs(entry.updatedAt) >= tsMs(existing.updatedAt) && JSON.stringify(entry) !== JSON.stringify(existing)) {
            nextEntries[k] = entry;
            delete nextDeletes[k];
            updatedCount += 1;
          }
        } else {
          nextEntries[k] = entry;
          delete nextDeletes[k];
          addedCount += 1;
        }
      }
      const nextSnaps = { ...current.cycleRateSnapshots };
      for (const [ck, snap] of Object.entries(incoming.cycleRateSnapshots)) {
        if (!nextSnaps[ck]) nextSnaps[ck] = snap;
      }
      let nextSettings = current.settings;
      let nextSettingsUpdatedAt = current.settingsUpdatedAt;
      if (!hasCustomSharedSettings(current.settings) || tsMs(incoming.settingsUpdatedAt) > tsMs(current.settingsUpdatedAt)) {
        nextSettings = incoming.settings;
        nextSettingsUpdatedAt =
          tsMs(incoming.settingsUpdatedAt) > tsMs(current.settingsUpdatedAt)
            ? incoming.settingsUpdatedAt
            : current.settingsUpdatedAt;
      }
      return {
        snapshot: {
          ...current,
          exportedAt: new Date().toISOString(),
          settings: nextSettings,
          settingsUpdatedAt: nextSettingsUpdatedAt,
          entries: nextEntries,
          deletedEntryDates: nextDeletes,
          cycleRateSnapshots: nextSnaps
        },
        addedCount,
        updatedCount,
        totalCount: Object.keys(nextEntries).length
      };
    }

    addedCount = Object.keys(incoming.entries).length;
    return {
      snapshot: incoming,
      addedCount,
      updatedCount: 0,
      totalCount: addedCount
    };
  }

  // ==================== 可选：用户自备私有 GitHub 同步客户端 ====================
  function parsePairingURL(raw) {
    try {
      const trimmed = String(raw || "").trim();
      if (!trimmed.toLowerCase().startsWith("overtimebar://pair?")) return null;
      const query = trimmed.slice("overtimebar://pair?".length);
      const params = new URLSearchParams(query);
      const owner = (params.get("owner") || "").trim();
      const repo = (params.get("repo") || "").trim();
      const token = (params.get("token") || "").trim();
      if (!owner || !repo || !token) return null;
      return {
        enabled: true,
        owner,
        repo,
        branch: (params.get("branch") || "main").trim() || "main",
        filePath: (params.get("path") || "store.json").trim().replace(/^\/+|\/+$/g, "") || "store.json",
        token,
        autoSync: true,
        lastSyncedAt: null
      };
    } catch {
      return null;
    }
  }

  function encodeUTF8ToBase64(str) {
    const bytes = new TextEncoder().encode(str);
    let binary = "";
    const chunk = 0x8000;
    for (let i = 0; i < bytes.length; i += chunk) {
      binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
    }
    return btoa(binary);
  }

  function decodeBase64ToUTF8(b64) {
    const cleaned = String(b64 || "").replace(/[\r\n\s]/g, "");
    const binary = atob(cleaned);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return new TextDecoder("utf-8").decode(bytes);
  }

  function ghHeaders(token, hasBody) {
    const h = {
      Authorization: `Bearer ${token}`,
      Accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28"
    };
    if (hasBody) h["Content-Type"] = "application/json; charset=utf-8";
    return h;
  }

  async function verifyPrivateRepository(config) {
    if (!config || !config.owner || !config.repo || !config.token) {
      throw new Error("请先填写 GitHub 用户名、私有仓库名和访问令牌（Token）");
    }
    const url = `https://api.github.com/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(config.repo)}`;
    const res = await fetch(url, { headers: ghHeaders(config.token, false), cache: "no-store" });
    if (res.status === 401 || res.status === 403) {
      throw new Error("GitHub Token 无效或缺少该仓库 Contents 读写权限（HTTP 401/403）");
    }
    if (res.status === 404) {
      throw new Error(`未找到仓库 ${config.owner}/${config.repo}，请确认仓库已创建且 Token 有权访问`);
    }
    if (!res.ok) {
      const errBody = await res.json().catch(() => ({}));
      throw new Error(`GitHub 验证失败（HTTP ${res.status}）：${errBody.message || "请求异常"}`);
    }
    const meta = await res.json();
    if (!meta.private) {
      throw new Error(`安全拦截：仓库 ${meta.full_name} 是公开仓库！仅允许同步到 Private（私有）仓库`);
    }
    return meta.full_name;
  }

  async function syncWithGitHub(localSnapshot, config) {
    await verifyPrivateRepository(config);
    const branch = (config.branch || "main").trim() || "main";
    const cleanPath = (config.filePath || "store.json")
      .split("/")
      .filter(Boolean)
      .map(encodeURIComponent)
      .join("/");
    const baseUrl = `https://api.github.com/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(config.repo)}/contents/${cleanPath}`;

    for (let attempt = 1; attempt <= 2; attempt++) {
      const getRes = await fetch(`${baseUrl}?ref=${encodeURIComponent(branch)}`, {
        headers: ghHeaders(config.token, false),
        cache: "no-store"
      });

      let remote = null;
      if (getRes.status === 200) {
        const resp = await getRes.json();
        const jsonText = decodeBase64ToUTF8(resp.content);
        remote = { snapshot: normalizeSnapshot(JSON.parse(jsonText)), sha: resp.sha };
      } else if (getRes.status !== 404) {
        if (getRes.status === 401 || getRes.status === 403) {
          throw new Error("GitHub Token 无效或权限不足");
        }
        const errBody = await getRes.json().catch(() => ({}));
        throw new Error(`拉取远端失败（HTTP ${getRes.status}）：${errBody.message || "请求异常"}`);
      }

      if (remote) {
        const mergedRes = mergeSnapshots(localSnapshot, remote.snapshot);
        if (mergedRes.remoteChanged) {
          const putBody = {
            message: "sync(PWA): update overtime store",
            content: encodeUTF8ToBase64(JSON.stringify(mergedRes.merged, null, 2)),
            branch,
            sha: remote.sha
          };
          const putRes = await fetch(baseUrl, {
            method: "PUT",
            headers: ghHeaders(config.token, true),
            body: JSON.stringify(putBody)
          });
          if (putRes.status === 409 || putRes.status === 422) {
            if (attempt < 2) continue;
            throw new Error("另一台设备刚提交了同步更新，请再点一次立即同步");
          }
          if (!putRes.ok) {
            const errBody = await putRes.json().catch(() => ({}));
            throw new Error(`上传失败（HTTP ${putRes.status}）：${errBody.message || "请求异常"}`);
          }
        }
        const summaryMessage =
          mergedRes.localChanged && mergedRes.remoteChanged
            ? "双向同步完成（已合并双端更新）"
            : mergedRes.localChanged
            ? "已拉取远端最新记录"
            : mergedRes.remoteChanged
            ? "已上传本机更新到私有云"
            : "已是最新（无需更新）";
        return {
          snapshot: mergedRes.merged,
          localChanged: mergedRes.localChanged,
          remoteChanged: mergedRes.remoteChanged,
          syncedAt: new Date().toISOString(),
          summaryMessage
        };
      } else {
        const normalizedLocal = normalizeSnapshot(localSnapshot);
        const putBody = {
          message: "sync(PWA): init overtime store",
          content: encodeUTF8ToBase64(JSON.stringify(normalizedLocal, null, 2)),
          branch
        };
        const putRes = await fetch(baseUrl, {
          method: "PUT",
          headers: ghHeaders(config.token, true),
          body: JSON.stringify(putBody)
        });
        if ((putRes.status === 409 || putRes.status === 422) && attempt < 2) continue;
        if (!putRes.ok) {
          const errBody = await putRes.json().catch(() => ({}));
          throw new Error(`初始化上传失败（HTTP ${putRes.status}）：${errBody.message || "请求异常"}`);
        }
        return {
          snapshot: normalizedLocal,
          localChanged: false,
          remoteChanged: true,
          syncedAt: new Date().toISOString(),
          summaryMessage: "已首次初始化上传到私有云"
        };
      }
    }
    throw new Error("同步冲突重试失败，请稍后重试");
  }

  return {
    DISTANT_PAST_ISO,
    ACCOUNTING_MODES,
    RATE_TYPES,
    SHIFT_TAGS,
    SHIFT_TAG_MAP,
    DEFAULT_SETTINGS,
    holidayInfo,
    normalizedCutoffTime,
    normalizeSettings,
    effectiveHourlyRate,
    multiplierFor,
    hasSameRateParameters,
    toRateSnapshot,
    applyingRateSnapshot,
    hasCustomSharedSettings,
    dateKeyFromDate,
    makeDate,
    parseDateKey,
    daysInMonth,
    weekday,
    weekdayChineseLabel,
    isNaturalWeekend,
    defaultRateTypeForKey,
    shiftDateKey,
    shiftYearMonth,
    anchorYearMonth,
    cycleRange,
    calendarGridDays,
    createEntry,
    isEffectivelyEmpty,
    transitioningShiftTag,
    resolvingManualCompOffShiftChange,
    updatingExtras,
    round2,
    formatHours,
    formatMoney,
    parseTimeToMinutes,
    formatClockTime,
    calculateTimeRange,
    dailyCutoffSplit,
    payForMinutes,
    payForEntry,
    allocateCycleEntries,
    effectiveSettings,
    summarize,
    recordedEntries,
    recentCyclesTrend,
    summarizeYear,
    sanitizeCsvCell,
    exportCSV,
    createEmptySnapshot,
    normalizeSnapshot,
    freezePastRecordedCycles,
    mergeSnapshots,
    importBackupSnapshot,
    parsePairingURL,
    verifyPrivateRepository,
    syncWithGitHub
  };
});
