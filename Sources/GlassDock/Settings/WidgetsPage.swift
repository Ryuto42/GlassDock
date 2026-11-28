import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct WidgetsPage: View {
    @Environment(DockSettings.self) private var settings
    @Environment(DockModel.self) private var model
    @State private var newZone = "Asia/Tokyo"

    var body: some View {
        @Bindable var s = settings
        GlassCard(title: "Dock に並んでいるウィジェット", footer: "チップをドラッグして並べ替えられます。Dock 上でもドラッグで移動、上へドラッグで削除できます。") {
            placed(leading: true)
            RowDivider()
            placed(leading: false)
        }
        ForEach(WidgetCategory.allCases) { category in
            GlassCard(title: category.label) {
                let kinds = WidgetKind.allCases.filter { $0.category == category }
                ForEach(Array(kinds.enumerated()), id: \.element) { i, kind in
                    if i > 0 { RowDivider() }
                    WidgetRow(kind: kind)
                }
            }
        }
        GlassCard(title: "天気", footer: "天気データは Open-Meteo から取得します（緯度・経度を送信します）。") {
            SwitchRow(title: "現在地を使う", isOn: $s.useCurrentLocation)
            RowDivider()
            Row(title: s.useCurrentLocation ? "取得できないときの都市" : "都市") {
                TextField("例: 東京", text: $s.weatherCity)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .onSubmit { WidgetHub.shared.weather.refresh() }
            }
            RowDivider()
            OptionRow(title: "単位", selection: $s.temperatureUnit)
                .onChange(of: s.temperatureUnit) { WidgetHub.shared.weather.refresh() }
            RowDivider()
            Row(title: "今すぐ更新") { Button("更新") { WidgetHub.shared.weather.refresh() }.buttonStyle(.glass) }
        }
        GlassCard(title: "時計") {
            SwitchRow(title: "24時間表示", isOn: $s.clock24h)
            RowDivider()
            SwitchRow(title: "秒を表示", isOn: $s.clockSeconds)
            ForEach(s.worldClocks, id: \.self) { id in
                RowDivider()
                Row(title: TimeZone(identifier: id).map(WorldClock.city) ?? id, symbol: "globe") {
                    Text(id).foregroundStyle(.secondary).font(.system(size: 11))
                    Button { s.worldClocks.removeAll { $0 == id } } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            RowDivider()
            Row(title: "世界時計を追加") {
                Picker("", selection: $newZone) {
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 220)
                Button("追加") { if !s.worldClocks.contains(newZone) { s.worldClocks.append(newZone) } }.buttonStyle(.glass)
            }
        }
        GlassCard(title: "ポモドーロ") {
            SliderRow(title: "集中", value: $s.focusMinutes, range: 5...90, format: "%.0f 分", step: 5)
            RowDivider()
            SliderRow(title: "休憩", value: $s.breakMinutes, range: 1...30, format: "%.0f 分", step: 1)
        }
    }

    private func placed(leading: Bool) -> some View {
        let list = leading ? model.leadingWidgets : model.trailingWidgets
        return VStack(alignment: .leading, spacing: 6) {
            Text(leading ? loc("左端") : loc("右端")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            if list.isEmpty {
                Text("なし").font(.system(size: 12)).foregroundStyle(.tertiary).frame(minHeight: 28)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(list) { kind in
                            HStack(spacing: 6) {
                                Image(systemName: kind.symbol)
                                Text(loc(kind.title))
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    .onTapGesture { withAnimation(.smooth) { model.remove(.widget(kind)) } }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(AppGlass(cornerRadius: 14))
                            .draggable(kind.rawValue)
                            .dropDestination(for: String.self) { ids, _ in
                                guard let id = ids.first, let src = WidgetKind(rawValue: id),
                                      let from = list.firstIndex(of: src), let to = list.firstIndex(of: kind) else { return false }
                                withAnimation(.smooth) { model.moveWidgets(leading: leading, from: IndexSet(integer: from), to: to > from ? to + 1 : to) }
                                return true
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct WidgetRow: View {
    let kind: WidgetKind
    @Environment(DockModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            WidgetTile(kind: kind, size: 44)
                .frame(width: 88, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(loc(kind.title)).font(.system(size: 13, weight: .medium))
                Text(loc(kind.summary)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if model.hasWidget(kind) {
                Picker("", selection: Binding(
                    get: { model.leadingWidgets.contains(kind) },
                    set: { model.setWidget(kind, leading: $0) }
                )) {
                    Text("左端").tag(true)
                    Text("右端").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Button("削除") { withAnimation(.smooth) { model.remove(.widget(kind)) } }
                    .buttonStyle(.glass)
            } else {
                Button("追加", systemImage: "plus") { withAnimation(.smooth) { model.addWidget(kind) } }
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(.vertical, 8)
    }
}
