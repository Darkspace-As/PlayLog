#if os(iOS)
import SwiftUI
import UIKit
import BookLogCore

@MainActor struct CharacterNetworkPage: View {
    let generation: Int
    let load: @MainActor () async throws -> CharacterNetwork
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var network: CharacterNetwork?
    @State private var focusID: String?
    @State private var failed = false
    @State private var retry = 0
    @State private var visibleLimit = 6

    private var neighborhood: CharacterNeighborhood? {
        guard let network, let focusID else { return nil }
        return try? network.neighborhood(focusID: focusID, limit: visibleLimit)
    }
    var body: some View {
        List {
            if let network, let neighborhood {
                Section {
                    NavigationLink {
                        CharacterFocusPicker(network: network, focusID: $focusID)
                    } label: {
                        LabeledContent("中心人物", value: neighborhood.center.name)
                    }
                }
                if !dynamicType.isAccessibilitySize && !neighborhood.neighbors.isEmpty {
                    Section {
                        CharacterDiagram(neighborhood: neighborhood) { focusID = $0; visibleLimit = 6 }
                            .frame(height: 300)
                            // The adjacent text list offers the same interactions for VoiceOver.
                            .accessibilityHidden(true)
                    }
                }
                Section("直接关联") {
                    ForEach(neighborhood.neighbors) { neighbor in
                        NavigationLink {
                            CharacterConnectionDetail(center: neighborhood.center, neighbor: neighbor)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(neighbor.person.name).font(.headline)
                                if let alias = neighbor.person.aliases, !alias.isEmpty { Text(alias).font(.caption).foregroundStyle(.secondary) }
                                Text("\(neighbor.edges.count) 条关系").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button { focusID = neighbor.id; visibleLimit = 6 } label: { Label("设为中心", systemImage: "scope") }.tint(.accentColor)
                        }
                        .accessibilityAction(named: Text("设为中心")) { focusID = neighbor.id; visibleLimit = 6 }
                    }
                    if neighborhood.neighbors.isEmpty { Text("暂无直接关系").foregroundStyle(.secondary) }
                    if neighborhood.remainingNeighborCount > 0 {
                        if visibleLimit < 12 { Button("显示更多关联") { visibleLimit = 12 } }
                        Text("另有 \(neighborhood.remainingNeighborCount) 位关联人物").font(.caption).foregroundStyle(.secondary)
                        NavigationLink("全部直接关联") {
                            AllCharacterConnections(network: network, center: neighborhood.center, focusID: $focusID)
                        }
                    }
                }
                if !neighborhood.selfEdges.isEmpty {
                    Section("自身关系") { ForEach(neighborhood.selfEdges) { edge in RelationDescription(edge: edge, from: neighborhood.center.name, to: neighborhood.center.name) } }
                }
                if network.unresolvedCount > 0 { Section { LabeledContent("未解析关系", value: String(network.unresolvedCount)) }.foregroundStyle(.secondary) }
            } else if failed {
                ContentUnavailableView("读取失败", systemImage: "exclamationmark.circle")
                Button("重试") { retry += 1 }
            } else if network != nil {
                ContentUnavailableView("暂无人物", systemImage: "person.2")
            } else { ProgressView().frame(maxWidth: .infinity) }
        }
        .navigationTitle("人物关系图")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: "\(generation)|\(retry)") {
            failed = false
            do {
                let next = try await load()
                try Task.checkCancellation()
                network = next
                if let focusID, next.people.contains(where: { $0.id == focusID }) {} else { focusID = next.people.first?.id }
            } catch { if !Task.isCancelled { network = nil; failed = true } }
        }
        .onChange(of: focusID) { _, _ in visibleLimit = 6 }
    }
}

private struct CharacterDiagram: View {
    let neighborhood: CharacterNeighborhood
    let onFocus: (String) -> Void
    // A fixed upper bound of six radial nodes keeps the diagram readable on small phones.
    private var nodes: [CharacterNeighbor] { Array(neighborhood.neighbors.prefix(6)) }
    private func point(_ index: Int, in size: CGSize) -> CGPoint {
        let theta = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(max(1, nodes.count))
        let rx = max(0, size.width / 2 - 49), ry = max(0, size.height / 2 - 38)
        return CGPoint(x: size.width/2 + CGFloat(cos(theta))*rx, y: size.height/2 + CGFloat(sin(theta))*ry)
    }
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width/2, y: size.height/2)
            ZStack {
                Path { path in
                    for i in nodes.indices { path.move(to: center); path.addLine(to: point(i, in: size)) }
                }.stroke(Color.secondary.opacity(0.48), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                Text(neighborhood.center.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .padding(8).frame(width: 86, height: 70)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentColor.opacity(0.7)) }
                    .position(center)
                ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                    Button { onFocus(node.id) } label: {
                        VStack(spacing: 4) {
                            Text(node.person.name).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                            Text("\(node.edges.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }.padding(5).frame(width: 86, height: 62)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.25)) }
                    }.buttonStyle(.plain).position(point(index, in: size))
                }
            }
        }
    }
}

private struct CharacterFocusPicker: View {
    let network: CharacterNetwork
    @Binding var focusID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        List(network.people(matching: query)) { person in
            Button { focusID = person.id; dismiss() } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(person.name).foregroundStyle(.primary)
                        if let alias = person.aliases, !alias.isEmpty { Text(alias).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if focusID == person.id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                }
            }
        }
        .searchable(text: $query, prompt: "人物姓名、别名")
        .navigationTitle("选择人物").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
    }
}
private struct CharacterConnectionDetail: View {
    let center: NovelCharacter
    let neighbor: CharacterNeighbor
    var body: some View {
        List {
            Section("人物") {
                Text(neighbor.person.name).font(.headline)
                if let alias = neighbor.person.aliases, !alias.isEmpty { LabeledContent("别名", value: alias) }
                if let comment = neighbor.person.comment, !comment.isEmpty { Text(comment).textSelection(.enabled) }
            }
            Section("关系") {
                ForEach(neighbor.edges) { edge in
                    RelationDescription(edge: edge, from: edge.fromID == center.id ? center.name : neighbor.person.name, to: edge.toID == center.id ? center.name : neighbor.person.name)
                }
            }
        }.navigationTitle("关系详情").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
    }
}
private struct RelationDescription: View {
    let edge: CharacterEdge
    let from: String
    let to: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let kind = edge.kind, !kind.isEmpty { Text(kind).font(.headline) }
            Text("\(from) → \(to)").font(.subheadline)
            if let comment = edge.comment, !comment.isEmpty { Text(comment).font(.body).textSelection(.enabled) }
        }
    }
}
private struct AllCharacterConnections: View {
    let network: CharacterNetwork
    let center: NovelCharacter
    @Binding var focusID: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        // This full list is separate from the deliberately bounded graph.
        let related = Set(network.edges.compactMap { edge -> String? in
            if edge.fromID == center.id && edge.toID != center.id { return edge.toID }
            if edge.toID == center.id && edge.fromID != center.id { return edge.fromID }
            return nil
        })
        List(network.people.filter { related.contains($0.id) }) { person in
            Button { focusID = person.id; dismiss() } label: {
                VStack(alignment: .leading) {
                    Text(person.name).foregroundStyle(.primary)
                    if let alias = person.aliases, !alias.isEmpty { Text(alias).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.navigationTitle("全部直接关联").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
    }
}
#endif
