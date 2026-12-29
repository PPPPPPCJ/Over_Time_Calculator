// ============================================================================
// 安心记加班 · iPhone 桌面小组件（Scriptable 版）
// 用法：
// 1. 在 iPhone App Store 免费安装「Scriptable」
// 2. 新建脚本，将本文件内容完整粘贴进去，修改下方 GITHUB_OWNER / GITHUB_REPO / GITHUB_TOKEN
// 3. 长按 iPhone 桌面 → 左上角「+」→ 搜索 Scriptable → 选择「小号」或「中号」小组件
// 4. 长按刚添加的小组件 → 编辑小组件 → Script 选择本脚本，即可与 Mac/iPhone 实时同步！
// ============================================================================

const CONFIG = {
  owner: "YOUR_GITHUB_USERNAME",       // 例如: "your-github-id"
  repo: "Over_Time_Calculator_Data",   // 你的私有数据仓库名
  branch: "main",
  filePath: "store.json",
  token: "PASTE_YOUR_GITHUB_TOKEN",    // 与 Mac/iPhone 同步用的同一枚专用 Token
};

const CACHE_FILE = "overtime_widget_cache.json";

function pad2(n) {
  return String(n).padStart(2, "0");
}

function dateKeyFromDate(d) {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

function daysInMonth(year, month) {
  return new Date(year, month, 0).getDate();
}

function computeCycleRange(now, cycleStartDay) {
  const startDay = Math.min(28, Math.max(1, cycleStartDay || 1));
  const y = now.getFullYear();
  const m = now.getMonth() + 1;
  const d = now.getDate();

  let anchorYear = y;
  let anchorMonth = m;
  if (startDay > 1 && d >= startDay) {
    if (m === 12) {
      anchorYear = y + 1;
      anchorMonth = 1;
    } else {
      anchorMonth = m + 1;
    }
  }

  if (startDay === 1) {
    const lastDay = daysInMonth(anchorYear, anchorMonth);
    return {
      anchorYear,
      anchorMonth,
      startKey: `${anchorYear}-${pad2(anchorMonth)}-01`,
      endKey: `${anchorYear}-${pad2(anchorMonth)}-${pad2(lastDay)}`,
    };
  }

  const prevMonth = anchorMonth === 1 ? 12 : anchorMonth - 1;
  const prevYear = anchorMonth === 1 ? anchorYear - 1 : anchorYear;
  const sDay = Math.min(startDay, daysInMonth(prevYear, prevMonth));
  const eDay = Math.min(startDay - 1, daysInMonth(anchorYear, anchorMonth));
  return {
    anchorYear,
    anchorMonth,
    startKey: `${prevYear}-${pad2(prevMonth)}-${pad2(sDay)}`,
    endKey: `${anchorYear}-${pad2(anchorMonth)}-${pad2(eDay)}`,
  };
}

function formatHours(minutes) {
  if (minutes % 60 === 0) return String(minutes / 60);
  if (minutes % 30 === 0) return (minutes / 60).toFixed(1);
  return (minutes / 60).toFixed(2);
}

function effectiveHourlyRate(s) {
  if (s.mode === "hourly") return s.customHourlyRate || 0;
  if (s.mode === "compOff") return 0;
  if (s.useCustomHourlyRate) return s.customHourlyRate || 0;
  const hpd = s.hoursPerWorkday || 8;
  return hpd > 0 ? (s.baseSalary || 0) / 21.75 / hpd : 0;
}

function multiplierFor(rateType, s) {
  if (rateType === "weekend") return s.weekendMultiplier ?? 2.0;
  if (rateType === "holiday") return s.holidayMultiplier ?? 3.0;
  return s.weekdayMultiplier ?? 1.5;
}

function summarize(snapshot, now) {
  const s = snapshot.settings || {};
  const entries = snapshot.entries || {};
  const cycle = computeCycleRange(now, s.cycleStartDay || 1);
  const hourly = effectiveHourlyRate(s);

  let totalMin = 0;
  let weekdayMin = 0;
  let weekendMin = 0;
  let holidayMin = 0;
  let overtimePay = 0;
  let dailyAllowance = 0;
  let dailyDeduction = 0;
  let allEarned = 0;
  let allUsed = 0;
  let recordedDays = 0;

  for (const key of Object.keys(entries)) {
    const e = entries[key];
    const mins = e.overtimeMinutes || 0;
    allEarned += mins;
    allUsed += e.compOffUsedMinutes || 0;

    if (key < cycle.startKey || key > cycle.endKey) continue;

    if (mins > 0) {
      recordedDays += 1;
      totalMin += mins;
      if (e.rateType === "weekend") weekendMin += mins;
      else if (e.rateType === "holiday") holidayMin += mins;
      else weekdayMin += mins;

      if (s.mode === "standard") {
        overtimePay += (mins / 60) * hourly * multiplierFor(e.rateType, s);
      } else if (s.mode === "hourly") {
        const mult = s.hourlyModeUsesMultipliers ? multiplierFor(e.rateType, s) : 1.0;
        overtimePay += (mins / 60) * hourly * mult;
      }
    }
    dailyAllowance += e.allowance || 0;
    dailyDeduction += e.deduction || 0;
  }

  let estimatedTotalPay = 0;
  if (s.mode === "standard") {
    estimatedTotalPay =
      (s.baseSalary || 0) +
      overtimePay +
      (s.fixedMonthlyAllowance || 0) +
      dailyAllowance -
      (s.fixedMonthlyDeduction || 0) -
      dailyDeduction;
  } else if (s.mode === "hourly") {
    estimatedTotalPay =
      overtimePay +
      (s.fixedMonthlyAllowance || 0) +
      dailyAllowance -
      (s.fixedMonthlyDeduction || 0) -
      dailyDeduction;
  }

  const limitHours = s.monthlyHealthLimitHours || 36;
  const ratio = limitHours > 0 ? totalMin / (limitHours * 60) : 0;

  return {
    cycle,
    mode: s.mode || "standard",
    hoursPerWorkday: s.hoursPerWorkday || 8,
    limitHours,
    totalMin,
    weekdayMin,
    weekendMin,
    holidayMin,
    recordedDays,
    overtimePay: Math.round(overtimePay),
    estimatedTotalPay: Math.round(estimatedTotalPay),
    remainingCompOffDays: (allEarned - allUsed) / ((s.hoursPerWorkday || 8) * 60),
    ratio,
    todayMin: (entries[dateKeyFromDate(now)] || {}).overtimeMinutes || 0,
  };
}

async function fetchSnapshot() {
  const fm = FileManager.local();
  const cachePath = fm.joinPath(fm.documentsDirectory(), CACHE_FILE);

  if (CONFIG.token && CONFIG.token !== "PASTE_YOUR_GITHUB_TOKEN" && CONFIG.owner !== "YOUR_GITHUB_USERNAME") {
    try {
      const url = `https://api.github.com/repos/${encodeURIComponent(CONFIG.owner)}/${encodeURIComponent(CONFIG.repo)}/contents/${CONFIG.filePath}?ref=${encodeURIComponent(CONFIG.branch)}`;
      const req = new Request(url);
      req.headers = {
        Authorization: `Bearer ${CONFIG.token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
      };
      req.timeoutInterval = 12;
      const resp = await req.loadJSON();
      if (resp && resp.content) {
        const cleanB64 = resp.content.replace(/\s+/g, "");
        const decoded = Data.fromBase64String(cleanB64).toRawString();
        const parsed = JSON.parse(decoded);
        fm.writeString(cachePath, decoded);
        return { snapshot: parsed, fromCache: false };
      }
    } catch (e) {
      // 离线或超时自动回退本地缓存
    }
  }

  if (fm.fileExists(cachePath)) {
    return { snapshot: JSON.parse(fm.readString(cachePath)), fromCache: true };
  }
  return { snapshot: null, fromCache: false };
}

function buildWidget(snapshot, fromCache) {
  const w = new ListWidget();
  const isMedium = config.widgetFamily === "medium";
  w.setPadding(14, 15, 14, 15);

  const grad = new LinearGradient();
  grad.locations = [0, 1];
  grad.colors = [
    Color.dynamic(new Color("#F4F8FF"), new Color("#11192A")),
    Color.dynamic(new Color("#E6EFFD"), new Color("#1B2840")),
  ];
  w.backgroundGradient = grad;

  // 点击小组件直接跳回原生「安心记加班」App
  w.url = "overtimebar://open";

  if (!snapshot) {
    const t = w.addText("安心记加班");
    t.font = Font.boldSystemFont(14);
    const sub = w.addText("请先在脚本顶部填写 GitHub 仓库与 Token");
    sub.font = Font.systemFont(11);
    sub.textColor = Color.gray();
    return w;
  }

  const now = new Date();
  const sum = summarize(snapshot, now);
  const accentColor =
    sum.ratio > 1 ? new Color("#EF4444") : sum.ratio >= 0.8 ? new Color("#F59E0B") : new Color("#2563EB");

  // 顶部标题栏
  const header = w.addStack();
  header.centerAlignContent();
  const title = header.addText(`${sum.cycle.anchorMonth}月加班时长`);
  title.font = Font.boldSystemFont(12);
  title.textColor = Color.dynamic(new Color("#475569"), new Color("#CBD5E1"));
  header.addSpacer();
  const statusTag = header.addText(fromCache ? "离线缓存" : `已记${sum.recordedDays}天`);
  statusTag.font = Font.mediumSystemFont(10);
  statusTag.textColor = Color.gray();

  w.addSpacer(6);

  // 核心大数字 + 副指标
  const mainRow = w.addStack();
  mainRow.bottomAlignContent();

  const leftCol = mainRow.addStack();
  leftCol.layoutVertically();

  const hoursRow = leftCol.addStack();
  hoursRow.bottomAlignContent();
  const bigNum = hoursRow.addText(formatHours(sum.totalMin));
  bigNum.font = Font.boldRoundedSystemFont(isMedium ? 38 : 34);
  bigNum.textColor = Color.dynamic(new Color("#0F172A"), new Color("#F8FAFC"));
  hoursRow.addSpacer(3);
  const unit = hoursRow.addText("小时");
  unit.font = Font.semiboldSystemFont(12);
  unit.textColor = Color.gray();

  leftCol.addSpacer(4);
  const pct = Math.round(sum.ratio * 100);
  const prog = leftCol.addText(`参考上限 ${sum.limitHours}h · ${pct}%`);
  prog.font = Font.semiboldSystemFont(10.5);
  prog.textColor = accentColor;

  if (isMedium) {
    mainRow.addSpacer();
    const rightCol = mainRow.addStack();
    rightCol.layoutVertically();

    const todayTxt = rightCol.addText(
      sum.todayMin > 0 ? `今日已记 +${formatHours(sum.todayMin)}h` : "今日暂未记录"
    );
    todayTxt.font = Font.boldSystemFont(12);
    todayTxt.textColor = sum.todayMin > 0 ? new Color("#2563EB") : Color.gray();

    rightCol.addSpacer(6);
    const splitTxt = rightCol.addText(
      `平时 ${formatHours(sum.weekdayMin)}h\n周末 ${formatHours(sum.weekendMin)}h · 节 ${formatHours(sum.holidayMin)}h`
    );
    splitTxt.font = Font.systemFont(10.5);
    splitTxt.textColor = Color.dynamic(new Color("#475569"), new Color("#94A3B8"));
  }

  w.addSpacer();

  // 底部薪资 / 调休指标
  let footerStr = "";
  if (sum.mode === "standard") {
    footerStr = isMedium
      ? `加班费 ¥${sum.overtimePay} · 预计到手 ¥${sum.estimatedTotalPay}`
      : `加班费 ¥${sum.overtimePay}`;
  } else if (sum.mode === "hourly") {
    footerStr = `本周期收入 ¥${sum.estimatedTotalPay}`;
  } else {
    footerStr = `剩余可调休 ${sum.remainingCompOffDays.toFixed(2)} 天`;
  }
  const footer = w.addText(footerStr);
  footer.font = Font.boldSystemFont(11.5);
  footer.textColor =
    sum.mode === "compOff" ? new Color("#9333EA") : new Color("#EA580C");
  footer.lineLimit = 1;
  footer.minimumScaleFactor = 0.75;

  return w;
}

const { snapshot, fromCache } = await fetchSnapshot();
const widget = buildWidget(snapshot, fromCache);
if (config.runsInWidget) {
  Script.setWidget(widget);
} else {
  await widget.presentMedium();
}
Script.complete();
