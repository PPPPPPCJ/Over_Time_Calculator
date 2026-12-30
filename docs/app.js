(function () {
  "use strict";

  const C = window.OvertimeCore;
  const Importer = window.OvertimeImporter;
  const STORE_KEY = "overtimebar_pwa_store_v1";
  const PREFS_KEY = "overtimebar_pwa_prefs_v1";
  const SYNC_KEY = "overtimebar_pwa_sync_v1";

  // ==================== Local State ====================
  function loadJSON(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : fallback;
    } catch {
      return fallback;
    }
  }

  function saveJSON(key, value) {
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch {
      // Ignore storage quota errors gracefully
    }
  }

  const defaultPrefs = {
    privacyMask: false,
    showLaunchPoster: true,
    launchPosterName: "",
    dismissedInstallBanner: false
  };

  const defaultSyncConfig = {
    enabled: false,
    owner: "",
    repo: "Over_Time_Calculator_Data",
    branch: "main",
    filePath: "store.json",
    token: "",
    autoSync: true,
    lastSyncedAt: null
  };

  let snapshot = C.normalizeSnapshot(loadJSON(STORE_KEY, null));
  let prefs = { ...defaultPrefs, ...loadJSON(PREFS_KEY, {}) };
  let syncConfig = { ...defaultSyncConfig, ...loadJSON(SYNC_KEY, {}) };

  const initToday = new Date();
  const initTodayKey = C.dateKeyFromDate(initToday);
  const initAnchor = C.anchorYearMonth(initToday, snapshot.settings.cycleStartDay);

  const ui = {
    tab: "calendar",
    anchorYear: initAnchor.year,
    anchorMonth: initAnchor.month,
    todayKey: initTodayKey,
    selectedDateKey: initTodayKey,
    inputMode: 0, // 0 quick, 1 range
    extrasOpen: false,
    batchSelectedKeys: new Set(),
    batchHours: 2.0,
    batchShiftTag: "normal",
    batchRateMode: 0,
    batchNote: "",
    batchSubMode: "calendar", // "calendar" | "smartImport"
    importYearMonth: `${initAnchor.year}-${String(initAnchor.month).padStart(2, "0")}`,
    importRawText: "",
    importFileName: "",
    importParsedItems: [],
    importSelectedKeys: new Set(),
    importIgnoredCount: 0,
    importConflictMode: "skipExisting", // "skipExisting" | "overwrite" | "accumulate"
    posterVisible: false,
    settingsDraft: null,
    isSyncing: false,
    lastSyncError: null,
    lastSyncMessage: null,
    toastTimer: null,
    autoSyncTimer: null,
    posterTimer: null,
    timerInterval: null
  };

  // ==================== Helpers ====================
  function escapeHtml(str) {
    return String(str == null ? "" : str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function moneyText(amount, prefix = "¥", roundedInt = false) {
    if (prefs.privacyMask) return `${prefix}****`;
    if (roundedInt) return `${prefix}${Math.round(amount)}`;
    return `${prefix}${C.formatMoney(amount)}`;
  }

  function currentCycle() {
    return C.cycleRange(ui.anchorYear, ui.anchorMonth, snapshot.settings.cycleStartDay);
  }

  function selectedEntry() {
    return (
      snapshot.entries[ui.selectedDateKey] ||
      C.createEntry(ui.selectedDateKey, {
        rateType: C.defaultRateTypeForKey(ui.selectedDateKey)
      })
    );
  }

  function persistSnapshot(triggerSync = false) {
    snapshot.exportedAt = new Date().toISOString();
    saveJSON(STORE_KEY, snapshot);
    if (triggerSync) scheduleAutoSync();
  }

  function persistPrefs() {
    saveJSON(PREFS_KEY, prefs);
  }

  function persistSyncConfig() {
    saveJSON(SYNC_KEY, syncConfig);
  }

  function upsertEntry(entry) {
    const nowISO = new Date().toISOString();
    const clean = C.createEntry(entry.dateKey, { ...entry, updatedAt: nowISO });
    if (C.isEffectivelyEmpty(clean)) {
      delete snapshot.entries[clean.dateKey];
      snapshot.deletedEntryDates[clean.dateKey] = nowISO;
    } else {
      snapshot.entries[clean.dateKey] = clean;
      delete snapshot.deletedEntryDates[clean.dateKey];
    }
    persistSnapshot(true);
  }

  function deleteEntry(dateKey) {
    const nowISO = new Date().toISOString();
    delete snapshot.entries[dateKey];
    snapshot.deletedEntryDates[dateKey] = nowISO;
    persistSnapshot(true);
  }

  function showToast(message, isError = false) {
    const el = document.getElementById("toast");
    if (!el) return;
    clearTimeout(ui.toastTimer);
    el.textContent = message;
    el.classList.toggle("error", Boolean(isError));
    el.classList.remove("hidden");
    ui.toastTimer = setTimeout(() => {
      el.classList.add("hidden");
    }, 2400);
  }

  function showAlert({ title, message, actions }) {
    const backdrop = document.getElementById("ios-alert-backdrop");
    const titleEl = document.getElementById("ios-alert-title");
    const msgEl = document.getElementById("ios-alert-msg");
    const actionsEl = document.getElementById("ios-alert-actions");
    titleEl.textContent = title;
    msgEl.textContent = message;
    actionsEl.innerHTML = "";
    actions.forEach((act) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = `ios-alert-btn ${act.style || ""}`;
      btn.textContent = act.label;
      btn.addEventListener("click", () => {
        backdrop.classList.add("hidden");
        if (act.onClick) act.onClick();
      });
      actionsEl.appendChild(btn);
    });
    backdrop.classList.remove("hidden");
  }

  function warmGreeting(date) {
    const h = date.getHours();
    if (h <= 4) return "夜深了，早点歇一歇，星光替你守候";
    if (h <= 8) return "早安，新的一天愿你顺心自在";
    if (h <= 11) return "上午好，忙里偷闲记得喝口水";
    if (h <= 13) return "午安，吃顿热乎饭，小憩片刻吧";
    if (h <= 17) return "下午加油，每一份付出都有回响";
    if (h <= 20) return "暮色温柔，万家灯火等你归";
    return "夜色渐浓，每一分辛苦都值得被记住";
  }

  function syncThemeColorMeta() {
    const meta = document.getElementById("meta-theme-color");
    document.documentElement.classList.toggle("poster-open", Boolean(ui.posterVisible));
    if (!meta) return;
    if (ui.posterVisible) {
      meta.setAttribute("content", "#070B1C");
      return;
    }
    const isDark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
    meta.setAttribute("content", isDark ? "#000000" : "#F2F2F7");
  }

  function showLaunchPoster(isPreview = false) {
    const poster = document.getElementById("launch-poster");
    const titleEl = document.getElementById("poster-title");
    const greetingEl = document.getElementById("poster-greeting");
    const skipEl = document.getElementById("poster-skip-hint");
    if (!poster) return;

    const nick = String(prefs.launchPosterName || "").trim();
    titleEl.textContent = nick ? `${nick}，辛苦了` : "今天也辛苦了";
    greetingEl.textContent = warmGreeting(new Date());
    skipEl.textContent = isPreview ? "轻点屏幕返回设置" : "轻点屏幕跳过";

    ui.posterVisible = true;
    syncThemeColorMeta();
    clearTimeout(ui.posterTimer);
    poster.classList.remove("hidden", "fading", "settled");
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        poster.classList.add("settled");
      });
    });

    const dismiss = () => {
      if (poster.classList.contains("fading") || poster.classList.contains("hidden")) return;
      clearTimeout(ui.posterTimer);
      poster.classList.add("fading");
      ui.posterVisible = false;
      syncThemeColorMeta();
      setTimeout(() => {
        poster.classList.add("hidden");
        poster.classList.remove("fading", "settled");
      }, 420);
    };

    poster.onclick = dismiss;
    ui.posterTimer = setTimeout(dismiss, isPreview ? 3200 : 1950);
  }

  function isIOSBrowserNotStandalone() {
    const ua = navigator.userAgent || "";
    const isIOS = /iPhone|iPad|iPod/i.test(ua) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
    const standalone = window.navigator.standalone === true || window.matchMedia("(display-mode: standalone)").matches;
    return isIOS && !standalone;
  }

  // ==================== Midnight Rollover & Timer ====================
  function refreshCurrentDayIfNeeded() {
    const now = new Date();
    const latestKey = C.dateKeyFromDate(now);
    if (latestKey === ui.todayKey) return;
    const prevKey = ui.todayKey;
    ui.todayKey = latestKey;
    if (ui.selectedDateKey === prevKey) {
      ui.selectedDateKey = latestKey;
      const a = C.anchorYearMonth(now, snapshot.settings.cycleStartDay);
      ui.anchorYear = a.year;
      ui.anchorMonth = a.month;
    }
    render();
  }

  function formatElapsed(startedAtISO) {
    const sec = Math.max(0, Math.floor((Date.now() - Date.parse(startedAtISO)) / 1000));
    const h = Math.floor(sec / 3600);
    const m = Math.floor((sec % 3600) / 60);
    const s = sec % 60;
    return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
  }

  function syncTimerTicker() {
    if (snapshot.activeTimer && !ui.timerInterval) {
      ui.timerInterval = setInterval(() => {
        if (!snapshot.activeTimer) {
          clearInterval(ui.timerInterval);
          ui.timerInterval = null;
          return;
        }
        const clockEl = document.getElementById("live-timer-clock");
        if (clockEl) clockEl.textContent = formatElapsed(snapshot.activeTimer.startedAt);
      }, 1000);
    } else if (!snapshot.activeTimer && ui.timerInterval) {
      clearInterval(ui.timerInterval);
      ui.timerInterval = null;
    }
  }

  // ==================== Sync Logic ====================
  function isSyncConfigured() {
    return Boolean(syncConfig.owner && syncConfig.repo && syncConfig.token);
  }

  function scheduleAutoSync() {
    if (!syncConfig.enabled || !syncConfig.autoSync || !isSyncConfigured()) return;
    clearTimeout(ui.autoSyncTimer);
    ui.autoSyncTimer = setTimeout(() => {
      runCloudSync(true);
    }, 1800);
  }

  async function runCloudSync(silent = false) {
    if (!syncConfig.enabled || !isSyncConfigured()) {
      if (!silent) showToast("如需云同步，请先在「设置」中配置个人私有仓库", true);
      return;
    }
    if (ui.isSyncing) return;
    ui.isSyncing = true;
    ui.lastSyncError = null;
    renderTopNav();

    try {
      const outcome = await C.syncWithGitHub(snapshot, syncConfig);
      snapshot = outcome.snapshot;
      persistSnapshot(false);
      syncConfig.lastSyncedAt = outcome.syncedAt;
      persistSyncConfig();
      ui.lastSyncMessage = outcome.summaryMessage;
      if (!silent) showToast(outcome.summaryMessage);
    } catch (err) {
      ui.lastSyncError = err.message || "同步失败";
      if (!silent) showToast(ui.lastSyncError, true);
    } finally {
      ui.isSyncing = false;
      render();
    }
  }

  // ==================== Actions ====================
  function shiftCycle(delta) {
    const next = C.shiftYearMonth(ui.anchorYear, ui.anchorMonth, delta);
    ui.anchorYear = next.year;
    ui.anchorMonth = next.month;
    const cyc = currentCycle();
    if (ui.selectedDateKey < cyc.startKey || ui.selectedDateKey > cyc.endKey) {
      ui.selectedDateKey =
        ui.todayKey >= cyc.startKey && ui.todayKey <= cyc.endKey ? ui.todayKey : cyc.startKey;
    }
    render();
  }

  function jumpToToday() {
    const today = new Date();
    ui.todayKey = C.dateKeyFromDate(today);
    const a = C.anchorYearMonth(today, snapshot.settings.cycleStartDay);
    ui.anchorYear = a.year;
    ui.anchorMonth = a.month;
    ui.selectedDateKey = ui.todayKey;
    ui.tab = "calendar";
    render();
  }

  function moveSelectedDay(deltaDays) {
    const nextKey = C.shiftDateKey(ui.selectedDateKey, deltaDays);
    if (!nextKey) return;
    const nextDate = C.parseDateKey(nextKey);
    ui.selectedDateKey = nextKey;
    const cyc = currentCycle();
    if (nextKey < cyc.startKey || nextKey > cyc.endKey) {
      const a = C.anchorYearMonth(nextDate, snapshot.settings.cycleStartDay);
      ui.anchorYear = a.year;
      ui.anchorMonth = a.month;
    }
  }

  function setQuickHours(hours) {
    const recordedDay = ui.selectedDateKey.slice(5);
    const entry = selectedEntry();
    entry.overtimeMinutes = Math.max(0, Math.round(hours * 60));
    if (entry.overtimeMinutes === 0) entry.convertOvertimeToCompOff = false;
    entry.startTime = null;
    entry.endTime = null;
    entry.crossesMidnight = false;
    entry.breakMinutes = 0;
    upsertEntry(entry);

    if (entry.overtimeMinutes === 0) {
      showToast(`已清零 ${recordedDay} 工时`);
    } else if (snapshot.settings.autoAdvanceAfterQuickSelect) {
      moveSelectedDay(1);
      showToast(`${recordedDay} 已记 ${C.formatHours(entry.overtimeMinutes)}h → 跳至 ${ui.selectedDateKey.slice(5)}`);
    } else {
      showToast(`已记录 ${C.formatHours(entry.overtimeMinutes)} 小时`);
    }
    render();
  }

  function adjustMinutes(delta) {
    const entry = selectedEntry();
    entry.overtimeMinutes = Math.max(0, Math.min(24 * 60, entry.overtimeMinutes + delta));
    if (entry.overtimeMinutes === 0) entry.convertOvertimeToCompOff = false;
    entry.startTime = null;
    entry.endTime = null;
    upsertEntry(entry);
    render();
  }

  function toggleSelectedConvertToCompOff() {
    const entry = selectedEntry();
    if (!entry || entry.overtimeMinutes <= 0) return;
    entry.convertOvertimeToCompOff = !entry.convertOvertimeToCompOff;
    upsertEntry(entry);
    showToast(
      entry.convertOvertimeToCompOff
        ? "当天加班已转为调休（不算加班费，不占月度计薪上限）"
        : "已恢复当天加班计薪"
    );
    render();
  }

  function setRateType(rateType) {
    const entry = selectedEntry();
    entry.rateType = rateType;
    upsertEntry(entry);
    render();
  }

  function setShiftTag(tag) {
    const entry = selectedEntry();
    const eff = C.effectiveSettings(currentCycle(), snapshot.settings, snapshot.cycleRateSnapshots).settings;
    const defaultCompMin = Math.round(eff.hoursPerWorkday * 60);
    const outcome = C.transitioningShiftTag(entry, tag, defaultCompMin);

    if (outcome.type === "applied") {
      if (JSON.stringify(outcome.entry) === JSON.stringify(entry)) return;
      upsertEntry(outcome.entry);
      if (outcome.autoFilledCompOffMinutes > 0) {
        showToast(`已记调休，自动扣减 ${C.formatHours(outcome.autoFilledCompOffMinutes)}h（改回其他班次将自动撤销）`);
      } else if (outcome.clearedAutoCompOffMinutes > 0) {
        const label = C.SHIFT_TAG_MAP[tag]?.label || tag;
        showToast(`已改回「${label}」，自动撤销 ${C.formatHours(outcome.clearedAutoCompOffMinutes)}h 调休扣减`);
      }
      render();
      return;
    }

    // Manual comp-off protection confirmation alert
    const hoursStr = C.formatHours(outcome.manualCompOffMinutes);
    const targetLabel = C.SHIFT_TAG_MAP[outcome.targetTag]?.label || outcome.targetTag;
    const targetDateKey = entry.dateKey;
    showAlert({
      title: `保留已填的 ${hoursStr}h 调休扣减吗？`,
      message: `该日期的 ${hoursStr} 小时调休为手动填写。将班次改为「${targetLabel}」时，是否保留这笔调休扣减？`,
      actions: [
        {
          label: `保留 ${hoursStr}h 调休`,
          style: "primary",
          onClick: () => {
            const cur = snapshot.entries[targetDateKey] || entry;
            const next = C.resolvingManualCompOffShiftChange(cur, outcome.targetTag, true);
            upsertEntry(next);
            showToast(`已改为「${targetLabel}」，保留 ${hoursStr}h 调休扣减`);
            render();
          }
        },
        {
          label: "一并清空调休",
          style: "destructive",
          onClick: () => {
            const cur = snapshot.entries[targetDateKey] || entry;
            const next = C.resolvingManualCompOffShiftChange(cur, outcome.targetTag, false);
            upsertEntry(next);
            showToast(`已改为「${targetLabel}」，并清空 ${hoursStr}h 调休扣减`);
            render();
          }
        },
        { label: "取消" }
      ]
    });
  }

  function startLiveTimer() {
    const now = new Date();
    refreshCurrentDayIfNeeded();
    const key = C.dateKeyFromDate(now);
    snapshot.activeTimer = {
      startedAt: now.toISOString(),
      rateType: C.defaultRateTypeForKey(key),
      shiftTag: "normal",
      note: ""
    };
    snapshot.activeTimerUpdatedAt = now.toISOString();
    persistSnapshot(true);
    syncTimerTicker();
    showToast("已开始实时加班计时");
    render();
  }

  function stopAndSaveLiveTimer() {
    if (!snapshot.activeTimer) return;
    const now = new Date();
    const startedAt = new Date(snapshot.activeTimer.startedAt);
    const elapsedMin = Math.floor((now.getTime() - startedAt.getTime()) / 60000);
    if (elapsedMin < 1) {
      showToast("计时不足 1 分钟，请继续计时或选择放弃", true);
      return;
    }
    if (elapsedMin >= 24 * 60) {
      showToast("单次计时超过 24 小时，请拆分日期手动记录", true);
      return;
    }
    const dateKey = C.dateKeyFromDate(startedAt);
    const alignedEnd = new Date(startedAt.getTime() + elapsedMin * 60000);
    const startStr = C.formatClockTime(startedAt);
    const endStr = C.formatClockTime(alignedEnd);
    try {
      const range = C.calculateTimeRange(startStr, endStr, 0);
      const existing =
        snapshot.entries[dateKey] ||
        C.createEntry(dateKey, {
          rateType: snapshot.activeTimer.rateType,
          shiftTag: snapshot.activeTimer.shiftTag
        });
      existing.overtimeMinutes += range.durationMinutes;
      existing.rateType = snapshot.activeTimer.rateType;
      existing.startTime = startStr;
      existing.endTime = endStr;
      existing.crossesMidnight = range.crossesMidnight;
      existing.breakMinutes = 0;
      snapshot.activeTimer = null;
      snapshot.activeTimerUpdatedAt = now.toISOString();
      upsertEntry(existing);
      ui.selectedDateKey = dateKey;
      syncTimerTicker();
      showToast(`打卡完成，已累计 ${C.formatHours(existing.overtimeMinutes)} 小时`);
      render();
    } catch (err) {
      showToast(err.message || "保存计时失败", true);
    }
  }

  function cancelLiveTimer() {
    snapshot.activeTimer = null;
    snapshot.activeTimerUpdatedAt = new Date().toISOString();
    persistSnapshot(true);
    syncTimerTicker();
    showToast("已取消本次计时");
    render();
  }

  async function downloadFile(content, filename, mimeType) {
    const blob = new Blob([content], { type: mimeType });
    // Prefer native iOS Share Sheet (critical for Home Screen standalone PWA on iPhone)
    try {
      if (typeof File === "function" && navigator.share && navigator.canShare) {
        const file = new File([blob], filename, { type: mimeType });
        if (navigator.canShare({ files: [file] })) {
          await navigator.share({ files: [file], title: filename });
          return true;
        }
      }
    } catch (err) {
      if (err && err.name === "AbortError") {
        return false;
      }
      // Fall through to standard anchor download if Web Share is unavailable
    }

    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => {
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
    }, 10000);
    return true;
  }

  async function exportCurrentCSV() {
    const cyc = currentCycle();
    const csv = C.exportCSV(snapshot.entries, cyc, snapshot.settings, snapshot.cycleRateSnapshots);
    const name = `安心记-${cyc.anchorYear}-${String(cyc.anchorMonth).padStart(2, "0")}.csv`;
    const ok = await downloadFile(csv, name, "text/csv;charset=utf-8");
    if (ok) showToast(`已导出 ${name}`);
  }

  async function exportBackupJSON() {
    const json = JSON.stringify(snapshot, null, 2);
    const name = `安心记备份-${ui.todayKey}.json`;
    const ok = await downloadFile(json, name, "application/json;charset=utf-8");
    if (ok) showToast(`已导出 ${name}`);
  }

  // ==================== Rendering ====================
  function renderTopNav() {
    const titleEl = document.getElementById("nav-title");
    const todayBtn = document.getElementById("btn-today");
    const privBtn = document.getElementById("btn-privacy");
    const syncBtn = document.getElementById("btn-sync-top");

    const titles = {
      calendar: "安心记加班",
      stats: "统计与对账流水",
      batch: `批量记加班（${currentCycle().title}）`,
      settings: "设置与数据"
    };
    titleEl.textContent = titles[ui.tab] || "安心记加班";
    todayBtn.style.visibility = ui.tab === "calendar" ? "visible" : "hidden";

    privBtn.classList.toggle("active", prefs.privacyMask);
    privBtn.innerHTML = prefs.privacyMask
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M17.94 17.94A10.07 10.07 0 0 1 12 20c-7 0-11-8-11-8a18.45 18.45 0 0 1 5.06-5.94"/><path d="M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a18.5 18.5 0 0 1-2.16 3.19"/><path d="M1 1l22 22"/></svg>`
      : `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>`;

    const configured = syncConfig.enabled && isSyncConfigured();
    syncBtn.classList.toggle("active", configured && !ui.lastSyncError);
    syncBtn.classList.toggle("warn", configured && Boolean(ui.lastSyncError));
    syncBtn.innerHTML = ui.isSyncing
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/></svg>`
      : configured
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/></svg>`
      : `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/><path d="M3 3l18 18" opacity="0.55"/></svg>`;

    document.querySelectorAll(".tab-item").forEach((el) => {
      el.classList.toggle("active", el.dataset.tab === ui.tab);
    });
  }

  function shiftBadgeColorClass(tag) {
    switch (tag) {
      case "dayShift": return "bg-teal";
      case "nightShift": return "bg-indigo";
      case "leave": return "bg-pink";
      case "compOffUsed": return "bg-purple";
      default: return "bg-gray";
    }
  }

  function rateColorClass(rateType) {
    if (rateType === "weekend") return "c-orange";
    if (rateType === "holiday") return "c-red";
    return "c-blue";
  }

  function healthColorClass(level) {
    if (level === "exceeded") return "bg-red";
    if (level === "warning") return "bg-orange";
    return "bg-blue";
  }

  function healthTextClass(level) {
    if (level === "exceeded") return "c-red";
    if (level === "warning") return "c-orange";
    return "c-blue";
  }

  // -------------------- TAB 1: CALENDAR --------------------
  function renderCalendarTab(container) {
    const cyc = currentCycle();
    const sum = C.summarize(snapshot.entries, cyc, snapshot.settings, snapshot.cycleRateSnapshots);
    const eff = C.effectiveSettings(cyc, snapshot.settings, snapshot.cycleRateSnapshots).settings;
    const grid = C.calendarGridDays(cyc);
    const entry = selectedEntry();
    const selDate = C.parseDateKey(ui.selectedDateKey) || new Date();
    const selSpecial = C.holidayInfo(ui.selectedDateKey);
    const dayHeader = `${ui.selectedDateKey.slice(5)} ${C.weekdayChineseLabel(selDate)}${selSpecial ? ` · ${selSpecial.name}` : ""}`;
    const pct = Math.round(sum.healthUsageRatio * 100);
    const barWidth = Math.min(100, Math.max(0, sum.healthUsageRatio * 100));

    // Install to Home Screen Banner (iOS Safari only)
    const bannerHtml =
      isIOSBrowserNotStandalone() && !prefs.dismissedInstallBanner
        ? `<div class="install-banner">
            <div class="install-banner-icon"><img src="./assets/apple-touch-icon-180.png" alt="安心记加班" /></div>
            <div class="install-banner-text">
              <strong>添加到 iPhone 主屏幕，永不掉签</strong>
              轻点 Safari 底部「分享 ⎋」→「添加到主屏幕」，即可离线全屏使用；数据仅存本机，完全私密。
            </div>
            <button id="btn-dismiss-install" class="install-banner-close" type="button" aria-label="关闭提示">✕</button>
          </div>`
        : "";

    // Summary Top Section
    let summaryTopHtml = "";
    if (eff.mode === "standard") {
      summaryTopHtml = `
        <div>
          <div class="summary-main-label">本周期预计到手（${C.ACCOUNTING_MODES.standard.shortTitle}）</div>
          <div class="summary-main-val mono-num">${moneyText(sum.estimatedTotalPay)}</div>
        </div>
        <div class="summary-metrics">
          <div class="metric-col">
            <div class="metric-title">加班工时</div>
            <div class="metric-val mono-num c-blue">${C.formatHours(sum.totalOvertimeMinutes)}h</div>
          </div>
          <div class="metric-col">
            <div class="metric-title">加班费</div>
            <div class="metric-val mono-num c-orange">${moneyText(sum.overtimePay)}</div>
          </div>
        </div>`;
    } else if (eff.mode === "hourly") {
      summaryTopHtml = `
        <div>
          <div class="summary-main-label">本周期预估总收入（${C.ACCOUNTING_MODES.hourly.shortTitle}）</div>
          <div class="summary-main-val mono-num">${moneyText(sum.estimatedTotalPay)}</div>
        </div>
        <div class="summary-metrics">
          <div class="metric-col">
            <div class="metric-title">总工时</div>
            <div class="metric-val mono-num c-blue">${C.formatHours(sum.totalOvertimeMinutes)}h</div>
          </div>
          <div class="metric-col">
            <div class="metric-title">时薪</div>
            <div class="metric-val mono-num c-green">${moneyText(C.effectiveHourlyRate(eff))}</div>
          </div>
        </div>`;
    } else {
      const remainDays = sum.allTimeRemainingCompOffMinutes / (eff.hoursPerWorkday * 60);
      summaryTopHtml = `
        <div>
          <div class="summary-main-label">累计剩余可调休</div>
          <div class="summary-main-val mono-num ${remainDays >= 0 ? "c-green" : "c-red"}">${remainDays.toFixed(2)} 天</div>
        </div>
        <div class="summary-metrics">
          <div class="metric-col">
            <div class="metric-title">本周期加班</div>
            <div class="metric-val mono-num c-blue">${C.formatHours(sum.totalOvertimeMinutes)}h</div>
          </div>
          <div class="metric-col">
            <div class="metric-title">本周期已休</div>
            <div class="metric-val mono-num c-purple">${C.formatHours(sum.cycleCompOffUsedMinutes)}h</div>
          </div>
        </div>`;
    }

    const lockCapSuffix = sum.paidCapMinutes > 0 ? ` · 上限 ${C.formatHours(sum.paidCapMinutes)}h` : "";
    const lockHtml = sum.isRateLocked
      ? `<div class="rate-lock-strip">
          <span>🔒 已锁当期历史费率（底薪 ${moneyText(eff.baseSalary)}${lockCapSuffix}）</span>
          <button id="btn-unlock-rate" type="button">按新费率重算</button>
        </div>`
      : "";

    // Live Timer
    const timerHtml = snapshot.activeTimer
      ? `<div class="timer-card running">
          <div class="timer-left">
            <span class="timer-dot"></span>
            <div>
              <div class="timer-sub">加班计时中 · 始于 ${C.formatClockTime(new Date(snapshot.activeTimer.startedAt))}</div>
              <div id="live-timer-clock" class="timer-clock">${formatElapsed(snapshot.activeTimer.startedAt)}</div>
            </div>
          </div>
          <div class="timer-actions">
            <button id="btn-stop-timer" class="btn-primary green" type="button">结束保存</button>
            <button id="btn-cancel-timer" class="btn-secondary" type="button">放弃</button>
          </div>
        </div>`
      : `<div class="timer-card">
          <div class="timer-left">
            <span style="font-size:18px">⏱</span>
            <span class="timer-idle-text">实时加班打卡（纯本地安全记录）</span>
          </div>
          <button id="btn-start-timer" class="btn-primary" type="button">开始计时</button>
        </div>`;

    // Calendar Grid
    const cellsHtml = grid
      .map((dt) => {
        if (!dt) return `<div class="day-cell-empty"></div>`;
        const key = C.dateKeyFromDate(dt);
        const e = snapshot.entries[key];
        const special = C.holidayInfo(key);
        const isToday = key === ui.todayKey;
        const isSelected = key === ui.selectedDateKey;
        const isRest = special ? special.kind !== "makeupWorkday" : C.isNaturalWeekend(dt);
        const dayNum = dt.getDate();
        const showMonthPrefix = !cyc.isNaturalMonth && dayNum === 1;
        const dayLabel = showMonthPrefix ? `${dt.getMonth() + 1}/1` : String(dayNum);

        const alloc = sum.entryAllocations ? sum.entryAllocations[key] : null;
        const isFullComp =
          eff.mode !== "compOff" &&
          e &&
          e.overtimeMinutes > 0 &&
          (alloc ? alloc.isFullyConvertedToCompOff : Boolean(e.convertOvertimeToCompOff));
        const isPartialComp =
          eff.mode !== "compOff" && e && e.overtimeMinutes > 0 && Boolean(alloc && alloc.isPartiallyConvertedToCompOff);

        let bgCls = "";
        if (isFullComp) bgCls = "has-compoff";
        else if (e && e.overtimeMinutes > 0) bgCls = `has-${e.rateType}`;
        else if (e && e.compOffUsedMinutes > 0) bgCls = "has-compoff";

        let badgeHtml = "";
        if (e && e.compOffUsedMinutes > 0 && e.overtimeMinutes > 0) {
          badgeHtml = `<span class="day-badge bg-purple">调${C.formatHours(e.compOffUsedMinutes)}h</span>`;
        } else if (eff.showShiftBadgeOnCalendar && e && C.SHIFT_TAG_MAP[e.shiftTag]?.badgeText) {
          badgeHtml = `<span class="day-badge ${shiftBadgeColorClass(e.shiftTag)}">${C.SHIFT_TAG_MAP[e.shiftTag].badgeText}</span>`;
        } else if (e && e.compOffUsedMinutes > 0) {
          badgeHtml = `<span class="day-badge bg-purple">调</span>`;
        } else if (special) {
          const spColor =
            special.kind === "statutoryHoliday"
              ? "c-red"
              : special.kind === "holidayRest"
              ? "c-orange"
              : "c-indigo";
          badgeHtml = `<span class="day-badge special-text ${spColor}">${escapeHtml(special.shortBadge)}</span>`;
        }

        let bottomHtml = `<span class="day-hours">&nbsp;</span>`;
        if (e && e.overtimeMinutes > 0) {
          const pay = alloc ? alloc.pay : C.payForEntry(e, eff);
          const hoursColor = isFullComp ? "c-purple" : rateColorClass(e.rateType);
          let subHtml = "";
          if (eff.mode !== "compOff") {
            if (isFullComp) {
              subHtml = `<span class="day-compoff-mini">转调休</span>`;
            } else if (isPartialComp) {
              subHtml = `<span class="day-compoff-mini mono-num">${eff.showMoneyOnCalendar ? `${moneyText(pay, "¥", true)}·调` : "含转调"}</span>`;
            } else if (eff.showMoneyOnCalendar && pay > 0) {
              subHtml = `<span class="day-money mono-num">${moneyText(pay, "¥", true)}</span>`;
            }
          }
          bottomHtml = `
            <span class="day-hours mono-num ${hoursColor}">+${C.formatHours(e.overtimeMinutes)}h</span>
            ${subHtml}`;
        } else if (e && e.compOffUsedMinutes > 0) {
          bottomHtml = `<span class="day-compoff-text mono-num">休${C.formatHours(e.compOffUsedMinutes)}h</span>`;
        }

        return `<button class="day-cell ${bgCls} ${isSelected ? "selected" : ""}" data-date="${key}" type="button">
          <div class="day-top">
            <span class="day-num-wrap">
              <span class="day-num ${isToday ? "today" : isRest ? "rest" : ""}">${dayLabel}</span>
              ${e && e.note ? `<span class="day-note-dot"></span>` : ""}
            </span>
            ${badgeHtml}
          </div>
          <div class="day-bottom">${bottomHtml}</div>
        </button>`;
      })
      .join("");

    // Quick Day Editor
    const entryAlloc = sum.entryAllocations ? sum.entryAllocations[entry.dateKey] : null;
    const entryPay = entryAlloc ? entryAlloc.pay : C.payForEntry(entry, eff);
    const isClockCutoff = Boolean(entry.startTime && entry.endTime && eff.dailyPaidCutoffTime);
    const cutoffTag = isClockCutoff
      ? `${eff.dailyPaidCutoffTime}后`
      : `超单日${C.formatHours(Math.round((eff.dailyWeekdayPaidCapHours || 0) * 60))}h`;

    let editorPayStatusHtml = "";
    if (eff.mode !== "compOff" && entry.overtimeMinutes > 0) {
      if ((entryAlloc && entryAlloc.isFullyConvertedToCompOff) || entry.convertOvertimeToCompOff) {
        let lbl = "超额转调";
        if (entry.convertOvertimeToCompOff) lbl = "手动转调";
        else if (entryAlloc && entryAlloc.dailyCutoffCompOffMinutes > 0 && entryAlloc.overflowCompOffMinutes === 0) {
          lbl = `${eff.dailyPaidCutoffTime || "21:30"}后转调`;
        }
        editorPayStatusHtml = `<span class="c-purple mono-num" style="font-weight:700">· ${lbl} ${moneyText(0)}</span>`;
      } else if (entryAlloc && entryAlloc.isPartiallyConvertedToCompOff) {
        editorPayStatusHtml = `<span class="c-orange mono-num" style="font-weight:600">· ${moneyText(entryPay)}</span><span class="c-purple mono-num" style="font-weight:700">· 转+${C.formatHours(entryAlloc.compOffEarnedMinutes)}h</span>`;
      } else {
        editorPayStatusHtml = `<span class="c-orange mono-num" style="font-weight:600">· ${moneyText(entryPay)}</span>`;
      }
    }

    let compOffToggleBarHtml = "";
    if (eff.mode !== "compOff" && entry.overtimeMinutes > 0) {
      const hasAutoComp = Boolean(
        entryAlloc && (entryAlloc.dailyCutoffCompOffMinutes > 0 || entryAlloc.overflowCompOffMinutes > 0)
      );
      const isHighlighted = entry.convertOvertimeToCompOff || hasAutoComp;
      let descText = "不计加班费？可将当天加班直接转为调休";
      if (entry.convertOvertimeToCompOff) {
        descText = "已手动转调休（不算加班费，不占月度上限）";
      } else if (entryAlloc && entryAlloc.dailyCutoffCompOffMinutes > 0 && entryAlloc.overflowCompOffMinutes > 0) {
        descText = `${cutoffTag}转调 ${C.formatHours(entryAlloc.dailyCutoffCompOffMinutes)}h + 月超转调 ${C.formatHours(entryAlloc.overflowCompOffMinutes)}h`;
      } else if (entryAlloc && entryAlloc.dailyCutoffCompOffMinutes > 0) {
        descText =
          entryAlloc.paidMinutes > 0
            ? `${cutoffTag}不计薪：计薪 ${C.formatHours(entryAlloc.paidMinutes)}h · 转调 ${C.formatHours(entryAlloc.dailyCutoffCompOffMinutes)}h`
            : `全段在${cutoffTag}，当日 ${C.formatHours(entryAlloc.dailyCutoffCompOffMinutes)}h 自动转调`;
      } else if (entryAlloc && entryAlloc.overflowCompOffMinutes > 0) {
        descText =
          entryAlloc.paidMinutes > 0
            ? `超上限：计薪 ${C.formatHours(entryAlloc.paidMinutes)}h · 自动转调 ${C.formatHours(entryAlloc.overflowCompOffMinutes)}h`
            : `已达月计薪上限，当日 ${C.formatHours(entryAlloc.overflowCompOffMinutes)}h 自动转调`;
      }
      compOffToggleBarHtml = `
        <div class="compoff-toggle-bar ${isHighlighted ? "active" : ""}">
          <span class="compoff-toggle-desc">${escapeHtml(descText)}</span>
          <button id="btn-toggle-compoff" class="compoff-toggle-btn ${entry.convertOvertimeToCompOff ? "on" : ""}" type="button">
            ${entry.convertOvertimeToCompOff ? "已转调休 ✓" : "转为调休"}
          </button>
        </div>`;
    }

    // Progress Bar (Dual-segment when paid cap enabled) + Comp-Off Ledger Strip
    let summaryProgressHtml = "";
    if (eff.mode !== "compOff" && sum.paidCapMinutes > 0) {
      const denom = Math.max(sum.paidCapMinutes, sum.paidOvertimeMinutes + sum.cycleCompOffEarnedMinutes, 1);
      const paidPct = Math.min(100, Math.max(0, (sum.paidOvertimeMinutes / denom) * 100));
      const compPct = Math.min(100 - paidPct, Math.max(0, (sum.cycleCompOffEarnedMinutes / denom) * 100));
      const capHitCls = sum.paidOvertimeMinutes >= sum.paidCapMinutes ? "c-orange" : "c-blue";
      summaryProgressHtml = `
        <div class="summary-bottom">
          <div class="summary-meta-row">
            <div class="summary-meta-left">
              <span>平时 ${C.formatHours(sum.weekdayMinutes)}h · 周末 ${C.formatHours(sum.weekendMinutes)}h · 节日 ${C.formatHours(sum.holidayMinutes)}h</span>
            </div>
            <span class="mono-num" style="font-weight:700;white-space:nowrap">
              <span class="${capHitCls}">计薪 ${C.formatHours(sum.paidOvertimeMinutes)}/${C.formatHours(sum.paidCapMinutes)}h</span>${sum.cycleCompOffEarnedMinutes > 0 ? `<span class="c-purple"> · 转+${C.formatHours(sum.cycleCompOffEarnedMinutes)}h</span>` : ""}
            </span>
          </div>
          <div class="health-track dual">
            ${paidPct > 0 ? `<div class="health-fill-paid" style="width:${paidPct.toFixed(2)}%"></div>` : ""}
            ${compPct > 0 ? `<div class="health-fill-comp" style="width:${compPct.toFixed(2)}%"></div>` : ""}
          </div>
        </div>`;
    } else {
      summaryProgressHtml = `
        <div class="summary-bottom">
          <div class="summary-meta-row">
            <div class="summary-meta-left">
              <span>平时 ${C.formatHours(sum.weekdayMinutes)}h · 周末 ${C.formatHours(sum.weekendMinutes)}h · 节日 ${C.formatHours(sum.holidayMinutes)}h</span>
              ${sum.cycleCompOffUsedMinutes > 0 && eff.mode !== "compOff" ? `<span class="comp-inline-badge">· 调休-${C.formatHours(sum.cycleCompOffUsedMinutes)}h</span>` : ""}
            </div>
            <span class="${healthTextClass(sum.healthLevel)} mono-num" style="font-weight:700;white-space:nowrap">${pct}% / ${Math.round(eff.monthlyHealthLimitHours)}h</span>
          </div>
          <div class="health-track">
            <div class="health-fill ${healthColorClass(sum.healthLevel)}" style="width:${barWidth}%"></div>
          </div>
        </div>`;
    }

    let compOffLedgerStripHtml = "";
    if (
      eff.mode !== "compOff" &&
      (sum.paidCapMinutes > 0 ||
        Boolean(eff.dailyPaidCutoffTime) ||
        (eff.dailyWeekdayPaidCapHours || 0) > 0 ||
        sum.cycleCompOffEarnedMinutes > 0 ||
        sum.cycleCompOffUsedMinutes > 0 ||
        sum.allTimeRemainingCompOffMinutes !== 0)
    ) {
      const remainMin = sum.allTimeRemainingCompOffMinutes;
      const remainDays = (remainMin / (eff.hoursPerWorkday * 60)).toFixed(2);
      compOffLedgerStripHtml = `
        <div class="compoff-ledger-strip">
          <span class="mono-num">转调 +${C.formatHours(sum.cycleCompOffEarnedMinutes)}h · 已休 -${C.formatHours(sum.cycleCompOffUsedMinutes)}h</span>
          <span class="mono-num ${remainMin >= 0 ? "c-purple" : "c-red"}" style="font-weight:700">可调休 ${C.formatHours(remainMin)}h (${remainDays}天)</span>
        </div>`;
    }
    const extrasTags = [];
    if (entry.compOffUsedMinutes > 0) extrasTags.push(`调休${C.formatHours(entry.compOffUsedMinutes)}h`);
    if (entry.allowance > 0) extrasTags.push(`补${moneyText(entry.allowance)}`);
    if (entry.deduction > 0) extrasTags.push(`扣${moneyText(entry.deduction)}`);
    if (entry.note) extrasTags.push(entry.note);
    const extrasTitle = extrasTags.length ? `备注与调休：${extrasTags.join(" · ")}` : "备注 / 补贴扣款 / 请调休";

    const rateBtnsHtml = ["weekday", "weekend", "holiday"]
      .map((rt) => {
        const active = entry.rateType === rt;
        const mult = C.multiplierFor(eff, rt).toFixed(1);
        return `<button class="seg-btn ${active ? "active" : ""}" data-rate="${rt}" type="button">${C.RATE_TYPES[rt].shortLabel} ${mult}x</button>`;
      })
      .join("");

    const shiftPillsHtml = C.SHIFT_TAGS.map((t) => {
      const active = entry.shiftTag === t.id;
      return `<button class="shift-pill ${active ? "active" : ""}" data-shift="${t.id}" type="button">${t.label}</button>`;
    }).join("");

    const presetsHtml = snapshot.settings.quickHourPresets
      .map((h) => {
        const min = Math.round(h * 60);
        const active = entry.overtimeMinutes === min && min > 0;
        return `<button class="preset-btn mono-num ${active ? "active" : ""}" data-preset="${h}" type="button">${C.formatHours(min)}h</button>`;
      })
      .join("");

    const inputAreaHtml =
      ui.inputMode === 0
        ? `<div class="preset-grid">${presetsHtml}</div>
           <div class="fine-tune-row">
             <button class="btn-secondary" data-adjust="-30" type="button">-0.5h</button>
             <button class="btn-secondary" data-adjust="30" type="button">+0.5h</button>
             <button class="btn-secondary" data-adjust="15" type="button">+15m</button>
             <span class="spacer"></span>
             <button class="btn-secondary" id="btn-zero-hours" type="button">清零</button>
           </div>`
        : `<div class="field-grid-3">
             <div class="field-group">
               <label class="field-label" for="inp-start">开始 (HH:MM)</label>
               <input id="inp-start" class="ios-input" type="time" value="${escapeHtml(entry.startTime || "19:00")}" />
             </div>
             <div class="field-group">
               <label class="field-label" for="inp-end">结束 (早于开始=次日)</label>
               <input id="inp-end" class="ios-input" type="time" value="${escapeHtml(entry.endTime || "21:30")}" />
             </div>
             <div class="field-group">
               <label class="field-label" for="inp-break">休(分)</label>
               <input id="inp-break" class="ios-input" type="number" inputmode="numeric" min="0" value="${entry.breakMinutes}" />
             </div>
           </div>
           <button id="btn-apply-range" class="btn-primary full" type="button">应用起止时间</button>`;

    container.innerHTML = `
      ${bannerHtml}
      <div class="cycle-strip">
        <button id="btn-prev-cycle" class="circle-arrow-btn" type="button" aria-label="上一周期">‹</button>
        <div class="cycle-titles">
          <div class="cycle-title">${escapeHtml(cyc.title)}</div>
          <div class="cycle-subtitle">${escapeHtml(cyc.subtitle)}</div>
        </div>
        <button id="btn-next-cycle" class="circle-arrow-btn" type="button" aria-label="下一周期">›</button>
      </div>

      <section class="card">
        ${lockHtml}
        <div class="summary-top">${summaryTopHtml}</div>
        ${summaryProgressHtml}
        ${compOffLedgerStripHtml}
      </section>

      ${timerHtml}

      <section class="card">
        <div class="weekday-header">
          ${["一", "二", "三", "四", "五", "六", "日"]
            .map((w, i) => `<div class="weekday-label ${i >= 5 ? "weekend" : ""}">${w}</div>`)
            .join("")}
        </div>
        <div class="calendar-grid">${cellsHtml}</div>
      </section>

      <section class="card">
        <div class="editor-header">
          <div class="editor-title">${escapeHtml(dayHeader)}</div>
          <div class="editor-header-actions">
            ${ui.inputMode === 0 ? `<button id="btn-auto-advance" class="pill-toggle ${snapshot.settings.autoAdvanceAfterQuickSelect ? "active" : ""}" type="button">${snapshot.settings.autoAdvanceAfterQuickSelect ? "连录下一天 ✓" : "连录下一天"}</button>` : ""}
            ${!C.isEffectivelyEmpty(entry) ? `<button id="btn-clear-day" class="btn-secondary danger" type="button">清空</button>` : ""}
          </div>
        </div>

        <div class="segmented">${rateBtnsHtml}</div>
        <div class="shift-scroll">${shiftPillsHtml}</div>

        <div class="editor-status-row">
          <div class="editor-status-left">
            <span style="color:var(--text-secondary);font-weight:600">${eff.mode === "hourly" ? "当日工时：" : "加班时长："}</span>
            <span class="editor-status-hours mono-num">${C.formatHours(entry.overtimeMinutes)} 小时</span>
            ${editorPayStatusHtml}
            ${entry.compOffUsedMinutes > 0 ? `<span class="c-purple mono-num" style="font-weight:700">· 调休-${C.formatHours(entry.compOffUsedMinutes)}h</span>` : ""}
          </div>
          <div class="segmented editor-mode-seg">
            <button class="seg-btn ${ui.inputMode === 0 ? "active" : ""}" data-inputmode="0" type="button">快捷选</button>
            <button class="seg-btn ${ui.inputMode === 1 ? "active" : ""}" data-inputmode="1" type="button">起止时间</button>
          </div>
        </div>

        ${inputAreaHtml}
        ${compOffToggleBarHtml}

        <details id="extras-details" class="extras-disclosure" ${ui.extrasOpen ? "open" : ""}>
          <summary>${escapeHtml(extrasTitle)}</summary>
          <div class="extras-body">
            <div class="field-grid-3-eq">
              <div class="field-group">
                <label class="field-label" for="inp-compoff">请调休(h)</label>
                <input id="inp-compoff" class="ios-input" type="number" step="0.5" min="0" inputmode="decimal" value="${entry.compOffUsedMinutes > 0 ? C.formatHours(entry.compOffUsedMinutes) : "0"}" />
              </div>
              <div class="field-group">
                <label class="field-label" for="inp-allowance">补贴(¥)</label>
                <input id="inp-allowance" class="ios-input" type="number" step="1" min="0" inputmode="decimal" value="${entry.allowance > 0 ? C.formatMoney(entry.allowance) : "0"}" />
              </div>
              <div class="field-group">
                <label class="field-label" for="inp-deduction">扣款(¥)</label>
                <input id="inp-deduction" class="ios-input" type="number" step="1" min="0" inputmode="decimal" value="${entry.deduction > 0 ? C.formatMoney(entry.deduction) : "0"}" />
              </div>
            </div>
            <input id="inp-note" class="ios-input" type="text" placeholder="备注（如：项目发版 / 夜班餐补）" value="${escapeHtml(entry.note)}" />
            <button id="btn-save-extras" class="btn-primary full" type="button">保存当日详情</button>
          </div>
        </details>
      </section>
    `;

    // Bind events
    document.getElementById("btn-dismiss-install")?.addEventListener("click", () => {
      prefs.dismissedInstallBanner = true;
      persistPrefs();
      render();
    });
    document.getElementById("btn-prev-cycle")?.addEventListener("click", () => shiftCycle(-1));
    document.getElementById("btn-next-cycle")?.addEventListener("click", () => shiftCycle(1));
    document.getElementById("btn-unlock-rate")?.addEventListener("click", () => {
      delete snapshot.cycleRateSnapshots[cyc.cycleKey];
      snapshot.settingsUpdatedAt = new Date().toISOString();
      persistSnapshot(true);
      showToast(`已按最新薪资倍率重算 ${cyc.title}`);
      render();
    });
    document.getElementById("btn-start-timer")?.addEventListener("click", startLiveTimer);
    document.getElementById("btn-stop-timer")?.addEventListener("click", stopAndSaveLiveTimer);
    document.getElementById("btn-cancel-timer")?.addEventListener("click", cancelLiveTimer);

    container.querySelectorAll(".day-cell[data-date]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.selectedDateKey = btn.dataset.date;
        render();
      });
    });

    document.getElementById("btn-auto-advance")?.addEventListener("click", () => {
      snapshot.settings.autoAdvanceAfterQuickSelect = !snapshot.settings.autoAdvanceAfterQuickSelect;
      persistSnapshot(false);
      showToast(snapshot.settings.autoAdvanceAfterQuickSelect ? "已开启连录：点工时自动跳至下一天" : "已关闭连录模式");
      render();
    });

    document.getElementById("btn-clear-day")?.addEventListener("click", () => {
      const k = ui.selectedDateKey;
      deleteEntry(k);
      showToast(`已清空 ${k} 记录`);
      render();
    });

    container.querySelectorAll("[data-rate]").forEach((btn) => {
      btn.addEventListener("click", () => setRateType(btn.dataset.rate));
    });
    container.querySelectorAll("[data-shift]").forEach((btn) => {
      btn.addEventListener("click", () => setShiftTag(btn.dataset.shift));
    });
    container.querySelectorAll("[data-inputmode]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.inputMode = Number(btn.dataset.inputmode);
        render();
      });
    });
    container.querySelectorAll("[data-preset]").forEach((btn) => {
      btn.addEventListener("click", () => setQuickHours(Number(btn.dataset.preset)));
    });
    container.querySelectorAll("[data-adjust]").forEach((btn) => {
      btn.addEventListener("click", () => adjustMinutes(Number(btn.dataset.adjust)));
    });
    document.getElementById("btn-zero-hours")?.addEventListener("click", () => setQuickHours(0));
    document.getElementById("btn-toggle-compoff")?.addEventListener("click", toggleSelectedConvertToCompOff);

    document.getElementById("btn-apply-range")?.addEventListener("click", () => {
      const s = document.getElementById("inp-start").value;
      const e = document.getElementById("inp-end").value;
      const b = parseInt(document.getElementById("inp-break").value, 10) || 0;
      try {
        const res = C.calculateTimeRange(s, e, b);
        const cur = selectedEntry();
        cur.overtimeMinutes = res.durationMinutes;
        cur.startTime = s;
        cur.endTime = e;
        cur.crossesMidnight = res.crossesMidnight;
        cur.breakMinutes = Math.max(0, b);
        upsertEntry(cur);
        showToast(`已保存 ${C.formatHours(res.durationMinutes)} 小时${res.crossesMidnight ? "（跨夜）" : ""}`);
        render();
      } catch (err) {
        showToast(err.message || "时间格式无效", true);
      }
    });

    const detailsEl = document.getElementById("extras-details");
    detailsEl?.addEventListener("toggle", () => {
      ui.extrasOpen = detailsEl.open;
    });

    document.getElementById("btn-save-extras")?.addEventListener("click", () => {
      const compHours = parseFloat(document.getElementById("inp-compoff").value) || 0;
      const allowance = parseFloat(document.getElementById("inp-allowance").value) || 0;
      const deduction = parseFloat(document.getElementById("inp-deduction").value) || 0;
      const note = document.getElementById("inp-note").value || "";
      const updated = C.updatingExtras(
        selectedEntry(),
        Math.max(0, Math.round(compHours * 60)),
        allowance,
        deduction,
        note
      );
      upsertEntry(updated);
      showToast("已更新当日详情");
      render();
    });
  }

  // -------------------- TAB 2: STATS --------------------
  function renderStatsTab(container) {
    const cyc = currentCycle();
    const sum = C.summarize(snapshot.entries, cyc, snapshot.settings, snapshot.cycleRateSnapshots);
    const eff = C.effectiveSettings(cyc, snapshot.settings, snapshot.cycleRateSnapshots).settings;
    const ys = C.summarizeYear(snapshot.entries, ui.anchorYear, snapshot.settings, snapshot.cycleRateSnapshots);
    const trends = C.recentCyclesTrend(snapshot.entries, ui.anchorYear, ui.anchorMonth, 6, snapshot.settings, snapshot.cycleRateSnapshots);
    const maxMin = Math.max(360, ...trends.map((t) => t.totalMinutes));
    const rows = C.recordedEntries(cyc, snapshot.entries);

    const secondBox =
      snapshot.settings.mode !== "compOff"
        ? `<div class="stat-box">
             <div class="stat-sub">${snapshot.settings.mode === "hourly" ? "年度总收入" : "年度加班费"}</div>
             <div class="stat-box-val mono-num c-orange">${moneyText(ys.totalOvertimePay)}</div>
             <div class="stat-sub">共 ${ys.activeMonthsCount} 个月有记录</div>
           </div>`
        : `<div class="stat-box">
             <div class="stat-sub">剩余可调休</div>
             <div class="stat-box-val mono-num c-purple">${(sum.allTimeRemainingCompOffMinutes / (snapshot.settings.hoursPerWorkday * 60)).toFixed(2)}天</div>
             <div class="stat-sub">累计净余</div>
           </div>`;

    const barsHtml = trends
      .map((pt) => {
        const active = pt.cycleKey === cyc.cycleKey;
        const hPct = pt.totalMinutes > 0 ? Math.max(8, Math.round((pt.totalMinutes / maxMin) * 100)) : 0;
        return `<button class="trend-col ${active ? "active" : ""}" data-jump-year="${pt.anchorYear}" data-jump-month="${pt.anchorMonth}" type="button">
          <div class="trend-hours mono-num">${pt.totalMinutes > 0 ? `${C.formatHours(pt.totalMinutes)}h` : "-"}</div>
          <div class="trend-bar-track">
            ${hPct > 0 ? `<div class="trend-bar-fill" style="height:${hPct}%"></div>` : ""}
          </div>
          <div class="trend-month">${escapeHtml(pt.shortLabel)}</div>
          ${snapshot.settings.mode !== "compOff" ? `<div class="trend-pay mono-num">${pt.overtimePay > 0 ? moneyText(pt.overtimePay, "¥", true) : "¥0"}</div>` : ""}
        </button>`;
      })
      .join("");

    const ledgerHtml = rows.length
      ? rows
          .map((e) => {
            const dt = C.parseDateKey(e.dateKey) || new Date();
            const wd = C.weekdayChineseLabel(dt);
            const sp = C.holidayInfo(e.dateKey);
            const alloc = sum.entryAllocations ? sum.entryAllocations[e.dateKey] : null;
            const pay = alloc ? alloc.pay : C.payForEntry(e, eff);
            const isFullComp = eff.mode !== "compOff" && e.overtimeMinutes > 0 && (alloc ? alloc.isFullyConvertedToCompOff : Boolean(e.convertOvertimeToCompOff));
            const badgeText = C.SHIFT_TAG_MAP[e.shiftTag]?.badgeText;
            const detailParts = [];
            if (e.startTime && e.endTime) detailParts.push(`${e.startTime}-${e.endTime}${e.crossesMidnight ? "(+1天)" : ""}`);
            if (e.allowance > 0) detailParts.push(`补贴+${moneyText(e.allowance)}`);
            if (e.deduction > 0) detailParts.push(`扣款-${moneyText(e.deduction)}`);
            if (e.note) detailParts.push(e.note);

            let payLineHtml = "";
            if (eff.mode !== "compOff" && e.overtimeMinutes > 0) {
              const parts = [];
              if (pay > 0) parts.push(`<span class="c-orange">${moneyText(pay)}</span>`);
              if (alloc && alloc.manualCompOffMinutes > 0) {
                parts.push(`<span class="c-purple">手动转调+${C.formatHours(alloc.manualCompOffMinutes)}h</span>`);
              } else if (alloc) {
                if (alloc.dailyCutoffCompOffMinutes > 0) {
                  const isClk = Boolean(e.startTime && e.endTime && eff.dailyPaidCutoffTime);
                  const tag = isClk ? `${eff.dailyPaidCutoffTime}后转调` : "超日限转调";
                  parts.push(`<span class="c-purple">${escapeHtml(tag)}+${C.formatHours(alloc.dailyCutoffCompOffMinutes)}h</span>`);
                }
                if (alloc.overflowCompOffMinutes > 0) {
                  parts.push(`<span class="c-purple">月超转调+${C.formatHours(alloc.overflowCompOffMinutes)}h</span>`);
                }
              }
              if (parts.length) payLineHtml = `<div class="ledger-pay mono-num">${parts.join(" · ")}</div>`;
            }

            return `<button class="ledger-row" data-ledger-date="${e.dateKey}" type="button">
              <div>
                <div class="ledger-date-row mono-num">
                  <span>${e.dateKey.slice(5)} ${wd}</span>
                  ${sp ? `<span class="mini-pill ${sp.kind === "makeupWorkday" ? "bg-indigo" : "bg-red"}">${escapeHtml(sp.shortBadge)}</span>` : ""}
                  ${badgeText ? `<span class="mini-pill ${shiftBadgeColorClass(e.shiftTag)}">${badgeText}</span>` : ""}
                </div>
                ${detailParts.length ? `<div class="ledger-detail">${escapeHtml(detailParts.join(" · "))}</div>` : ""}
              </div>
              <div class="ledger-right">
                <div>
                  ${e.overtimeMinutes > 0 ? `<span class="ledger-hours mono-num ${isFullComp ? "c-purple" : ""}">+${C.formatHours(e.overtimeMinutes)}h · ${C.RATE_TYPES[e.rateType].shortLabel}${C.multiplierFor(eff, e.rateType).toFixed(1)}x</span>` : ""}
                  ${e.compOffUsedMinutes > 0 ? `<span class="ledger-comp mono-num"> 已休-${C.formatHours(e.compOffUsedMinutes)}h</span>` : ""}
                </div>
                ${payLineHtml}
              </div>
            </button>`;
          })
          .join("")
      : `<div style="text-align:center;color:var(--text-secondary);font-size:13px;padding:24px 0">本周期暂无记录</div>`;

    let statsCompStripHtml = "";
    if (
      snapshot.settings.mode !== "compOff" &&
      (snapshot.settings.monthlyPaidOvertimeCapHours > 0 ||
        Boolean(snapshot.settings.dailyPaidCutoffTime) ||
        (snapshot.settings.dailyWeekdayPaidCapHours || 0) > 0 ||
        sum.allTimeRemainingCompOffMinutes !== 0 ||
        sum.cycleCompOffEarnedMinutes > 0 ||
        sum.cycleCompOffUsedMinutes > 0)
    ) {
      const remainMin = sum.allTimeRemainingCompOffMinutes;
      const remainDays = (remainMin / (snapshot.settings.hoursPerWorkday * 60)).toFixed(2);
      statsCompStripHtml = `
        <div class="compoff-ledger-strip" style="margin-top:9px">
          <span class="mono-num ${remainMin >= 0 ? "c-purple" : "c-red"}" style="font-weight:700">累计可调休 ${C.formatHours(remainMin)}h (${remainDays}天)</span>
          <span class="mono-num">本期转+${C.formatHours(sum.cycleCompOffEarnedMinutes)}h / 休-${C.formatHours(sum.cycleCompOffUsedMinutes)}h</span>
        </div>`;
    }

    container.innerHTML = `
      <section class="card">
        <div class="stat-header">
          <div class="stat-title">${ys.year} 年度加班汇总</div>
          <div class="stat-sub">共 ${ys.recordedDaysCount} 天</div>
        </div>
        <div class="stat-boxes">
          <div class="stat-box">
            <div class="stat-sub">年度总工时</div>
            <div class="stat-box-val mono-num c-blue">${C.formatHours(ys.totalMinutes)}h</div>
            <div class="stat-sub">月均 ${ys.averageMonthlyHours.toFixed(1)}h</div>
          </div>
          ${secondBox}
        </div>
        <div class="stat-sub">分类合计：平时 ${C.formatHours(ys.weekdayMinutes)}h · 周末 ${C.formatHours(ys.weekendMinutes)}h · 节假日 ${C.formatHours(ys.holidayMinutes)}h</div>
        ${statsCompStripHtml}
      </section>

      <section class="card">
        <div class="stat-header">
          <div class="stat-title">近 6 个考勤周期趋势</div>
          <div class="stat-sub">点柱子可切月份</div>
        </div>
        <div class="trend-bars">${barsHtml}</div>
      </section>

      <section class="card">
        <div class="stat-header">
          <div>
            <div class="stat-title">${escapeHtml(cyc.title)} 明细流水（${rows.length} 天）</div>
            <div class="stat-sub">${cyc.startKey} 至 ${cyc.endKey} · 点任意行编辑</div>
          </div>
          <button id="btn-stats-csv" class="btn-secondary" type="button">导出CSV</button>
        </div>
        <div class="ledger-list">${ledgerHtml}</div>
      </section>
    `;

    container.querySelectorAll("[data-jump-year]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.anchorYear = Number(btn.dataset.jumpYear);
        ui.anchorMonth = Number(btn.dataset.jumpMonth);
        const c = currentCycle();
        if (ui.selectedDateKey < c.startKey || ui.selectedDateKey > c.endKey) {
          ui.selectedDateKey = ui.todayKey >= c.startKey && ui.todayKey <= c.endKey ? ui.todayKey : c.startKey;
        }
        render();
      });
    });

    container.querySelectorAll("[data-ledger-date]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.selectedDateKey = btn.dataset.ledgerDate;
        ui.tab = "calendar";
        render();
      });
    });

    document.getElementById("btn-stats-csv")?.addEventListener("click", exportCurrentCSV);
  }

  // -------------------- TAB 3: BATCH & SMART IMPORT --------------------
  function getImportYearMonthParts() {
    const m = /^(\d{4})-(\d{2})$/.exec(ui.importYearMonth || "");
    if (m) return { defaultYear: Number(m[1]), defaultMonth: Number(m[2]) };
    return { defaultYear: ui.anchorYear, defaultMonth: ui.anchorMonth };
  }

  function applyParsedImportResult(result, sourceLabel) {
    ui.importParsedItems = result.items || [];
    ui.importSelectedKeys = new Set(ui.importParsedItems.map((it) => it.dateKey));
    ui.importIgnoredCount = (result.ignored || []).length;
    if (ui.importParsedItems.length === 0) {
      showToast(`${sourceLabel}未识别到有效的「日期 + 工时」记录，请检查格式`, true);
    } else {
      showToast(`已从${sourceLabel}识别出 ${ui.importParsedItems.length} 天记录，请确认后一键导入`);
    }
    render();
  }

  function renderBatchTab(container) {
    const cyc = currentCycle();
    const modeSwitcherHtml = `
      <div class="segmented">
        <button class="seg-btn ${ui.batchSubMode === "smartImport" ? "active" : ""}" data-batchmode="smartImport" type="button">✨ Excel / 文本智能导入</button>
        <button class="seg-btn ${ui.batchSubMode === "calendar" ? "active" : ""}" data-batchmode="calendar" type="button">📅 日历多选批量</button>
      </div>`;

    if (ui.batchSubMode === "smartImport") {
      renderSmartImportView(container, modeSwitcherHtml);
      return;
    }

    const grid = C.calendarGridDays(cyc);

    const gridHtml = grid
      .map((dt) => {
        if (!dt) return `<div style="height:38px"></div>`;
        const key = C.dateKeyFromDate(dt);
        const picked = ui.batchSelectedKeys.has(key);
        return `<button class="batch-day-btn mono-num ${picked ? "picked" : ""}" data-bdate="${key}" type="button">${dt.getDate()}</button>`;
      })
      .join("");

    container.innerHTML = `
      ${modeSwitcherHtml}
      <div class="batch-toolbar">
        <button id="btn-pick-weekdays" class="btn-secondary" type="button">全选工作日</button>
        <button id="btn-pick-weekends" class="btn-secondary" type="button">全选周末</button>
        <span class="spacer"></span>
        <button id="btn-pick-clear" class="nav-text-btn" type="button" style="font-size:13px">清空(${ui.batchSelectedKeys.size})</button>
      </div>

      <section class="card">
        <div class="weekday-header">
          ${["一", "二", "三", "四", "五", "六", "日"]
            .map((w, i) => `<div class="weekday-label ${i >= 5 ? "weekend" : ""}">${w}</div>`)
            .join("")}
        </div>
        <div class="calendar-grid" style="gap:6px">${gridHtml}</div>
      </section>

      <section class="card" style="display:flex;flex-direction:column;gap:12px">
        <div class="stepper-row">
          <span style="font-size:14px;font-weight:700">每天工时：<span class="c-blue mono-num">${ui.batchHours.toFixed(1)}</span> 小时</span>
          <div class="stepper-ctrl">
            <button id="btn-bh-minus" type="button">−</button>
            <button id="btn-bh-plus" type="button">+</button>
          </div>
        </div>

        <div class="shift-scroll" style="padding:0">
          ${[1, 1.5, 2, 2.5, 3, 4, 8]
            .map((h) => `<button class="btn-secondary mono-num" data-bh="${h}" type="button">${C.formatHours(h * 60)}h</button>`)
            .join("")}
        </div>

        <div class="field-group">
          <label class="field-label" for="sel-bshift">班次标记</label>
          <select id="sel-bshift" class="ios-select">
            ${C.SHIFT_TAGS.map((t) => `<option value="${t.id}" ${ui.batchShiftTag === t.id ? "selected" : ""}>${t.label}</option>`).join("")}
          </select>
        </div>

        <div class="field-group">
          <label class="field-label" for="sel-brate">倍率类型</label>
          <select id="sel-brate" class="ios-select">
            <option value="0" ${ui.batchRateMode === 0 ? "selected" : ""}>自动按星期/节假日判断（推荐）</option>
            <option value="1" ${ui.batchRateMode === 1 ? "selected" : ""}>统一工作日</option>
            <option value="2" ${ui.batchRateMode === 2 ? "selected" : ""}>统一周末</option>
            <option value="3" ${ui.batchRateMode === 3 ? "selected" : ""}>统一节假日</option>
          </select>
        </div>

        <div class="field-group">
          <label class="field-label" for="inp-bnote">统一备注（留空保留原备注）</label>
          <input id="inp-bnote" class="ios-input" type="text" placeholder="如：旺季冲刺" value="${escapeHtml(ui.batchNote)}" />
        </div>

        <button id="btn-apply-batch" class="btn-primary full" type="button" ${ui.batchSelectedKeys.size === 0 ? "disabled" : ""}>
          确认批量写入（${ui.batchSelectedKeys.size} 天）
        </button>
      </section>
    `;

    container.querySelectorAll("[data-batchmode]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.batchSubMode = btn.dataset.batchmode;
        if (ui.batchSubMode === "smartImport" && !ui.importYearMonth) {
          ui.importYearMonth = `${ui.anchorYear}-${String(ui.anchorMonth).padStart(2, "0")}`;
        }
        render();
      });
    });

    document.getElementById("btn-pick-weekdays")?.addEventListener("click", () => {
      ui.batchSelectedKeys = new Set(
        grid.filter(Boolean).map(C.dateKeyFromDate).filter((k) => C.defaultRateTypeForKey(k) === "weekday")
      );
      render();
    });
    document.getElementById("btn-pick-weekends")?.addEventListener("click", () => {
      ui.batchSelectedKeys = new Set(
        grid.filter(Boolean).map(C.dateKeyFromDate).filter((k) => C.defaultRateTypeForKey(k) === "weekend")
      );
      render();
    });
    document.getElementById("btn-pick-clear")?.addEventListener("click", () => {
      ui.batchSelectedKeys.clear();
      render();
    });
    container.querySelectorAll("[data-bdate]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const k = btn.dataset.bdate;
        if (ui.batchSelectedKeys.has(k)) ui.batchSelectedKeys.delete(k);
        else ui.batchSelectedKeys.add(k);
        render();
      });
    });
    document.getElementById("btn-bh-minus")?.addEventListener("click", () => {
      ui.batchHours = Math.max(0, Math.round((ui.batchHours - 0.5) * 10) / 10);
      render();
    });
    document.getElementById("btn-bh-plus")?.addEventListener("click", () => {
      ui.batchHours = Math.min(24, Math.round((ui.batchHours + 0.5) * 10) / 10);
      render();
    });
    container.querySelectorAll("[data-bh]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.batchHours = Number(btn.dataset.bh);
        render();
      });
    });
    document.getElementById("sel-bshift")?.addEventListener("change", (e) => {
      ui.batchShiftTag = e.target.value;
    });
    document.getElementById("sel-brate")?.addEventListener("change", (e) => {
      ui.batchRateMode = Number(e.target.value);
    });
    document.getElementById("inp-bnote")?.addEventListener("input", (e) => {
      ui.batchNote = e.target.value;
    });

    document.getElementById("btn-apply-batch")?.addEventListener("click", () => {
      const keys = Array.from(ui.batchSelectedKeys).sort();
      if (!keys.length) return;
      const overrideMap = { 1: "weekday", 2: "weekend", 3: "holiday" };
      const overrideRate = overrideMap[ui.batchRateMode] || null;
      const mins = Math.max(0, Math.round(ui.batchHours * 60));
      const trimmedNote = ui.batchNote.trim();
      const nowISO = new Date().toISOString();

      for (const k of keys) {
        const cur = snapshot.entries[k] || C.createEntry(k, { rateType: C.defaultRateTypeForKey(k) });
        if (cur.shiftTag === "compOffUsed" && ui.batchShiftTag !== "compOffUsed" && cur.compOffUsedIsAutoFilled) {
          cur.compOffUsedMinutes = 0;
          cur.compOffUsedIsAutoFilled = false;
        }
        cur.overtimeMinutes = mins;
        cur.shiftTag = ui.batchShiftTag;
        cur.rateType = overrideRate || C.defaultRateTypeForKey(k);
        if (trimmedNote) cur.note = trimmedNote;
        cur.updatedAt = nowISO;
        if (C.isEffectivelyEmpty(cur)) {
          delete snapshot.entries[k];
          snapshot.deletedEntryDates[k] = nowISO;
        } else {
          snapshot.entries[k] = cur;
          delete snapshot.deletedEntryDates[k];
        }
      }
      persistSnapshot(true);
      ui.batchSelectedKeys.clear();
      ui.tab = "calendar";
      showToast(`已批量更新 ${keys.length} 天记录`);
      render();
    });
  }

  function renderSmartImportView(container, modeSwitcherHtml) {
    const items = ui.importParsedItems;
    const selectedItems = items.filter((it) => ui.importSelectedKeys.has(it.dateKey));
    const totalOtMin = selectedItems.reduce((acc, it) => acc + (it.overtimeMinutes || 0), 0);
    const totalCompMin = selectedItems.reduce((acc, it) => acc + (it.compOffUsedMinutes || 0), 0);
    const conflictCount = selectedItems.filter(
      (it) => snapshot.entries[it.dateKey] && !C.isEffectivelyEmpty(snapshot.entries[it.dateKey])
    ).length;
    const canCloudSync = syncConfig.enabled && isSyncConfigured();

    const previewHtml = items.length
      ? `
      <section class="card" style="display:flex;flex-direction:column;gap:10px">
        <div class="import-summary-bar">
          <span>已选 ${selectedItems.length} / ${items.length} 天 · 加班 ${C.formatHours(totalOtMin)}h${totalCompMin > 0 ? ` · 调休 ${C.formatHours(totalCompMin)}h` : ""}</span>
          <button id="btn-import-toggle-all" type="button" style="color:var(--blue);font-size:12px;font-weight:700">${selectedItems.length === items.length ? "全不选" : "全选"}</button>
        </div>
        ${ui.importIgnoredCount > 0 ? `<div style="font-size:11.5px;color:var(--text-secondary)">已自动跳过 ${ui.importIgnoredCount} 行表头或非记录文本</div>` : ""}
        <div class="import-preview-list">
          ${items
            .map((it) => {
              const checked = ui.importSelectedKeys.has(it.dateKey);
              const dt = C.parseDateKey(it.dateKey) || new Date();
              const wd = C.weekdayChineseLabel(dt);
              const exists = snapshot.entries[it.dateKey] && !C.isEffectivelyEmpty(snapshot.entries[it.dateKey]);
              const rateShort = C.RATE_TYPES[it.rateType]?.shortLabel || "平时";
              const subParts = [];
              if (it.startTime && it.endTime) subParts.push(`${it.startTime}-${it.endTime}${it.crossesMidnight ? "(跨夜)" : ""}`);
              if (it.shiftTag !== "normal") subParts.push(C.SHIFT_TAG_MAP[it.shiftTag]?.label || "");
              if (it.note) subParts.push(it.note);
              return `<label class="import-preview-row">
                <input type="checkbox" data-impkey="${it.dateKey}" ${checked ? "checked" : ""} />
                <div class="import-preview-main">
                  <div class="import-preview-top">
                    <span class="mono-num">${it.dateKey} ${wd} <span style="font-size:11px;font-weight:600;color:var(--text-secondary)">${rateShort}</span> ${exists ? `<span class="conflict-tag">已有记录</span>` : ""}</span>
                    <span class="mono-num">
                      ${it.overtimeMinutes > 0 ? `<span class="c-blue">+${C.formatHours(it.overtimeMinutes)}h</span>` : ""}
                      ${it.compOffUsedMinutes > 0 ? `<span class="c-purple"> 调休-${C.formatHours(it.compOffUsedMinutes)}h</span>` : ""}
                    </span>
                  </div>
                  ${subParts.length ? `<div class="import-preview-sub">${escapeHtml(subParts.join(" · "))}</div>` : ""}
                </div>
              </label>`;
            })
            .join("")}
        </div>

        <div class="field-group">
          <label class="field-label" for="sel-imp-conflict">遇到已有记录的日期怎么处理？${conflictCount > 0 ? `（当前有 ${conflictCount} 天重叠）` : ""}</label>
          <select id="sel-imp-conflict" class="ios-select">
            <option value="skipExisting" ${ui.importConflictMode === "skipExisting" ? "selected" : ""}>仅补空白日期（不覆盖已有记录，最安全）</option>
            <option value="overwrite" ${ui.importConflictMode === "overwrite" ? "selected" : ""}>覆盖同日记录（以本次导入为准）</option>
            <option value="accumulate" ${ui.importConflictMode === "accumulate" ? "selected" : ""}>累加到同日工时</option>
          </select>
        </div>

        <button id="btn-confirm-smart-import" class="btn-primary full" type="button" ${selectedItems.length === 0 ? "disabled" : ""}>
          ${canCloudSync ? `一键导入并云同步（${selectedItems.length} 天）` : `一键导入入账（${selectedItems.length} 天）`}
        </button>
      </section>`
      : "";

    container.innerHTML = `
      ${modeSwitcherHtml}

      <section class="card" style="display:flex;flex-direction:column;gap:11px">
        <div class="stat-header" style="margin-bottom:0">
          <div>
            <div class="stat-title">Excel 表格 / 文本一键识别</div>
            <div class="stat-sub">纯本地离线解析 · 支持 .xlsx / .csv / 直接粘贴文字</div>
          </div>
        </div>

        <div class="field-group">
          <label class="field-label" for="inp-imp-ym">缺省年月（如只写「3号 2.5h」时自动归属到该月）</label>
          <input id="inp-imp-ym" class="ios-input" type="month" value="${escapeHtml(ui.importYearMonth)}" />
        </div>

        <div class="import-drop-row">
          <button id="btn-pick-excel" class="btn-primary" style="flex:1" type="button">📄 上传 Excel / CSV</button>
          <button id="btn-fill-sample" class="btn-secondary" type="button">✨ 填入示例</button>
          <button id="btn-clear-import" class="btn-secondary" type="button">清空</button>
        </div>
        ${ui.importFileName ? `<div style="font-size:12px;color:var(--green);font-weight:600">已读取文件：${escapeHtml(ui.importFileName)}</div>` : ""}

        <div class="field-group">
          <label class="field-label" for="txt-smart-import">或直接粘贴一段加班文字 / Excel 复制内容</label>
          <textarea id="txt-smart-import" class="ios-textarea" placeholder="支持多种写法，例如：&#10;12月2日 2.5h&#10;5号 加班3小时 项目发版&#10;8号 19:00-22:30&#10;10号 调休4h，12号 2h、15号 3.5h">${escapeHtml(ui.importRawText)}</textarea>
        </div>

        <button id="btn-parse-text" class="btn-primary full" type="button">🔍 智能识别预览</button>
      </section>

      ${previewHtml}
    `;

    container.querySelectorAll("[data-batchmode]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ui.batchSubMode = btn.dataset.batchmode;
        render();
      });
    });

    document.getElementById("inp-imp-ym")?.addEventListener("change", (e) => {
      ui.importYearMonth = e.target.value || `${ui.anchorYear}-${String(ui.anchorMonth).padStart(2, "0")}`;
    });

    document.getElementById("btn-pick-excel")?.addEventListener("click", () => {
      document.getElementById("smart-import-file")?.click();
    });

    document.getElementById("btn-fill-sample")?.addEventListener("click", () => {
      const { defaultMonth } = getImportYearMonthParts();
      ui.importFileName = "";
      ui.importRawText = `${defaultMonth}月2日 2.5h 项目联调\n5号 加班3小时\n8号 19:00-22:30 夜班\n10号 调休4h\n12号 2h、15号 3.5h 版本上线`;
      const res = Importer.parseFreeText(ui.importRawText, getImportYearMonthParts());
      applyParsedImportResult(res, "示例文本");
    });

    document.getElementById("btn-clear-import")?.addEventListener("click", () => {
      ui.importRawText = "";
      ui.importFileName = "";
      ui.importParsedItems = [];
      ui.importSelectedKeys.clear();
      ui.importIgnoredCount = 0;
      render();
    });

    document.getElementById("txt-smart-import")?.addEventListener("input", (e) => {
      ui.importRawText = e.target.value;
    });

    document.getElementById("btn-parse-text")?.addEventListener("click", () => {
      const raw = (document.getElementById("txt-smart-import")?.value || "").trim();
      ui.importRawText = raw;
      if (!raw) {
        showToast("请先粘贴文字记录，或点上方按钮上传 Excel / CSV", true);
        return;
      }
      const res = Importer.parseFreeText(raw, getImportYearMonthParts());
      applyParsedImportResult(res, "粘贴文本");
    });

    document.getElementById("btn-import-toggle-all")?.addEventListener("click", () => {
      if (selectedItems.length === items.length) {
        ui.importSelectedKeys.clear();
      } else {
        ui.importSelectedKeys = new Set(items.map((it) => it.dateKey));
      }
      render();
    });

    container.querySelectorAll("input[data-impkey]").forEach((cb) => {
      cb.addEventListener("change", (e) => {
        const k = e.target.dataset.impkey;
        if (e.target.checked) ui.importSelectedKeys.add(k);
        else ui.importSelectedKeys.delete(k);
        render();
      });
    });

    document.getElementById("sel-imp-conflict")?.addEventListener("change", (e) => {
      ui.importConflictMode = e.target.value;
    });

    document.getElementById("btn-confirm-smart-import")?.addEventListener("click", async () => {
      const chosen = ui.importParsedItems.filter((it) => ui.importSelectedKeys.has(it.dateKey));
      if (!chosen.length) return;
      const res = Importer.applyImportedItems(snapshot, chosen, ui.importConflictMode);
      persistSnapshot(true);

      // Jump calendar to the latest imported month so user sees imported entries immediately
      const lastKey = chosen[chosen.length - 1].dateKey;
      const lastDt = C.parseDateKey(lastKey);
      if (lastDt) {
        const a = C.anchorYearMonth(lastDt, snapshot.settings.cycleStartDay);
        ui.anchorYear = a.year;
        ui.anchorMonth = a.month;
        ui.selectedDateKey = lastKey;
      }

      ui.importParsedItems = [];
      ui.importSelectedKeys.clear();
      ui.importIgnoredCount = 0;
      ui.importFileName = "";
      ui.tab = "calendar";

      const parts = [];
      if (res.addedCount > 0) parts.push(`新增 ${res.addedCount} 天`);
      if (res.updatedCount > 0) parts.push(`更新 ${res.updatedCount} 天`);
      if (res.skippedCount > 0) parts.push(`跳过已有 ${res.skippedCount} 天`);
      showToast(parts.length ? `导入完成：${parts.join("，")}` : "未产生新变更");
      render();

      if (canCloudSync && (res.addedCount > 0 || res.updatedCount > 0)) {
        await runCloudSync(false);
      }
    });
  }

  // -------------------- TAB 4: SETTINGS --------------------
  function getSettingsDraft() {
    if (!ui.settingsDraft) {
      ui.settingsDraft = {
        ...snapshot.settings,
        quickHourPresets: [...snapshot.settings.quickHourPresets]
      };
    }
    return ui.settingsDraft;
  }

  function syncDraftFromDOM(overrideMode) {
    const d = getSettingsDraft();
    if (overrideMode) d.mode = overrideMode;
    const readNum = (id, fallback) => {
      const el = document.getElementById(id);
      if (!el) return fallback;
      const v = parseFloat(el.value);
      return Number.isFinite(v) ? v : fallback;
    };
    const readBool = (id, fallback) => {
      const el = document.getElementById(id);
      return el ? el.checked : fallback;
    };
    d.baseSalary = readNum("set-base", d.baseSalary);
    d.useCustomHourlyRate = readBool("set-custom-hr-toggle", d.useCustomHourlyRate);
    d.customHourlyRate = readNum("set-custom-hr", d.customHourlyRate);
    d.hourlyModeUsesMultipliers = readBool("set-hourly-mult", d.hourlyModeUsesMultipliers);
    d.weekdayMultiplier = readNum("set-mult-wd", d.weekdayMultiplier);
    d.weekendMultiplier = readNum("set-mult-we", d.weekendMultiplier);
    d.holidayMultiplier = readNum("set-mult-hl", d.holidayMultiplier);
    d.fixedMonthlyAllowance = readNum("set-fix-allow", d.fixedMonthlyAllowance);
    d.fixedMonthlyDeduction = readNum("set-fix-deduct", d.fixedMonthlyDeduction);
    d.monthlyPaidOvertimeCapHours = readNum("set-paid-cap", d.monthlyPaidOvertimeCapHours);
    const cutoffEl = document.getElementById("set-cutoff-time");
    if (cutoffEl) {
      d.dailyPaidCutoffTime = C.normalizedCutoffTime(cutoffEl.value);
    }
    d.dailyWeekdayPaidCapHours = readNum("set-daily-wd-cap", d.dailyWeekdayPaidCapHours);
    d.cycleStartDay = readNum("set-cycle-start", d.cycleStartDay);
    d.hoursPerWorkday = readNum("set-workday-h", d.hoursPerWorkday);
    d.monthlyHealthLimitHours = readNum("set-health-h", d.monthlyHealthLimitHours);
    d.showMoneyOnCalendar = readBool("set-show-money", d.showMoneyOnCalendar);
    d.showShiftBadgeOnCalendar = readBool("set-show-badge", d.showShiftBadgeOnCalendar);
    const presetsEl = document.getElementById("set-presets");
    if (presetsEl) {
      const parsed = presetsEl.value
        .split(",")
        .map((v) => parseFloat(v.trim()))
        .filter((v) => Number.isFinite(v) && v > 0 && v <= 24);
      if (parsed.length > 0) d.quickHourPresets = parsed.slice(0, 8);
    }
    return d;
  }

  function renderSettingsTab(container) {
    const s = getSettingsDraft();
    const presetsStr = s.quickHourPresets.map((h) => C.formatHours(Math.round(h * 60))).join(",");
    const cycleDayOptions = Array.from({ length: 28 }, (_, i) => i + 1)
      .map((d) => `<option value="${d}" ${s.cycleStartDay === d ? "selected" : ""}>${d === 1 ? "每月 1 日（自然月）" : `每月 ${d} 日起算`}</option>`)
      .join("");

    const salarySection =
      s.mode !== "compOff"
        ? `
        <div class="settings-group-title">薪资与倍率</div>
        <div class="settings-card">
          ${
            s.mode === "standard"
              ? `<div class="settings-row">
                  <span>月底薪（元）</span>
                  <input id="set-base" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.baseSalary}" />
                </div>
                <div class="settings-row">
                  <span>手动指定基础时薪</span>
                  <label class="ios-switch"><input id="set-custom-hr-toggle" type="checkbox" ${s.useCustomHourlyRate ? "checked" : ""} /><span class="ios-slider"></span></label>
                </div>
                ${
                  s.useCustomHourlyRate
                    ? `<div class="settings-row">
                        <span>自定义时薪（元/h）</span>
                        <input id="set-custom-hr" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.customHourlyRate}" />
                      </div>`
                    : `<div class="settings-row">
                        <span style="color:var(--text-secondary)">自动换算时薪</span>
                        <span class="c-blue mono-num" style="font-weight:700">${moneyText(C.effectiveHourlyRate(s))}/h</span>
                      </div>`
                }`
              : `<div class="settings-row">
                  <span>小时单价（元/h）</span>
                  <input id="set-custom-hr" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.customHourlyRate}" />
                </div>
                <div class="settings-row">
                  <span>叠加平时/周末/节假日倍率</span>
                  <label class="ios-switch"><input id="set-hourly-mult" type="checkbox" ${s.hourlyModeUsesMultipliers ? "checked" : ""} /><span class="ios-slider"></span></label>
                </div>`
          }
          ${
            s.mode === "standard" || s.hourlyModeUsesMultipliers
              ? `<div class="settings-row">
                  <span>平时倍率</span>
                  <input id="set-mult-wd" class="settings-inline-input mono-num" type="number" step="0.1" inputmode="decimal" value="${s.weekdayMultiplier}" />
                </div>
                <div class="settings-row">
                  <span>周末倍率</span>
                  <input id="set-mult-we" class="settings-inline-input mono-num" type="number" step="0.1" inputmode="decimal" value="${s.weekendMultiplier}" />
                </div>
                <div class="settings-row">
                  <span>法定节假日倍率</span>
                  <input id="set-mult-hl" class="settings-inline-input mono-num" type="number" step="0.1" inputmode="decimal" value="${s.holidayMultiplier}" />
                </div>`
              : ""
          }
          <div class="settings-row">
            <span>月固定津贴（元）</span>
            <input id="set-fix-allow" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.fixedMonthlyAllowance}" />
          </div>
          <div class="settings-row">
            <span>月固定扣款（元）</span>
            <input id="set-fix-deduct" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.fixedMonthlyDeduction}" />
          </div>
        </div>

        <div class="settings-group-title">计薪上限与超额转调休</div>
        <div class="settings-card">
          <div class="settings-row stacked">
            <div style="font-size:12px;color:var(--text-secondary)">月度计薪加班上限</div>
            <div class="segmented">
              ${[
                { val: 0, label: "无上限" },
                { val: 36, label: "36h" },
                { val: 60, label: "60h" }
              ]
                .map((opt) => {
                  const active = Math.abs((s.monthlyPaidOvertimeCapHours || 0) - opt.val) < 0.01;
                  return `<button class="seg-btn ${active ? "active" : ""}" data-cap-preset="${opt.val}" type="button">${opt.label}</button>`;
                })
                .join("")}
            </div>
          </div>
          <div class="settings-row">
            <span>月度自定义上限（小时，0=不限）</span>
            <input id="set-paid-cap" class="settings-inline-input mono-num" type="number" step="1" min="0" max="300" inputmode="decimal" value="${s.monthlyPaidOvertimeCapHours || 0}" />
          </div>
          <div class="settings-row stacked">
            <div style="font-size:12px;color:var(--text-secondary)">每日最晚计薪时间（起止时间/打卡超过此时刻自动转调休）</div>
            <div class="segmented">
              ${[
                { val: "", label: "不限" },
                { val: "21:30", label: "21:30 截断" },
                { val: "22:00", label: "22:00" }
              ]
                .map((opt) => {
                  const cur = C.normalizedCutoffTime(s.dailyPaidCutoffTime) || "";
                  const active = cur === opt.val;
                  return `<button class="seg-btn ${active ? "active" : ""}" data-cutoff-preset="${opt.val}" type="button">${opt.label}</button>`;
                })
                .join("")}
            </div>
          </div>
          <div class="settings-row">
            <span>每日最晚计薪时刻（留空=不限）</span>
            <input id="set-cutoff-time" class="settings-inline-input mono-num" type="text" placeholder="21:30" value="${escapeHtml(s.dailyPaidCutoffTime || "")}" />
          </div>
          <div class="settings-row stacked">
            <div style="font-size:12px;color:var(--text-secondary)">平时单日计薪上限（快捷点小时数时生效）</div>
            <div class="segmented">
              ${[
                { val: 0, label: "不限" },
                { val: 3, label: "3h (18:30~21:30)" },
                { val: 3.5, label: "3.5h" }
              ]
                .map((opt) => {
                  const active = Math.abs((s.dailyWeekdayPaidCapHours || 0) - opt.val) < 0.01;
                  return `<button class="seg-btn ${active ? "active" : ""}" data-dailycap-preset="${opt.val}" type="button">${opt.label}</button>`;
                })
                .join("")}
            </div>
          </div>
          <div class="settings-row">
            <span>平时单日上限（小时，0=不限）</span>
            <input id="set-daily-wd-cap" class="settings-inline-input mono-num" type="number" step="0.5" min="0" max="24" inputmode="decimal" value="${s.dailyWeekdayPaidCapHours || 0}" />
          </div>
        </div>
        <div class="settings-group-footer">所有日期（含周末/节假日）起止时间或打卡超过最晚时间均自动转调休；平时快捷选按单日上限封顶，转调部分不占月度上限。法定节假日(3x)截止时间内的部分必算加班费。</div>`
        : "";

    const syncStatusText = ui.lastSyncError
      ? `<span class="c-red">${escapeHtml(ui.lastSyncError)}</span>`
      : syncConfig.lastSyncedAt
      ? `已连接 ${escapeHtml(syncConfig.owner)}/${escapeHtml(syncConfig.repo)} · 上次同步：${new Date(syncConfig.lastSyncedAt).toLocaleString()}`
      : "默认纯本地运行，无需注册账号；仅当你想在多台自己设备间同步时，可填你自己的私有 GitHub 仓库。";

    container.innerHTML = `
      <div class="privacy-badge-card">
        <strong>🔒 纯本地隐私保护 · 永不掉签</strong>
        所有底薪、加班和调休记录仅保存在你这台 iPhone 本地，不上传任何服务器，同事之间数据完全隔离、互不可见。
      </div>

      <div class="settings-group-title">专属开屏海报与工位防窥</div>
      <div class="settings-card">
        <div class="settings-row">
          <span>办公室防窥（隐藏全部金额）</span>
          <label class="ios-switch"><input id="set-privacy-mask" type="checkbox" ${prefs.privacyMask ? "checked" : ""} /><span class="ios-slider"></span></label>
        </div>
        <div class="settings-row">
          <span>启动显示暖心开屏海报</span>
          <label class="ios-switch"><input id="set-poster-toggle" type="checkbox" ${prefs.showLaunchPoster ? "checked" : ""} /><span class="ios-slider"></span></label>
        </div>
        <div class="settings-row">
          <span>开屏昵称</span>
          <input id="set-poster-name" class="settings-inline-input wide" type="text" maxlength="12" placeholder="留空显示「今天也辛苦了」" value="${escapeHtml(prefs.launchPosterName)}" />
        </div>
        <button id="btn-preview-poster" class="settings-action-row" type="button">
          <span>✨ 立即预览开屏海报</span>
          <span style="color:var(--text-tertiary)">›</span>
        </button>
      </div>

      <div class="settings-group-title">记账与算薪模式</div>
      <div class="settings-card">
        <div class="settings-row stacked">
          <div class="segmented">
            ${["standard", "hourly", "compOff"]
              .map((m) => `<button class="seg-btn ${s.mode === m ? "active" : ""}" data-setmode="${m}" type="button">${C.ACCOUNTING_MODES[m].shortTitle}</button>`)
              .join("")}
          </div>
          <div style="font-size:12px;color:var(--text-secondary)">${C.ACCOUNTING_MODES[s.mode].summary}</div>
        </div>
      </div>

      ${salarySection}

      <div class="settings-group-title">考勤周期与显示偏好</div>
      <div class="settings-card">
        <div class="settings-row">
          <span>考勤起始日</span>
          <select id="set-cycle-start" class="ios-select" style="width:auto;min-width:155px">${cycleDayOptions}</select>
        </div>
        <div class="settings-row">
          <span>每日标准工时（小时）</span>
          <input id="set-workday-h" class="settings-inline-input mono-num" type="number" step="0.5" inputmode="decimal" value="${s.hoursPerWorkday}" />
        </div>
        <div class="settings-row">
          <span>月度健康上限（小时）</span>
          <input id="set-health-h" class="settings-inline-input mono-num" type="number" inputmode="decimal" value="${s.monthlyHealthLimitHours}" />
        </div>
        <div class="settings-row">
          <span>日历格显示预估金额</span>
          <label class="ios-switch"><input id="set-show-money" type="checkbox" ${s.showMoneyOnCalendar ? "checked" : ""} /><span class="ios-slider"></span></label>
        </div>
        <div class="settings-row">
          <span>日历格显示班次角标</span>
          <label class="ios-switch"><input id="set-show-badge" type="checkbox" ${s.showShiftBadgeOnCalendar ? "checked" : ""} /><span class="ios-slider"></span></label>
        </div>
        <div class="settings-row stacked">
          <label class="field-label" for="set-presets">快捷小时按钮（英文逗号分隔）</label>
          <input id="set-presets" class="ios-input" type="text" value="${escapeHtml(presetsStr)}" />
        </div>
      </div>

      <button id="btn-save-settings" class="btn-primary full" type="button">保存算薪与周期设置</button>

      <div class="settings-group-title">数据导出与安全备份（兼容 Mac 版）</div>
      <div class="settings-card">
        <button id="btn-goto-smart-import" class="settings-action-row" type="button">
          <span>✨ 智能导入 Excel / 粘贴文本入账</span>
          <span style="color:var(--text-tertiary)">›</span>
        </button>
        <button id="btn-export-csv" class="settings-action-row" type="button">
          <span>📊 导出本周期 CSV 对账单</span>
          <span style="color:var(--text-tertiary)">›</span>
        </button>
        <button id="btn-export-json" class="settings-action-row" type="button">
          <span>💾 导出全量 JSON 备份</span>
          <span style="color:var(--text-tertiary)">›</span>
        </button>
        <button id="btn-import-json" class="settings-action-row" type="button">
          <span>📥 导入 JSON 备份（安全合并）</span>
          <span style="color:var(--text-tertiary)">›</span>
        </button>
      </div>
      <div class="settings-group-footer">建议每月导出一次 JSON 备份留底；导入备份时不会覆盖本地更新的同日记录。</div>

      <div class="settings-group-title">可选：个人私有 GitHub 云同步（默认关闭）</div>
      <div class="settings-card">
        <div class="settings-row">
          <span>启用个人私有仓库同步</span>
          <label class="ios-switch"><input id="set-sync-enable" type="checkbox" ${syncConfig.enabled ? "checked" : ""} /><span class="ios-slider"></span></label>
        </div>
        ${
          syncConfig.enabled
            ? `<div class="settings-row stacked">
                <input id="sync-owner" class="ios-input" type="text" autocomplete="off" autocapitalize="off" placeholder="你的 GitHub 用户名（如 your-github-id）" value="${escapeHtml(syncConfig.owner)}" />
                <input id="sync-repo" class="ios-input" type="text" autocomplete="off" autocapitalize="off" placeholder="私有仓库名（如 Over_Time_Calculator_Data）" value="${escapeHtml(syncConfig.repo)}" />
                <input id="sync-token" class="ios-input" type="password" autocomplete="off" autocapitalize="off" placeholder="你的 GitHub 专用 Token" value="${escapeHtml(syncConfig.token)}" />
                <div style="display:flex;gap:8px">
                  <button id="btn-sync-save-now" class="btn-primary" style="flex:1" type="button" ${ui.isSyncing ? "disabled" : ""}>${ui.isSyncing ? "同步中..." : "保存并双向同步"}</button>
                  <button id="btn-sync-paste" class="btn-secondary" type="button">粘贴配对链接</button>
                </div>
              </div>`
            : ""
        }
      </div>
      <div class="settings-group-footer">${syncStatusText}</div>
    `;

    // Instant preference toggles
    document.getElementById("set-privacy-mask")?.addEventListener("change", (e) => {
      prefs.privacyMask = e.target.checked;
      persistPrefs();
      showToast(prefs.privacyMask ? "已开启防窥模式（全部金额已隐藏）" : "已恢复显示金额");
      render();
    });
    document.getElementById("set-poster-toggle")?.addEventListener("change", (e) => {
      prefs.showLaunchPoster = e.target.checked;
      persistPrefs();
    });
    document.getElementById("set-poster-name")?.addEventListener("change", (e) => {
      prefs.launchPosterName = e.target.value.trim();
      persistPrefs();
      showToast(prefs.launchPosterName ? `开屏将显示「${prefs.launchPosterName}，辛苦了」` : "开屏将显示「今天也辛苦了」");
    });
    document.getElementById("btn-preview-poster")?.addEventListener("click", () => {
      const inp = document.getElementById("set-poster-name");
      if (inp) {
        prefs.launchPosterName = inp.value.trim();
        persistPrefs();
      }
      showLaunchPoster(true);
    });

    // Mode switcher (updates draft only; never prematurely locks past cycle rates)
    container.querySelectorAll("[data-setmode]").forEach((btn) => {
      btn.addEventListener("click", () => {
        syncDraftFromDOM(btn.dataset.setmode);
        render();
      });
    });

    container.querySelectorAll("[data-cap-preset]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const d = syncDraftFromDOM();
        d.monthlyPaidOvertimeCapHours = Number(btn.dataset.capPreset) || 0;
        render();
      });
    });

    container.querySelectorAll("[data-cutoff-preset]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const d = syncDraftFromDOM();
        const val = btn.dataset.cutoffPreset || "";
        d.dailyPaidCutoffTime = C.normalizedCutoffTime(val);
        if (val === "21:30" && (!d.dailyWeekdayPaidCapHours || d.dailyWeekdayPaidCapHours <= 0)) {
          d.dailyWeekdayPaidCapHours = 3.0;
        }
        render();
      });
    });

    container.querySelectorAll("[data-dailycap-preset]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const d = syncDraftFromDOM();
        d.dailyWeekdayPaidCapHours = Number(btn.dataset.dailycapPreset) || 0;
        render();
      });
    });

    document.getElementById("set-custom-hr-toggle")?.addEventListener("change", () => {
      syncDraftFromDOM();
      render();
    });
    document.getElementById("set-hourly-mult")?.addEventListener("change", () => {
      syncDraftFromDOM();
      render();
    });

    document.getElementById("btn-save-settings")?.addEventListener("click", () => {
      const nickEl = document.getElementById("set-poster-name");
      if (nickEl) {
        prefs.launchPosterName = nickEl.value.trim();
        persistPrefs();
      }
      applySettingsFromForm();
      render();
    });

    document.getElementById("btn-goto-smart-import")?.addEventListener("click", () => {
      ui.batchSubMode = "smartImport";
      ui.importYearMonth = `${ui.anchorYear}-${String(ui.anchorMonth).padStart(2, "0")}`;
      ui.tab = "batch";
      render();
      window.scrollTo({ top: 0, behavior: "instant" });
    });
    document.getElementById("btn-export-csv")?.addEventListener("click", exportCurrentCSV);
    document.getElementById("btn-export-json")?.addEventListener("click", exportBackupJSON);
    document.getElementById("btn-import-json")?.addEventListener("click", () => {
      document.getElementById("json-import-input").click();
    });

    document.getElementById("set-sync-enable")?.addEventListener("change", (e) => {
      syncConfig.enabled = e.target.checked;
      persistSyncConfig();
      render();
    });

    document.getElementById("btn-sync-save-now")?.addEventListener("click", () => {
      syncConfig.owner = (document.getElementById("sync-owner")?.value || "").trim();
      syncConfig.repo = (document.getElementById("sync-repo")?.value || "").trim() || "Over_Time_Calculator_Data";
      syncConfig.token = (document.getElementById("sync-token")?.value || "").trim();
      persistSyncConfig();
      runCloudSync(false);
    });

    document.getElementById("btn-sync-paste")?.addEventListener("click", async () => {
      try {
        const text = await navigator.clipboard.readText();
        const parsed = C.parsePairingURL(text);
        if (!parsed) {
          showToast("剪贴板不是有效的配对链接（overtimebar://pair?...）", true);
          return;
        }
        syncConfig = parsed;
        persistSyncConfig();
        runCloudSync(false);
      } catch {
        const manual = window.prompt("请粘贴 Mac 版复制的配对链接（overtimebar://pair?...）：");
        if (!manual) return;
        const parsed = C.parsePairingURL(manual);
        if (!parsed) {
          showToast("无效的配对链接", true);
          return;
        }
        syncConfig = parsed;
        persistSyncConfig();
        runCloudSync(false);
      }
    });
  }

  function applySettingsFromForm() {
    const oldSettings = { ...snapshot.settings };
    const draft = syncDraftFromDOM();
    const normalized = C.normalizeSettings(draft);
    const now = new Date();
    if (!C.hasSameRateParameters(oldSettings, normalized)) {
      snapshot.cycleRateSnapshots = C.freezePastRecordedCycles(snapshot, oldSettings, now);
    }
    snapshot.settings = normalized;
    snapshot.settingsUpdatedAt = now.toISOString();
    ui.settingsDraft = null;
    persistSnapshot(true);

    if (oldSettings.cycleStartDay !== normalized.cycleStartDay) {
      const a = C.anchorYearMonth(now, normalized.cycleStartDay);
      ui.anchorYear = a.year;
      ui.anchorMonth = a.month;
    }

    showToast("设置已保存生效");
  }

  function render() {
    renderTopNav();
    const container = document.getElementById("main-content");
    if (!container) return;
    if (ui.tab === "calendar") renderCalendarTab(container);
    else if (ui.tab === "stats") renderStatsTab(container);
    else if (ui.tab === "batch") renderBatchTab(container);
    else if (ui.tab === "settings") renderSettingsTab(container);
    syncTimerTicker();
  }

  // ==================== Global Bindings & Boot ====================
  document.getElementById("btn-today")?.addEventListener("click", jumpToToday);
  document.getElementById("btn-privacy")?.addEventListener("click", () => {
    prefs.privacyMask = !prefs.privacyMask;
    persistPrefs();
    showToast(prefs.privacyMask ? "已隐藏金额（防窥模式）" : "已恢复显示金额");
    render();
  });
  document.getElementById("btn-sync-top")?.addEventListener("click", () => {
    if (syncConfig.enabled && isSyncConfigured()) {
      runCloudSync(false);
    } else {
      ui.tab = "settings";
      render();
      showToast("当前为纯本地私密模式，如需云同步可在设置底部配置");
    }
  });

  document.querySelectorAll(".tab-item").forEach((btn) => {
    btn.addEventListener("click", () => {
      if (ui.tab === "settings" && btn.dataset.tab !== "settings") {
        ui.settingsDraft = null;
      }
      ui.tab = btn.dataset.tab;
      render();
      window.scrollTo({ top: 0, behavior: "instant" });
    });
  });

  document.getElementById("json-import-input")?.addEventListener("change", async (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    try {
      const text = await file.text();
      const parsed = JSON.parse(text);
      const res = C.importBackupSnapshot(snapshot, parsed, true);
      snapshot = res.snapshot;
      persistSnapshot(true);
      showToast(`导入成功：新增 ${res.addedCount} 天，更新 ${res.updatedCount} 天`);
      render();
    } catch (err) {
      showToast(`导入失败：${err.message || "文件格式无效"}`, true);
    }
  });

  document.getElementById("smart-import-file")?.addEventListener("change", async (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    try {
      const buf = await file.arrayBuffer();
      const res = await Importer.parseUploadedFile(file.name, buf, getImportYearMonthParts());
      ui.importFileName = file.name;
      applyParsedImportResult(res, `文件「${file.name}」`);
    } catch (err) {
      showToast(err.message || "解析文件失败", true);
    }
  });

  if (window.matchMedia) {
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", syncThemeColorMeta);
  }

  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") {
      refreshCurrentDayIfNeeded();
      if (syncConfig.enabled && syncConfig.autoSync && isSyncConfigured()) {
        const last = syncConfig.lastSyncedAt ? Date.parse(syncConfig.lastSyncedAt) : 0;
        if (Date.now() - last > 15000) runCloudSync(true);
      }
    }
  });

  setInterval(refreshCurrentDayIfNeeded, 30000);

  // Register offline Service Worker
  if ("serviceWorker" in navigator) {
    window.addEventListener("load", () => {
      navigator.serviceWorker.register("./sw.js").catch(() => {});
    });
  }

  // Initial render & launch poster
  render();
  if (prefs.showLaunchPoster) {
    showLaunchPoster(false);
  } else {
    syncThemeColorMeta();
  }
})();
