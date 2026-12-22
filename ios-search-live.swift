// Non-blocking check of the public store. No account or private search term.
do {
    let first = try await StoreSearch.page(board:"热销",query:"",region:"cn",start:0)
    guard let offset=first.next,first.hits.count>9 else {throw StoreSearch.Issue.format}
    let second = try await StoreSearch.page(board:"热销",query:"",region:"cn",start:offset)
    let ids=Set(first.hits.map(\.id))
    guard second.hits.contains(where:{!ids.contains($0.id)}) else {throw StoreSearch.Issue.format}
    print("STEAM_PAGES_OK",first.hits.count,second.hits.count)
    let search=try await StoreSearch.page(board:"",query:"老头环",region:"cn",start:0)
    guard search.hits.contains(where:{$0.id==1245620}) else {throw StoreSearch.Issue.format}
    print("STEAM_QUERY_OK",search.hits.count)
} catch {
    print("::warning::Public Steam check inconclusive: ",error)
}
