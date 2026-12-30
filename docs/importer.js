(function (root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory(require("./core.js"));
  } else {
    root.OvertimeImporter = factory(root.OvertimeCore);
  }
})(typeof globalThis !== "undefined" ? globalThis : this, function (C) {
  "use strict";

  // ==================== Minimal Zero-Dependency XLSX (ZIP + XML) Reader ====================
  function readU16(view, offset) {
    return view.getUint16(offset, true);
  }

  function readU32(view, offset) {
    return view.getUint32(offset, true);
  }

  async function inflateRawBytes(bytes) {
    if (typeof DecompressionStream !== "undefined") {
      const ds = new DecompressionStream("deflate-raw");
      const writer = ds.writable.getWriter();
      writer.write(bytes);
      writer.close();
      const out = await new Response(ds.readable).arrayBuffer();
      return new Uint8Array(out);
    }
    // Node.js fallback for automated CLI unit tests
    if (typeof require === "function") {
      const zlib = require("zlib");
      return new Uint8Array(zlib.inflateRawSync(Buffer.from(bytes)));
    }
    throw new Error("当前浏览器不支持离线解压 .xlsx，请另存为 .csv 后导入，或直接全选复制粘贴内容");
  }

  async function unzipEntries(arrayBuffer) {
    const bytes = new Uint8Array(arrayBuffer);
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);

    // Find End of Central Directory record (PK\x05\x06)
    let eocdOffset = -1;
    const minPos = Math.max(0, bytes.length - 65557);
    for (let i = bytes.length - 22; i >= minPos; i--) {
      if (readU32(view, i) === 0x06054b50) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset < 0) {
      throw new Error("文件不是有效的 .xlsx 表格（若是旧版 .xls，请用 Excel 另存为 .xlsx 或 .csv，或直接复制粘贴表格内容）");
    }

    const totalEntries = readU16(view, eocdOffset + 10);
    const cdOffset = readU32(view, eocdOffset + 16);
    const decoder = new TextDecoder("utf-8");
    const files = Object.create(null);

    let ptr = cdOffset;
    for (let i = 0; i < totalEntries; i++) {
      if (ptr + 46 > bytes.length || readU32(view, ptr) !== 0x02014b50) break;
      const compressionMethod = readU16(view, ptr + 10);
      const compressedSize = readU32(view, ptr + 20);
      const nameLen = readU16(view, ptr + 28);
      const extraLen = readU16(view, ptr + 30);
      const commentLen = readU16(view, ptr + 32);
      const localHeaderOffset = readU32(view, ptr + 42);
      const name = decoder.decode(bytes.subarray(ptr + 46, ptr + 46 + nameLen));
      ptr += 46 + nameLen + extraLen + commentLen;

      if (name.endsWith("/")) continue;
      if (localHeaderOffset + 30 > bytes.length || readU32(view, localHeaderOffset) !== 0x04034b50) continue;

      const lhNameLen = readU16(view, localHeaderOffset + 26);
      const lhExtraLen = readU16(view, localHeaderOffset + 28);
      const dataStart = localHeaderOffset + 30 + lhNameLen + lhExtraLen;
      const rawSlice = bytes.subarray(dataStart, dataStart + compressedSize);

      if (compressionMethod === 0) {
        files[name] = rawSlice;
      } else if (compressionMethod === 8) {
        files[name] = await inflateRawBytes(rawSlice);
      }
    }
    return files;
  }

  function decodeXmlEntities(str) {
    return String(str || "")
      .replace(/&amp;/g, "&")
      .replace(/&lt;/g, "<")
      .replace(/&gt;/g, ">")
      .replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'")
      .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
      .replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(parseInt(dec, 10)));
  }

  function colLettersToIndex(letters) {
    let idx = 0;
    for (let i = 0; i < letters.length; i++) {
      idx = idx * 26 + (letters.charCodeAt(i) - 64);
    }
    return idx - 1;
  }

  function parseSharedStringsXml(xmlText) {
    const out = [];
    const siRegex = /<si\b[^>]*>([\s\S]*?)<\/si>/g;
    const tRegex = /<t\b[^>]*>([\s\S]*?)<\/t>/g;
    let m;
    while ((m = siRegex.exec(xmlText)) !== null) {
      let combined = "";
      let tm;
      tRegex.lastIndex = 0;
      while ((tm = tRegex.exec(m[1])) !== null) {
        combined += decodeXmlEntities(tm[1]);
      }
      out.push(combined);
    }
    return out;
  }

  function parseSheetXmlToRows(xmlText, sharedStrings) {
    const rows = [];
    const rowRegex = /<row\b[^>]*>([\s\S]*?)<\/row>/g;
    const cellRegex = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
    let rm;
    while ((rm = rowRegex.exec(xmlText)) !== null) {
      const rowCells = [];
      let cm;
      cellRegex.lastIndex = 0;
      let autoCol = 0;
      while ((cm = cellRegex.exec(rm[1])) !== null) {
        const attrs = cm[1] || "";
        const inner = cm[2] || "";
        const refMatch = /\br="([A-Z]+)\d+"/.exec(attrs);
        const colIdx = refMatch ? colLettersToIndex(refMatch[1]) : autoCol;
        autoCol = colIdx + 1;

        const typeMatch = /\bt="([^"]+)"/.exec(attrs);
        const cellType = typeMatch ? typeMatch[1] : "";
        let val = "";

        if (cellType === "s") {
          const vm = /<v[^>]*>([\s\S]*?)<\/v>/.exec(inner);
          const idx = vm ? parseInt(vm[1].trim(), 10) : -1;
          val = idx >= 0 && idx < sharedStrings.length ? sharedStrings[idx] : "";
        } else if (cellType === "inlineStr") {
          const tm = /<t[^>]*>([\s\S]*?)<\/t>/g;
          let buf = "";
          let tMatch;
          while ((tMatch = tm.exec(inner)) !== null) buf += decodeXmlEntities(tMatch[1]);
          val = buf;
        } else {
          const vm = /<v[^>]*>([\s\S]*?)<\/v>/.exec(inner);
          val = vm ? decodeXmlEntities(vm[1].trim()) : "";
        }

        while (rowCells.length < colIdx) rowCells.push("");
        rowCells[colIdx] = val;
      }
      if (rowCells.some((c) => String(c || "").trim() !== "")) {
        rows.push(rowCells);
      }
    }
    return rows;
  }

  async function readXlsxToRows(arrayBuffer) {
    const files = await unzipEntries(arrayBuffer);
    const dec = new TextDecoder("utf-8");
    let sharedStrings = [];
    if (files["xl/sharedStrings.xml"]) {
      sharedStrings = parseSharedStringsXml(dec.decode(files["xl/sharedStrings.xml"]));
    }

    // Collect worksheet files sorted in sheet1, sheet2... order
    const sheetNames = Object.keys(files)
      .filter((k) => /^xl\/worksheets\/sheet\d+\.xml$/i.test(k))
      .sort((a, b) => {
        const na = parseInt(a.match(/(\d+)/)[1], 10);
        const nb = parseInt(b.match(/(\d+)/)[1], 10);
        return na - nb;
      });
    if (sheetNames.length === 0) {
      throw new Error("未在 .xlsx 文件中找到工作表数据");
    }

    // Prefer first sheet that contains rows
    for (const sName of sheetNames) {
      const rows = parseSheetXmlToRows(dec.decode(files[sName]), sharedStrings);
      if (rows.length > 0) return rows;
    }
    return [];
  }

  // ==================== CSV / TSV Decoder (UTF-8 + GBK Fallback) ====================
  function decodeTextBuffer(arrayBuffer) {
    const bytes = new Uint8Array(arrayBuffer);
    try {
      const utf8 = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
      return utf8.replace(/^\uFEFF/, "");
    } catch {
      try {
        return new TextDecoder("gb18030").decode(bytes).replace(/^\uFEFF/, "");
      } catch {
        return new TextDecoder("utf-8").decode(bytes).replace(/^\uFEFF/, "");
      }
    }
  }

  function parseDelimitedText(text) {
    const lines = String(text || "")
      .replace(/\r\n/g, "\n")
      .replace(/\r/g, "\n")
      .split("\n");
    const nonEmpty = lines.filter((l) => l.trim() !== "");
    if (nonEmpty.length === 0) return [];

    // Detect delimiter (tab vs comma)
    const sample = nonEmpty.slice(0, 6).join("\n");
    const tabCount = (sample.match(/\t/g) || []).length;
    const commaCount = (sample.match(/,/g) || []).length;
    const delimiter = tabCount > commaCount ? "\t" : ",";

    const rows = [];
    for (const line of nonEmpty) {
      const row = [];
      let cur = "";
      let inQuotes = false;
      for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (inQuotes) {
          if (ch === '"' && line[i + 1] === '"') {
            cur += '"';
            i += 1;
          } else if (ch === '"') {
            inQuotes = false;
          } else {
            cur += ch;
          }
        } else if (ch === '"') {
          inQuotes = true;
        } else if (ch === delimiter) {
          row.push(cur.trim().replace(/^'(?=[=+\-@])/, ""));
          cur = "";
        } else {
          cur += ch;
        }
      }
      row.push(cur.trim().replace(/^'(?=[=+\-@])/, ""));
      rows.push(row);
    }
    return rows;
  }

  // ==================== Smart Date & Duration Recognizers ====================
  function pad2(n) {
    return String(n).padStart(2, "0");
  }

  function buildValidDateKey(y, m, d) {
    if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
    const key = `${y}-${pad2(m)}-${pad2(d)}`;
    return C.parseDateKey(key) ? key : null;
  }

  function excelSerialToDateKey(serialVal) {
    const n = Number(serialVal);
    if (!Number.isFinite(n) || n < 36526 || n > 60000) return null; // 2000-01-01 ~ 2064
    // Excel epoch: 1899-12-30 UTC
    const wholeDays = Math.floor(n);
    const utcMs = Date.UTC(1899, 11, 30) + wholeDays * 86400000;
    const dt = new Date(utcMs);
    return buildValidDateKey(dt.getUTCFullYear(), dt.getUTCMonth() + 1, dt.getUTCDate());
  }

  function parseDateCell(raw, defaultYear, defaultMonth, allowBareDay) {
    const s = String(raw == null ? "" : raw).trim();
    if (!s) return null;

    // 1. Excel serial date number (e.g. 46357)
    if (/^\d{5}(\.\d+)?$/.test(s)) {
      const key = excelSerialToDateKey(s);
      if (key) return key;
    }

    // 2. Full YYYY-MM-DD / YYYY/MM/DD / YYYY.MM.DD / YYYY年M月D日(号)
    let m = /(\d{4})[年\-\/.](\d{1,2})[月\-\/.](\d{1,2})[日号]?/.exec(s);
    if (m) return buildValidDateKey(Number(m[1]), Number(m[2]), Number(m[3]));

    // 3. M月D日 / M月D号
    m = /(?:^|\D)(\d{1,2})月(\d{1,2})[日号]/.exec(s);
    if (m) return buildValidDateKey(defaultYear, Number(m[1]), Number(m[2]));

    // 4. M-D / M/D / M.D (ensure not followed by : like time, and whole cell or separated)
    m = /^(\d{1,2})[\-\/.](\d{1,2})(?:\s|$|[^\d:.])/.exec(s);
    if (m) return buildValidDateKey(defaultYear, Number(m[1]), Number(m[2]));

    // 5. D号 / D日
    m = /(?:^|\D)(\d{1,2})[日号]/.exec(s);
    if (m) return buildValidDateKey(defaultYear, defaultMonth, Number(m[1]));

    // 6. Bare day integer 1..31 inside a dedicated date column / header
    if (allowBareDay && /^\d{1,2}$/.test(s)) {
      return buildValidDateKey(defaultYear, defaultMonth, Number(s));
    }

    return null;
  }

  function parseHoursValue(raw) {
    const s = String(raw == null ? "" : raw).trim();
    if (!s) return null;

    // "2小时30分" / "2h30m"
    let m = /(\d+(?:\.\d+)?)\s*(?:小时|时|hrs?|h)\s*(\d+)\s*(?:分钟|分|mins?|m)/i.exec(s);
    if (m) {
      const mins = Math.round(parseFloat(m[1]) * 60) + parseInt(m[2], 10);
      return mins >= 0 && mins <= 24 * 60 ? mins : null;
    }

    // "2.5h" / "3小时" / "3个钟"
    m = /([+]?\d+(?:\.\d+)?)\s*(?:小时|个小时|时|hrs?|h|个钟)/i.exec(s);
    if (m) {
      const mins = Math.round(parseFloat(m[1]) * 60);
      return mins >= 0 && mins <= 24 * 60 ? mins : null;
    }

    // "90分钟"
    m = /(\d+)\s*(?:分钟|分|mins?|m)\b/i.exec(s);
    if (m) {
      const mins = parseInt(m[1], 10);
      return mins >= 0 && mins <= 24 * 60 ? mins : null;
    }

    // Pure numeric value in an hours column (0 .. 24)
    if (/^[+]?\d+(?:\.\d+)?$/.test(s)) {
      const h = parseFloat(s);
      if (Number.isFinite(h) && h >= 0 && h <= 24) {
        return Math.round(h * 60);
      }
    }
    return null;
  }

  function detectShiftTagFromText(text) {
    if (/白班/.test(text)) return "dayShift";
    if (/夜班/.test(text)) return "nightShift";
    if (/请假|事假|病假|年假/.test(text)) return "leave";
    if (/调休/.test(text)) return "compOffUsed";
    if (/休息/.test(text)) return "rest";
    return null;
  }

  function detectRateTypeFromText(text) {
    if (/法定|节假日|节日|3倍|3\.0x/.test(text)) return "holiday";
    if (/周末|双休|休息日|2倍|2\.0x/.test(text)) return "weekend";
    if (/平时|工作日|1\.5倍|1\.5x/.test(text)) return "weekday";
    return null;
  }

  // ==================== Structured Table Parser (Vertical & Horizontal Matrix) ====================
  function parseTableRows(rows, options) {
    const defaultYear = options.defaultYear;
    const defaultMonth = options.defaultMonth;
    const items = [];
    const ignored = [];
    if (!rows || rows.length === 0) return { items, ignored };

    // First check if this is a HORIZONTAL matrix table:
    // Row 0 has >= 5 date headers (e.g. "1日","2日","3日"... or "12-1","12-2"...)
    // and Row 1 (or a labeled row like "加班") has numeric hours underneath!
    const headerRow = rows[0];
    const horizontalDateCols = [];
    for (let c = 0; c < headerRow.length; c++) {
      const dk = parseDateCell(headerRow[c], defaultYear, defaultMonth, true);
      if (dk) horizontalDateCols.push({ col: c, dateKey: dk });
    }
    if (horizontalDateCols.length >= 5 && rows.length >= 2) {
      let otRowIdx = -1;
      let compRowIdx = -1;
      for (let r = 1; r < rows.length; r++) {
        const firstLabel = String(rows[r][0] || "").trim();
        if (/调休/.test(firstLabel) && compRowIdx < 0) {
          compRowIdx = r;
        } else if (otRowIdx < 0) {
          // Check if row has numeric values under date columns
          const hits = horizontalDateCols.filter((d) => parseHoursValue(rows[r][d.col]) !== null).length;
          if (hits > 0) otRowIdx = r;
        }
      }
      if (otRowIdx >= 0 || compRowIdx >= 0) {
        for (const d of horizontalDateCols) {
          const otMin = otRowIdx >= 0 ? parseHoursValue(rows[otRowIdx][d.col]) || 0 : 0;
          const compMin = compRowIdx >= 0 ? parseHoursValue(rows[compRowIdx][d.col]) || 0 : 0;
          if (otMin > 0 || compMin > 0) {
            items.push({
              dateKey: d.dateKey,
              overtimeMinutes: otMin,
              compOffUsedMinutes: compMin,
              rateType: C.defaultRateTypeForKey(d.dateKey),
              shiftTag: otMin === 0 && compMin > 0 ? "compOffUsed" : "normal",
              startTime: null,
              endTime: null,
              crossesMidnight: false,
              breakMinutes: 0,
              allowance: 0,
              deduction: 0,
              note: "",
              sourceText: `${d.dateKey} (${otMin > 0 ? C.formatHours(otMin) + "h" : ""}${compMin > 0 ? " 调休" + C.formatHours(compMin) + "h" : ""})`.trim()
            });
          }
        }
        return { items: mergeDuplicateParsedItems(items), ignored };
      }
    }

    // Standard VERTICAL table: detect header columns
    let headerIdx = -1;
    let colMap = {
      date: -1,
      hours: -1,
      compOff: -1,
      shift: -1,
      rate: -1,
      timeSpan: -1,
      allowance: -1,
      deduction: -1,
      note: -1
    };

    for (let r = 0; r < Math.min(rows.length, 5); r++) {
      const cells = rows[r].map((c) => String(c || "").trim());
      const dateCol = cells.findIndex((c) => /^(日期|时间|date|day|日|考勤日期)$/i.test(c) || /日期/.test(c));
      let hoursCol = cells.findIndex(
        (c) => /^(工时|加班工时|加班时长|时长|小时|hours?|ot)(\(|$|\s)/i.test(c) && !/调休|计薪/.test(c)
      );
      if (hoursCol < 0) {
        hoursCol = cells.findIndex((c) => /加班|工时|时长|小时|hours?|ot/i.test(c) && !/调休|计薪|类型|费|收入/.test(c));
      }
      let compOffCol = cells.findIndex((c) => /使用调休|请调休|已休调休/.test(c));
      if (compOffCol < 0) {
        compOffCol = cells.findIndex((c) => /调休/.test(c) && !/转调休/.test(c));
      }
      if (dateCol >= 0 && (hoursCol >= 0 || compOffCol >= 0)) {
        headerIdx = r;
        colMap.date = dateCol;
        colMap.hours = hoursCol;
        colMap.compOff = compOffCol;
        colMap.shift = cells.findIndex((c) => /班次|状态|shift/i.test(c));
        colMap.rate = cells.findIndex((c) => /加班类型|倍率类型|类型/i.test(c) && !/班次/.test(c));
        colMap.timeSpan = cells.findIndex((c) => /起止|时段/.test(c));
        colMap.allowance = cells.findIndex((c) => /补贴|津贴|餐补/.test(c));
        colMap.deduction = cells.findIndex((c) => /扣款/.test(c));
        colMap.note = cells.findIndex((c) => /备注|说明|事由|note|remark/i.test(c));
        break;
      }
    }

    // If no explicit header row found, inspect rows directly (headerless 2+ col table or free text rows)
    const startRow = headerIdx >= 0 ? headerIdx + 1 : 0;
    for (let r = startRow; r < rows.length; r++) {
      const row = rows[r].map((c) => String(c == null ? "" : c).trim());
      const joined = row.filter(Boolean).join(" ");
      if (!joined) continue;
      if (/^(周期合计|合计|总计|汇总|小计|total)/i.test(row[0] || "")) {
        ignored.push(joined);
        continue;
      }

      if (headerIdx >= 0) {
        const dk = parseDateCell(row[colMap.date], defaultYear, defaultMonth, true);
        if (!dk) {
          ignored.push(joined);
          continue;
        }
        let otMin = colMap.hours >= 0 ? parseHoursValue(row[colMap.hours]) || 0 : 0;
        const compMin = colMap.compOff >= 0 ? parseHoursValue(row[colMap.compOff]) || 0 : 0;
        let startTime = null;
        let endTime = null;
        let crossesMidnight = false;
        if (colMap.timeSpan >= 0 && row[colMap.timeSpan]) {
          const tm = /(\d{1,2}:\d{2})\s*[-~至到]\s*(\d{1,2}:\d{2})/.exec(row[colMap.timeSpan]);
          if (tm) {
            const sStr = padClock(tm[1]);
            const eStr = padClock(tm[2]);
            try {
              const range = C.calculateTimeRange(sStr, eStr, 0);
              startTime = sStr;
              endTime = eStr;
              crossesMidnight = range.crossesMidnight;
              if (otMin === 0) otMin = range.durationMinutes;
            } catch {
              // ignore invalid range
            }
          }
        }
        const rawShift = colMap.shift >= 0 ? row[colMap.shift] : "";
        const shiftTag = detectShiftTagFromText(rawShift) || (otMin === 0 && compMin > 0 ? "compOffUsed" : "normal");
        const rawRate = colMap.rate >= 0 ? row[colMap.rate] : "";
        const rateType = detectRateTypeFromText(rawRate) || C.defaultRateTypeForKey(dk);
        const allowance = colMap.allowance >= 0 ? Math.max(0, parseFloat(row[colMap.allowance]) || 0) : 0;
        const deduction = colMap.deduction >= 0 ? Math.max(0, parseFloat(row[colMap.deduction]) || 0) : 0;
        const note = colMap.note >= 0 ? row[colMap.note] || "" : "";

        if (otMin === 0 && compMin === 0 && shiftTag === "normal" && allowance === 0 && deduction === 0 && !note) {
          ignored.push(joined);
          continue;
        }
        items.push({
          dateKey: dk,
          overtimeMinutes: otMin,
          compOffUsedMinutes: compMin,
          rateType,
          shiftTag,
          startTime,
          endTime,
          crossesMidnight,
          breakMinutes: 0,
          allowance,
          deduction,
          note,
          sourceText: joined
        });
      } else {
        // Headerless row: if col0 is a date and col1 is a pure number or hours string
        const dk = parseDateCell(row[0], defaultYear, defaultMonth, row.length >= 2);
        const col1Hours = row.length >= 2 ? parseHoursValue(row[1]) : null;
        if (dk && col1Hours !== null && row.length >= 2) {
          const restText = row.slice(2).filter(Boolean).join(" ");
          const compMatch = /(?:调休|请调休|休)\s*(\d+(?:\.\d+)?)\s*(?:小时|时|hrs?|h)?/i.exec(restText);
          const compMin = compMatch ? Math.round(parseFloat(compMatch[1]) * 60) : 0;
          const shiftTag = detectShiftTagFromText(restText) || (col1Hours === 0 && compMin > 0 ? "compOffUsed" : "normal");
          const rateType = detectRateTypeFromText(restText) || C.defaultRateTypeForKey(dk);
          const cleanNote = restText.replace(/(?:调休|请调休)\s*\d+(?:\.\d+)?\s*(?:小时|时|hrs?|h)?/gi, "").trim();
          if (col1Hours > 0 || compMin > 0 || cleanNote) {
            items.push({
              dateKey: dk,
              overtimeMinutes: col1Hours,
              compOffUsedMinutes: compMin,
              rateType,
              shiftTag,
              startTime: null,
              endTime: null,
              crossesMidnight: false,
              breakMinutes: 0,
              allowance: 0,
              deduction: 0,
              note: cleanNote,
              sourceText: joined
            });
          } else {
            ignored.push(joined);
          }
        } else {
          // Fall back to free-text line parser
          const sub = parseFreeText(joined, options);
          items.push(...sub.items);
          ignored.push(...sub.ignored);
        }
      }
    }

    return { items: mergeDuplicateParsedItems(items), ignored };
  }

  function padClock(hm) {
    const parts = hm.split(":");
    return `${pad2(parseInt(parts[0], 10))}:${pad2(parseInt(parts[1], 10))}`;
  }

  // ==================== Free-Form Chinese / Mixed Text Parser ====================
  function splitTextIntoCandidateSegments(text) {
    const rawLines = String(text || "")
      .replace(/\r\n/g, "\n")
      .replace(/\r/g, "\n")
      .split("\n");
    const segments = [];
    for (const line of rawLines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      // If a single line contains multiple records separated by 、 ; ； or comma before another date
      const parts = trimmed
        .split(/[；;、]+|(?=[,，]\s*(?:\d{4}[年\-\/.])?\d{1,2}(?:月\d{1,2}[日号]?|[日号]|[\-\/.]\d{1,2}))/)
        .map((p) => p.replace(/^[,，\s]+|[,，\s]+$/g, ""))
        .filter(Boolean);
      segments.push(...parts);
    }
    return segments;
  }

  function extractDateFromSegment(seg, defaultYear, defaultMonth) {
    // 1. YYYY-MM-DD / YYYY/MM/DD / YYYY.MM.DD / YYYY年M月D日(号)
    let m = /(\d{4})[年\-\/.](\d{1,2})[月\-\/.](\d{1,2})[日号]?/.exec(seg);
    if (m) {
      const key = buildValidDateKey(Number(m[1]), Number(m[2]), Number(m[3]));
      if (key) return { dateKey: key, matched: m[0], index: m.index };
    }
    // 2. M月D日 / M月D号
    m = /(\d{1,2})月(\d{1,2})[日号]?/.exec(seg);
    if (m) {
      const key = buildValidDateKey(defaultYear, Number(m[1]), Number(m[2]));
      if (key) return { dateKey: key, matched: m[0], index: m.index };
    }
    // 3. M-D / M/D / M.D at start or after separator (avoid matching 2.5h!)
    m = /(?:^|[\s:：])(\d{1,2})[\-\/](\d{1,2})(?=$|[\s:：,，(（周星期加调休白夜请\d])/.exec(seg);
    if (m) {
      const key = buildValidDateKey(defaultYear, Number(m[1]), Number(m[2]));
      if (key) return { dateKey: key, matched: m[0], index: m.index };
    }
    // 3b. M.D only when clearly followed by space/colon/Chinese (not "2.5h")
    m = /^(\d{1,2})\.(\d{1,2})(?=\s+|[：:]|\s*(?:加班|调休|周|星期))/.exec(seg);
    if (m) {
      const key = buildValidDateKey(defaultYear, Number(m[1]), Number(m[2]));
      if (key) return { dateKey: key, matched: m[0], index: m.index };
    }
    // 4. D号 / D日
    m = /(?:^|\D)(\d{1,2})[日号]/.exec(seg);
    if (m) {
      const key = buildValidDateKey(defaultYear, defaultMonth, Number(m[1]));
      if (key) return { dateKey: key, matched: `${m[1]}${seg[m.index + m[0].length - 1]}`, index: m.index };
    }
    return null;
  }

  function parseFreeText(rawText, options) {
    const defaultYear = options.defaultYear;
    const defaultMonth = options.defaultMonth;
    const text = String(rawText || "").trim();
    if (!text) return { items: [], ignored: [] };

    // If user pasted Excel rows directly (tab-separated with >= 2 columns on most lines), route to table parser!
    const lines = text.replace(/\r\n/g, "\n").split("\n").filter((l) => l.trim() !== "");
    const tabLines = lines.filter((l) => l.includes("\t")).length;
    if (tabLines >= 1 && tabLines >= Math.ceil(lines.length * 0.5)) {
      return parseTableRows(parseDelimitedText(text), options);
    }

    const segments = splitTextIntoCandidateSegments(text);
    const items = [];
    const ignored = [];

    for (const seg of segments) {
      // Allow inline month header like "2026年12月" or "11月：" to update context? Handled via explicit month when present.
      const dateHit = extractDateFromSegment(seg, defaultYear, defaultMonth);
      if (!dateHit) {
        ignored.push(seg);
        continue;
      }

      let rest = (seg.slice(0, dateHit.index) + " " + seg.slice(dateHit.index + dateHit.matched.length))
        .replace(/星期[一二三四五六日天]|周[一二三四五六日天]/g, " ")
        .trim();

      // Extract break minutes FIRST so "休15分" / "休息30分钟" is never mistaken for comp-off hours!
      let breakMinutes = 0;
      const breakMatch = /(?:午休|晚休|休息|休|扣)\s*(\d+)\s*(?:分钟|分|mins?|m)(?![a-zA-Z])/i.exec(rest);
      if (breakMatch) {
        breakMinutes = parseInt(breakMatch[1], 10) || 0;
        rest = rest.replace(breakMatch[0], " ").trim();
      }

      // Extract comp-off duration before overtime so it isn't misread as overtime
      let compOffMinutes = 0;
      const compRegex = /(?:(?:请调休|调休)\s*[-:]?\s*(\d+(?:\.\d+)?)\s*(?:小时|个小时|时|hrs?|h)?|休\s*[-:]?\s*(\d+(?:\.\d+)?)\s*(?:小时|个小时|时|hrs?|h))/i;
      const compMatch = compRegex.exec(rest);
      if (compMatch) {
        const hrs = parseFloat(compMatch[1] || compMatch[2]);
        if (Number.isFinite(hrs) && hrs > 0 && hrs <= 24) {
          compOffMinutes = Math.round(hrs * 60);
          rest = rest.replace(compMatch[0], " ").trim();
        }
      }

      // Extract time range (e.g. 19:00-22:30, 22:30~01:15)
      let overtimeMinutes = 0;
      let startTime = null;
      let endTime = null;
      let crossesMidnight = false;

      const rangeMatch = /(\d{1,2}:\d{2})\s*[-~～至到]\s*(\d{1,2}:\d{2})/.exec(rest);
      if (rangeMatch) {
        const sStr = padClock(rangeMatch[1]);
        const eStr = padClock(rangeMatch[2]);
        try {
          const range = C.calculateTimeRange(sStr, eStr, breakMinutes);
          startTime = sStr;
          endTime = eStr;
          crossesMidnight = range.crossesMidnight;
          overtimeMinutes = range.durationMinutes;
          rest = rest.replace(rangeMatch[0], " ").trim();
        } catch {
          // ignore malformed range
        }
      }

      // Extract explicit overtime duration if not set by range
      if (overtimeMinutes === 0) {
        const hmMatch = /(?:加班\s*)?(\d+(?:\.\d+)?)\s*(?:小时|时|hrs?|h)\s*(\d+)\s*(?:分钟|分|mins?|m)/i.exec(rest);
        if (hmMatch) {
          overtimeMinutes = Math.round(parseFloat(hmMatch[1]) * 60) + parseInt(hmMatch[2], 10);
          rest = rest.replace(hmMatch[0], " ").trim();
        } else {
          const hMatch = /(?:加班\s*)?([+]?\d+(?:\.\d+)?)\s*(?:小时|个小时|时|hrs?|h|个钟)/i.exec(rest);
          if (hMatch) {
            const h = parseFloat(hMatch[1]);
            if (Number.isFinite(h) && h >= 0 && h <= 24) {
              overtimeMinutes = Math.round(h * 60);
              rest = rest.replace(hMatch[0], " ").trim();
            }
          } else {
            // Bare number like "12-03 2.5" or "3号 加班 3"
            const bareMatch = /(?:加班\s*|[：:\s]|^)([+]?\d+(?:\.\d+)?)(?=$|[\s,，(（])/.exec(rest);
            if (bareMatch) {
              const h = parseFloat(bareMatch[1]);
              if (Number.isFinite(h) && h > 0 && h <= 24) {
                overtimeMinutes = Math.round(h * 60);
                rest = rest.replace(bareMatch[0], " ").trim();
              }
            }
          }
        }
      }

      const rateType = detectRateTypeFromText(rest) || C.defaultRateTypeForKey(dateHit.dateKey);
      let shiftTag = detectShiftTagFromText(seg) || "normal";
      if (shiftTag === "normal" && overtimeMinutes === 0 && compOffMinutes > 0) {
        shiftTag = "compOffUsed";
      }

      // Clean residual keywords to keep meaningful notes only
      const cleanNote = rest
        .replace(/加班|平时|工作日|周末|节假日|白班|夜班|请假|调休|休息/g, " ")
        .replace(/^[\s:：,，\-—|]+|[\s:：,，\-—|]+$/g, "")
        .replace(/\s{2,}/g, " ")
        .trim();

      if (overtimeMinutes === 0 && compOffMinutes === 0 && shiftTag === "normal") {
        ignored.push(seg);
        continue;
      }

      items.push({
        dateKey: dateHit.dateKey,
        overtimeMinutes,
        compOffUsedMinutes: compOffMinutes,
        rateType,
        shiftTag,
        startTime,
        endTime,
        crossesMidnight,
        breakMinutes,
        allowance: 0,
        deduction: 0,
        note: cleanNote,
        sourceText: seg
      });
    }

    return { items: mergeDuplicateParsedItems(items), ignored };
  }

  function mergeDuplicateParsedItems(rawItems) {
    const map = new Map();
    for (const item of rawItems) {
      if (!map.has(item.dateKey)) {
        map.set(item.dateKey, { ...item });
      } else {
        const prev = map.get(item.dateKey);
        prev.overtimeMinutes = Math.min(24 * 60, prev.overtimeMinutes + item.overtimeMinutes);
        prev.compOffUsedMinutes = Math.min(24 * 60, prev.compOffUsedMinutes + item.compOffUsedMinutes);
        if (item.shiftTag !== "normal") prev.shiftTag = item.shiftTag;
        if (item.startTime && item.endTime) {
          prev.startTime = item.startTime;
          prev.endTime = item.endTime;
          prev.crossesMidnight = item.crossesMidnight;
        }
        if (item.note && !prev.note.includes(item.note)) {
          prev.note = prev.note ? `${prev.note}；${item.note}` : item.note;
        }
      }
    }
    return Array.from(map.values()).sort((a, b) => (a.dateKey < b.dateKey ? -1 : a.dateKey > b.dateKey ? 1 : 0));
  }

  async function parseUploadedFile(fileName, arrayBuffer, options) {
    const lower = String(fileName || "").toLowerCase();
    if (lower.endsWith(".xlsx")) {
      const rows = await readXlsxToRows(arrayBuffer);
      return parseTableRows(rows, options);
    }
    if (lower.endsWith(".xls")) {
      throw new Error("暂不支持老旧二进制 .xls 格式，请用 Excel 另存为 .xlsx 或 .csv，或直接复制表格内容粘贴导入");
    }
    const text = decodeTextBuffer(arrayBuffer);
    if (lower.endsWith(".csv") || lower.endsWith(".tsv")) {
      const rows = parseDelimitedText(text);
      return parseTableRows(rows, options);
    }
    return parseFreeText(text, options);
  }

  // ==================== Apply Parsed Items to Snapshot Safely ====================
  // conflictMode: "overwrite" | "skipExisting" | "accumulate"
  function applyImportedItems(snapshot, items, conflictMode = "overwrite", nowISO = new Date().toISOString()) {
    let addedCount = 0;
    let updatedCount = 0;
    let skippedCount = 0;

    for (const item of items) {
      const existing = snapshot.entries[item.dateKey];
      const hasExisting = existing && !C.isEffectivelyEmpty(existing);

      if (hasExisting && conflictMode === "skipExisting") {
        skippedCount += 1;
        continue;
      }

      if (hasExisting && conflictMode === "accumulate") {
        const next = C.createEntry(item.dateKey, {
          ...existing,
          overtimeMinutes: Math.min(24 * 60, existing.overtimeMinutes + item.overtimeMinutes),
          compOffUsedMinutes: Math.min(24 * 60, existing.compOffUsedMinutes + item.compOffUsedMinutes),
          compOffUsedIsAutoFilled: item.compOffUsedMinutes > 0 ? false : existing.compOffUsedIsAutoFilled,
          shiftTag: item.shiftTag !== "normal" ? item.shiftTag : existing.shiftTag,
          allowance: existing.allowance + (item.allowance || 0),
          deduction: existing.deduction + (item.deduction || 0),
          note: item.note
            ? existing.note && !existing.note.includes(item.note)
              ? `${existing.note}；${item.note}`
              : item.note
            : existing.note,
          updatedAt: nowISO
        });
        snapshot.entries[item.dateKey] = next;
        delete snapshot.deletedEntryDates[item.dateKey];
        updatedCount += 1;
        continue;
      }

      // Overwrite or brand-new day
      const next = C.createEntry(item.dateKey, {
        dateKey: item.dateKey,
        overtimeMinutes: item.overtimeMinutes,
        rateType: item.rateType || C.defaultRateTypeForKey(item.dateKey),
        shiftTag: item.shiftTag || (item.overtimeMinutes === 0 && item.compOffUsedMinutes > 0 ? "compOffUsed" : "normal"),
        compOffUsedMinutes: item.compOffUsedMinutes || 0,
        compOffUsedIsAutoFilled: false, // Imported comp-off is always protected as explicit user data
        startTime: item.startTime || null,
        endTime: item.endTime || null,
        crossesMidnight: Boolean(item.crossesMidnight),
        breakMinutes: item.breakMinutes || 0,
        allowance: item.allowance || 0,
        deduction: item.deduction || 0,
        note: item.note || "",
        updatedAt: nowISO
      });

      if (!C.isEffectivelyEmpty(next)) {
        snapshot.entries[item.dateKey] = next;
        delete snapshot.deletedEntryDates[item.dateKey];
        if (hasExisting) updatedCount += 1;
        else addedCount += 1;
      }
    }

    return { addedCount, updatedCount, skippedCount };
  }

  return {
    readXlsxToRows,
    decodeTextBuffer,
    parseDelimitedText,
    parseTableRows,
    parseFreeText,
    parseUploadedFile,
    applyImportedItems
  };
});
