@testable import MetalUI
import MetalUIMarkdown
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// What a Markdown table costs (`BM-T`, record 540). Element requests are pinned exactly. No absolute allocation pin:
// CI's macOS reads other counts than the Mac it would be measured on. A headed table's allocations are compared in the
// same process with `MasterMarkdownTable`, a copy of the view as it was before `BM-T` (no empty-header path); with
// `origin/master`'s `MarkdownTable.swift` in the build the two read the same (record 540).

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

private typealias Cost = (idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int)

private func reply(headed: Bool) -> String {
    let header = headed ? "| name | n | note |" : "|   |   |   |"
    return header + "\n|:--|--:|:-:|\n| r1 | 1 | one |\n| r2 | 2 | two |\n| r3 | 3 | three |\n| r4 | 4 | still"
}

@MainActor private func measureCost(headed: Bool) throws -> Cost {
    #if canImport(Darwin)
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: reply(headed: headed))])
    let window = try markdownTranscript(model)
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    model.documents[0].append(" streaming")
    window.window.setNeedsRedraw()
    let token = try #require(countAllocations { window.tick() })
    return (idleRequests, idle, window.lastFrameWork.elementRequests, token)
    #else
    return (0, 0, 0, 0)
    #endif
}

/// The least of three fresh windows, field by field (record 509).
@MainActor private func leastCost(headed: Bool) throws -> Cost {
    var least = try measureCost(headed: headed)
    for _ in 1..<3 {
        let next = try measureCost(headed: headed)
        #expect(next.idleRequests == least.idleRequests && next.tokenRequests == least.tokenRequests, "\(next) \(least)")
        least.idleAllocations = min(least.idleAllocations, next.idleAllocations)
        least.tokenAllocations = min(least.tokenAllocations, next.tokenAllocations)
    }
    return least
}

/// A four-row, three-column table: its idle frame and a token streamed into its last cell.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aMarkdownTableCostsWhatItDid() throws {
    #if canImport(Darwin)
    let full = try leastCost(headed: true)
    let bare = try leastCost(headed: false)
    #expect(bare.idleRequests == 1 && bare.tokenRequests == 32, "\(bare)")
    #expect(full.idleRequests == 1 && full.tokenRequests == 39, "\(full)")
    #expect(bare.idleAllocations < full.idleAllocations, "idle \(bare) \(full)")
    #expect(bare.tokenAllocations < full.tokenAllocations, "token \(bare) \(full)")
    #endif
}

/// `MarkdownTable`'s body as `origin/master` wrote it, before `BM-T`: the control for the headed table's cost.
private struct MasterMarkdownTable: Component, ProposalElementGroup, @MainActor Equatable {
    let alignments: [MarkdownTableAlignment]
    let header: [String]
    let rows: [[String]]
    let theme: MarkdownTheme

    var content: some ProposalElementGroup {
        let theme = theme, alignments = alignments, header = header, rows = rows
        func column(_ index: Int) -> HorizontalAlignment {
            index < alignments.count ? MarkdownTable.alignment(alignments[index]) : .leading
        }
        let scrolls = theme.tableScrolls
        let grid = Grid(alignment: .topLeading, horizontalSpacing: theme.tableColumnSpacing,
                        verticalSpacing: theme.tableRowSpacing) {
            GridRow {
                ForEach(Array(header.indices), id: \.self) { index in
                    MarkdownInlineLowering.text(header[index], theme: theme, font: theme.bodyFont, weight: .bold)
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

    static func == (l: MasterMarkdownTable, r: MasterMarkdownTable) -> Bool {
        l.alignments == r.alignments && l.header == r.header && l.rows == r.rows && l.theme == r.theme
    }
}

@Observable private final class LastCell { var text = "still" }

private func cells(_ last: String) -> [[String]] {
    [["r1", "1", "one"], ["r2", "2", "two"], ["r3", "3", "three"], ["r4", "4", last]]
}

private let tableAlignments: [MarkdownTableAlignment] = [.left, .right, .center]

@MainActor private func measureTable(master: Bool) throws -> Cost {
    #if canImport(Darwin)
    let cell = LastCell()
    let theme = MarkdownTheme()
    let header = ["name", "n", "note"]
    let window: TestWindow
    if master {
        window = try TestWindow(size: sz(420, 500), textSystem: harnessTextSystem) {
            VStack { MasterMarkdownTable(alignments: tableAlignments, header: header, rows: cells(cell.text), theme: theme) }
        }
    } else {
        window = try TestWindow(size: sz(420, 500), textSystem: harnessTextSystem) {
            VStack { MarkdownTable(alignments: tableAlignments, header: header, rows: cells(cell.text), theme: theme) }
        }
    }
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    cell.text += " streaming"
    window.window.setNeedsRedraw()
    let token = try #require(countAllocations { window.tick() })
    return (idleRequests, idle, window.lastFrameWork.elementRequests, token)
    #else
    return (0, 0, 0, 0)
    #endif
}

@MainActor private func leastTable(master: Bool) throws -> Cost {
    var least = try measureTable(master: master)
    for _ in 1..<3 {
        let next = try measureTable(master: master)
        #expect(next.idleRequests == least.idleRequests && next.tokenRequests == least.tokenRequests, "\(next) \(least)")
        least.idleAllocations = min(least.idleAllocations, next.idleAllocations)
        least.tokenAllocations = min(least.tokenAllocations, next.tokenAllocations)
    }
    return least
}

/// The headed table against master's view in one process: the same requests and the same allocations, idle and on the token
/// frame that rebuilds it. The line it prints is how CI's log records the numbers (record 540).
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor
func aMarkdownTableCostsWhatItDidAgainstMastersView() throws {
    #if canImport(Darwin)
    let control = try leastTable(master: true)
    let branch = try leastTable(master: false)
    print("TABLECOST control \(control) branch \(branch)")
    #expect(branch.idleRequests == control.idleRequests && branch.tokenRequests == control.tokenRequests, "\(branch) \(control)")
    #expect(branch.idleAllocations == control.idleAllocations, "idle \(branch) \(control)")
    #expect(branch.tokenAllocations == control.tokenAllocations, "token \(branch) \(control)")
    #endif
}
