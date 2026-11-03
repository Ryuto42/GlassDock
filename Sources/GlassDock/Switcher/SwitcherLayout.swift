import AppKit

// 座標は左下原点。カードの並びはパネルの中身の領域で求め、パネルの位置へずらして使う
enum SwitcherLayout {
    static let spacing: CGFloat = 28
    static let rowSpacing: CGFloat = 14
    // カードの下に置くアイコン（半分はみ出す）と名前の分
    static let labelSpace: CGFloat = 50
    static let shelfThumbHeight: CGFloat = 72
    static let shelfLabelSpace: CGFloat = 34
    static let shelfGap: CGFloat = 22
    static let panelPadding: CGFloat = 16
    static let pillHeight: CGFloat = 32
    // パネル上端から並びの領域まで（余白＋検索欄＋間隔）
    static let panelTop: CGFloat = panelPadding + pillHeight + 12

    // 画面上のウィンドウは同じ倍率で縮め、最近使った順に中央寄せの行へ詰める。入りきる最大の倍率を二分探索で求める。
    // 画面に出ていないウィンドウは下端に小さく一列に並べる
    static func compute(
        onScreen: [(id: CGWindowID, size: CGSize)], offScreen: [(id: CGWindowID, size: CGSize)], maxSize: CGSize
    ) -> [CGWindowID: CGRect] {
        var result: [CGWindowID: CGRect] = [:]
        let shelfTop = offScreen.isEmpty ? 0 : shelfThumbHeight + shelfLabelSpace + shelfGap
        // 選択の枠が上にはみ出す分を空けておく
        let area = CGRect(x: 0, y: shelfTop, width: maxSize.width, height: maxSize.height - shelfTop - 6)
        if !onScreen.isEmpty, area.width > 40, area.height > 40 {
            for (i, frame) in grid(onScreen.map(\.size), in: area).enumerated() { result[onScreen[i].id] = frame }
        }
        for (i, frame) in shelf(offScreen.map(\.size), width: maxSize.width).enumerated() { result[offScreen[i].id] = frame }
        return result
    }

    // カードに付く選択の枠・アイコン・名前まで含めた範囲
    static func extent(_ frame: CGRect, shelf: Bool) -> CGRect {
        let below: CGFloat = shelf ? 31 : 46
        return CGRect(x: frame.minX - 6, y: frame.minY - below, width: frame.width + 12, height: frame.height + below + 6)
    }

    private static func rows(_ sizes: [CGSize], scale: CGFloat, width: CGFloat) -> [[Int]]? {
        var rows: [[Int]] = []
        var x: CGFloat = 0
        for (i, s) in sizes.enumerated() {
            let w = s.width * scale
            guard w <= width else { return nil }
            if let last = rows.indices.last, x + spacing + w <= width {
                rows[last].append(i)
                x += spacing + w
            } else {
                rows.append([i])
                x = w
            }
        }
        return rows
    }

    private static func height(_ rows: [[Int]], _ sizes: [CGSize], scale: CGFloat) -> CGFloat {
        rows.reduce(0) { $0 + ($1.map { sizes[$0].height }.max() ?? 0) * scale + labelSpace }
            + rowSpacing * CGFloat(max(rows.count - 1, 0))
    }

    private static func grid(_ sizes: [CGSize], in area: CGRect) -> [CGRect] {
        let sizes = sizes.map { CGSize(width: max($0.width, 1), height: max($0.height, 1)) }
        func fits(_ k: CGFloat) -> Bool {
            guard let r = rows(sizes, scale: k, width: area.width) else { return false }
            return height(r, sizes, scale: k) <= area.height
        }
        var scale: CGFloat = 1
        if !fits(1) {
            var lo: CGFloat = 0.02, hi: CGFloat = 1
            for _ in 0..<22 {
                let mid = (lo + hi) / 2
                if fits(mid) { lo = mid } else { hi = mid }
            }
            scale = lo
        }
        let packed = rows(sizes, scale: scale, width: area.width) ?? [Array(sizes.indices)]
        var top = area.midY + height(packed, sizes, scale: scale) / 2
        var result = [CGRect](repeating: .zero, count: sizes.count)
        for row in packed {
            let rowHeight = (row.map { sizes[$0].height }.max() ?? 0) * scale
            let rowWidth = row.reduce(0) { $0 + sizes[$1].width * scale } + spacing * CGFloat(row.count - 1)
            var x = area.midX - rowWidth / 2
            // 下揃えにしてアイコンと名前の高さをそろえる
            let bottom = top - rowHeight
            for i in row {
                let w = sizes[i].width * scale, h = sizes[i].height * scale
                result[i] = CGRect(x: x, y: bottom, width: w, height: h).integral
                x += w + spacing
            }
            top = bottom - labelSpace - rowSpacing
        }
        return result
    }

    private static func shelf(_ sizes: [CGSize], width: CGFloat) -> [CGRect] {
        guard !sizes.isEmpty else { return [] }
        let h = shelfThumbHeight, gap: CGFloat = 24
        var items = sizes.map { s -> CGSize in
            guard s.width > 1, s.height > 1 else { return CGSize(width: h * 1.25, height: h) }
            let k = min(h / s.height, 140 / s.width)
            return CGSize(width: s.width * k, height: s.height * k)
        }
        let available = width
        var total = items.reduce(0) { $0 + $1.width } + gap * CGFloat(items.count - 1)
        if total > available {
            let k = (available - gap * CGFloat(items.count - 1)) / (total - gap * CGFloat(items.count - 1))
            items = items.map { CGSize(width: $0.width * k, height: $0.height * k) }
            total = available
        }
        var x = (width - total) / 2
        return items.map { s in
            defer { x += s.width + gap }
            return CGRect(x: x, y: shelfLabelSpace, width: s.width, height: s.height).integral
        }
    }
}
