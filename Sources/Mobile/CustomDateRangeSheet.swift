// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct CustomDateRangeSheet: View {
    let initial: SearchDateFilter
    let onApply: (SearchDateFilter) -> Void
    let onClear: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.pestoAccent) private var accent
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @State private var draft: CalendarRangeDraft
    @State private var month: Date

    init(
        initial: SearchDateFilter,
        onApply: @escaping (SearchDateFilter) -> Void,
        onClear: @escaping () -> Void
    ) {
        self.initial = initial
        self.onApply = onApply
        self.onClear = onClear
        let today = Calendar.current.startOfDay(for: .now)
        let interval = initial.interval(now: .now)
        let start = interval.map { Calendar.current.startOfDay(for: $0.start) } ?? today
        let end = interval.map { Calendar.current.startOfDay(for: $0.end.addingTimeInterval(-1)) } ?? today
        _draft = State(initialValue: CalendarRangeDraft(
            start: start, end: max(start, min(end, today)), singleDay: interval != nil && start == end
        ))
        _month = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Single day", isOn: $draft.singleDay)
                    calendarHeader
                    monthGrid
                }

                if initial != .all {
                    Section {
                        Button("Clear Date Filter", role: .destructive) {
                            onClear()
                            dismiss()
                        }
                        .accessibilityIdentifier(MobileAccessibilityID.customDateClearButton)
                    }
                }
            }
            .tint(accent)
            .navigationTitle("Date Range")
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier(MobileAccessibilityID.customDateRangeSheet)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        let end = draft.singleDay ? draft.start : draft.end
                        onApply(SearchDateFilter.customRange(from: draft.start, to: end))
                        dismiss()
                    }
                    .accessibilityIdentifier(MobileAccessibilityID.customDateApplyButton)
                }
            }
        }
    }

    private var calendarHeader: some View {
        VStack(spacing: 8) {
            HStack {
                Button {
                    moveMonth(-1)
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Previous Month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(locale)))
                    .font(.headline)
                Spacer()
                Button {
                    moveMonth(1)
                } label: {
                    Image(systemName: "chevron.forward")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Next Month")
                .disabled(calendar.isDate(month, equalTo: .now, toGranularity: .month))
            }
            Text(draft.singleDay ? "Choose a day" : draft.selectsEnd ? "Choose the To date" : "Choose the From date")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var monthGrid: some View {
        let first = calendar.dateInterval(of: .month, for: month)?.start ?? month
        let weekday = calendar.component(.weekday, from: first)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let weekdays = calendar.veryShortStandaloneWeekdaySymbols
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
            ForEach(0..<7, id: \.self) { column in
                Text(weekdays[(calendar.firstWeekday - 1 + column) % 7])
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<(leading + days), id: \.self) { index in
                if index < leading {
                    Color.clear.accessibilityHidden(true)
                } else if let date = calendar.date(byAdding: .day, value: index - leading, to: first) {
                    dayButton(date)
                }
            }
        }
    }

    private func dayButton(_ date: Date) -> some View {
        let end = draft.singleDay ? draft.start : draft.end
        let endpoint = date == draft.start || date == end
        let selected = date >= draft.start && date <= end
        return Button {
            draft.select(date)
        } label: {
            Text(date.formatted(.dateTime.day().locale(locale)))
                .font(.body.monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(accent.opacity(endpoint ? 0.35 : selected ? 0.16 : 0), in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.borderless)
        .disabled(date > .now)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func moveMonth(_ offset: Int) {
        if let updated = calendar.date(byAdding: .month, value: offset, to: month) { month = updated }
    }
}

struct CalendarRangeDraft {
    var start: Date
    var end: Date
    var singleDay: Bool
    private(set) var selectsEnd = false

    mutating func select(_ day: Date) {
        if selectsEnd, !singleDay {
            end = max(day, start)
            start = min(day, start)
            selectsEnd = false
        } else {
            start = day
            end = day
            selectsEnd = !singleDay
        }
    }
}
