import MetalUICore
import MetalUIMarkdown

/// A GFM table: a `Grid`, columns aligned by the delimiter row, in a horizontal scroller only when the theme asks
/// (`BM-E`, `BM-H`).
///
/// The header's cells are bold. A full-width rule follows the header and every body row but the last. Cell text
/// wraps in a table that does not scroll; in one that does it stays whole and the table scrolls sideways.
///
/// A header whose cells are all empty is how GFM spells a table without one, so it draws no header row and no header
/// rule (`BM-T`). GitHub draws an empty header band there; MetalUI departs from it on purpose.
struct MarkdownTable: Component, ProposalElementGroup, @MainActor Equatable {
    let alignments: [MarkdownTableAlignment]
    let header: [String]
    let rows: [[String]]
    let theme: MarkdownTheme

    /// The horizontal alignment a delimiter cell asks for.
    static func alignment(_ alignment: MarkdownTableAlignment) -> HorizontalAlignment {
        switch alignment {
        case .none, .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }

    var content: some ProposalElementGroup {
        // Without a header the first body row takes the leading `GridRow` slot, so the view types do not change
        // with or without a header (`BM-T`). With no body rows that slot is empty, which is no row.
        // A `while` loop: `contains(where:)` cost a debug build two allocations on every evaluation of this body.
        var filled = 0
        while filled < self.header.count, self.header[filled].isEmpty { filled += 1 }
        let headless = filled == self.header.count
        let theme = theme, alignments = alignments
        let header = headless ? self.rows.first ?? [] : self.header
        let rows = headless ? Array(self.rows.dropFirst()) : self.rows
        let headerWeight: Font.Weight? = headless ? nil : .bold
        func column(_ index: Int) -> HorizontalAlignment {
            index < alignments.count ? Self.alignment(alignments[index]) : .leading
        }
        let scrolls = theme.tableScrolls
        let grid = Grid(alignment: .topLeading, horizontalSpacing: theme.tableColumnSpacing,
                        verticalSpacing: theme.tableRowSpacing) {
            GridRow {
                ForEach(Array(header.indices), id: \.self) { index in
                    MarkdownInlineLowering.text(header[index], theme: theme, font: theme.bodyFont, weight: headerWeight)
                        .gridColumnAlignment(column(index))
                }
            }
            ForEach(Array(rows.indices), id: \.self) { row in
                MarkdownTableRule(color: theme.tableRule)
                GridRow {
                    ForEach(Array(rows[row].indices), id: \.self) { index in
                        MarkdownInlineLowering.text(rows[row][index], theme: theme, font: theme.bodyFont)
                                .gridColumnAlignment(column(index))
                    }
                }
            }
        }
        return VStack(alignment: .leading, spacing: Pixels(0)) {
            if scrolls {
                ProposalScrollView(.horizontal) { grid }
            } else {
                grid
            }
        }
    }

    static func == (l: MarkdownTable, r: MarkdownTable) -> Bool {
        l.alignments == r.alignments && l.header == r.header && l.rows == r.rows && l.theme == r.theme
    }
}

/// A one-point rule across a table.
struct MarkdownTableRule: Component, ProposalElementGroup, @MainActor Equatable {
    let color: Color

    var content: some ProposalElementGroup {
        color.frame(height: Pixels(1))
    }
}
