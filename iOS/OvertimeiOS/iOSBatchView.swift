import OvertimeCore
import SwiftUI

struct iOSBatchView: View {
    @Bindable var vm: iOSViewModel

    @State private var selectedKeys: Set<String> = []
    @State private var hours: Double = 2.0
    @State private var shiftTag: ShiftTag = .normal
    @State private var rateMode: Int = 0
    @State private var note: String = ""

    private let weekdayTitles = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Button("全选工作日") {
                            let dates = DateKeyHelper.allDates(in: vm.currentCycle)
                            selectedKeys = Set(
                                dates
                                    .filter { DateKeyHelper.defaultRateType(for: $0) == .weekday }
                                    .map { DateKeyHelper.dateKey(from: $0) }
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("全选周末") {
                            let dates = DateKeyHelper.allDates(in: vm.currentCycle)
                            selectedKeys = Set(
                                dates
                                    .filter { DateKeyHelper.defaultRateType(for: $0) == .weekend }
                                    .map { DateKeyHelper.dateKey(from: $0) }
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        Button("清空(\(selectedKeys.count))") {
                            selectedKeys.removeAll()
                        }
                        .font(.system(size: 13))
                    }

                    VStack(spacing: 6) {
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(weekdayTitles, id: \.self) { label in
                                Text(label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(Array(vm.gridDays.enumerated()), id: \.offset) { _, dateOpt in
                                if let date = dateOpt {
                                    let key = DateKeyHelper.dateKey(from: date)
                                    let picked = selectedKeys.contains(key)
                                    let dayNum = DateKeyHelper.gregorian.component(.day, from: date)
                                    Button {
                                        if picked {
                                            selectedKeys.remove(key)
                                        } else {
                                            selectedKeys.insert(key)
                                        }
                                    } label: {
                                        Text("\(dayNum)")
                                            .font(.system(size: 14, weight: picked ? .bold : .medium))
                                            .foregroundStyle(picked ? .white : .primary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 38)
                                            .background(
                                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                    .fill(picked ? Color.blue : Color(.tertiarySystemFill))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Color.clear.frame(height: 38)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )

                    VStack(alignment: .leading, spacing: 12) {
                        Stepper("每天工时：\(String(format: "%.1f", hours)) 小时", value: $hours, in: 0...24, step: 0.5)
                            .font(.system(size: 14, weight: .semibold))

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach([1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 8.0], id: \.self) { h in
                                    Button("\(OvertimeCalculator.formatHours(Int(h * 60)))h") {
                                        hours = h
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }

                        Picker("班次标记", selection: $shiftTag) {
                            ForEach(ShiftTag.allCases) { tag in
                                Text(tag.label).tag(tag)
                            }
                        }

                        Picker("倍率类型", selection: $rateMode) {
                            Text("自动按星期判断").tag(0)
                            Text("统一工作日").tag(1)
                            Text("统一周末").tag(2)
                            Text("统一节假日").tag(3)
                        }

                        TextField("统一备注（留空保留原备注）", text: $note)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            let overrideType: OvertimeRateType? = switch rateMode {
                            case 1: .weekday
                            case 2: .weekend
                            case 3: .holiday
                            default: nil
                            }
                            vm.applyBatch(
                                dateKeys: Array(selectedKeys).sorted(),
                                hours: hours,
                                shiftTag: shiftTag,
                                overrideRateType: overrideType,
                                note: note
                            )
                            selectedKeys.removeAll()
                        } label: {
                            Text("确认批量写入（\(selectedKeys.count) 天）")
                                .font(.system(size: 15, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedKeys.isEmpty)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                }
                .padding(14)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("批量记加班（\(vm.currentCycle.title)）")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
