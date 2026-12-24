let firstPage = """
<a class="search_result_row" data-ds-appid="730"><span class="title">Counter-Strike 2</span><div class="discount_final_price">免费</div></a>
<a class="search_result_row" data-ds-appid="40"><span class="title">A &amp; B</span></a>
"""
let sample = try StoreSearch.parse(firstPage,start:0,total:30)
precondition(sample.hits.count==2 && sample.hits.last?.name=="A & B" && sample.next==2)
let last = try StoreSearch.parse(firstPage,start:28,total:30)
precondition(last.next==nil)
precondition(StoreSearch.score("ELDEN RING",query:"老头环")==100)
precondition(StoreSearch.score("Counter-Strike 2",query:"ＣＳ２")==100)
precondition(StoreSearch.score("Hollow Knight",query:"hlkn")>0)
precondition(StoreSearch.score("Portal",query:"hlkn")==0)
do { _ = try StoreSearch.parse("<html></html>",start:0,total:2);fatalError("invalid page") }
catch StoreSearch.Issue.format {}
print("Search contract passed")
let illustrated=try StoreSearch.parse(#"<a class="search_result_row" data-ds-appid="730" data-discount="40"><img src="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/730/abc/capsule_sm_120.jpg?t=1"><span class="title">CS2</span></a>"#,start:0,total:1)
precondition(illustrated.hits[0].image?.contains("/abc/")==true && illustrated.hits[0].discount==40)

let exactHits = [StoreSearch.Hit(id:11,name:"Example Game",price:nil),StoreSearch.Hit(id:12,name:"Example Game DLC",price:nil)]
precondition(StoreSearch.exactMatch("Example Game",hits:exactHits)?.id==11)
precondition(StoreSearch.exactMatch("Example",hits:exactHits)==nil)
precondition(StoreSearch.exactMatch("Example Game",hits:exactHits+[.init(id:13,name:"Example Game",price:nil)])==nil)
let filtered = try StoreSearch.parse(#"<a class="search_result_row" data-ds-appid="11"><span class="title">Example</span><div class="col search_released">2022 年 3 月 1 日</div><span class="search_review_summary positive" data-tooltip-html="92% 的用户好评"></span></a>"#,start:0,total:1)
precondition(filtered.hits.first?.year==2022 && filtered.hits.first?.positivePercent==92)
let punctuated=[StoreSearch.Hit(id:31,name:"Example: Game™",price:nil),StoreSearch.Hit(id:32,name:"Example Game",price:nil)]
precondition(StoreSearch.exactMatch("ＥＸＡＭＰＬＥ: game",hits:punctuated)?.id==31)
precondition(StoreSearch.exactMatch("Example Game",hits:punctuated)?.id==32)
precondition(StoreSearch.exactMatch("Example: Game Deluxe",hits:punctuated)==nil)
precondition(StoreSearch.exactMatch("Example: Game",hits:punctuated+[.init(id:33,name:"Example: Game®",price:nil)])==nil)
precondition(StoreSearch.exactMatch("Player’s Game — Edition",hits:[.init(id:34,name:"Player's Game - Edition",price:nil)])?.id==34)
precondition(StoreSearch.exactMatch("Player’s Game — Edition",hits:[.init(id:34,name:"Player's Game",price:nil)])==nil)
print("Conservative catalogue matching: punctuation, editions, trademarks and ambiguity")

let unrelated=try StoreSearch.parse(#"<a class="search_result_row" data-ds-appid="12"><span class="title">No review</span><span data-tooltip-html="90% off"></span></a>"#,start:0,total:1)
precondition(unrelated.hits.first?.positivePercent==nil)

let epicOG = #"<meta content='Example Game | Epic Games Store' property='og:title'><meta property="og:image" content="https://cdn1.epicgames.com/sample.jpg?width=600&amp;height=900">"#
precondition(StoreSearch.epicImage(in:epicOG,title:"Example Game")=="https://cdn1.epicgames.com/sample.jpg")
precondition(StoreSearch.epicImage(in:epicOG,title:"Example Game Deluxe")==nil)
precondition(StoreSearch.epicImage(in:epicOG.replacingOccurrences(of:"cdn1.epicgames.com",with:"cdn1.epicgames.com.example.org"),title:"Example Game")==nil)
precondition(StoreSearch.epicImage(in:epicOG+#"<meta property="og:image" content="https://cdn1.epicgames.com/other.jpg">"#,title:"Example Game")==nil)
print("Epic product page artwork validation passed")

precondition(StoreSearch.nonemptyQuery("  \n ")==nil)
precondition(StoreSearch.nonemptyQuery("  Example  ")=="Example")
let tagged=try StoreSearch.parse(#"<a class="search_result_row" data-ds-appid="55" data-ds-tagids="[19,21,999999,19]"><span class="title">Tags</span></a>"#,start:0,total:1)
precondition(tagged.hits.first?.tags==["动作","冒险"])
precondition(sample.hits.first?.tags.isEmpty==true)
let publicRows = """
<div class="achieveRow"><div class="achieveImg"><img src="https://cdn.cloudflare.steamstatic.com/steamcommunity/public/images/apps/55/a.jpg"></div>
<div class="achievePercent">42.1%</div><div class="achieveTxt"><h3>First &amp; second</h3><h5>Public description</h5></div></div>
<div class="achieveRow"><img src="https://steamstatic.com.invalid/apps/55/b.jpg"><div class="achievePercent">120%</div><div class="achieveTxt"><h3>Second</h3></div></div>
<div class="achieveRow"><img src="https://cdn.cloudflare.steamstatic.com/steamcommunity/public/images/apps/99/c.jpg"><div class="achievePercent">0%</div><div class="achieveTxt"><h3>Third</h3></div></div>
"""
let publicAchievement=try StoreSearch.parseAchievements(publicRows,appID:55)
precondition(publicAchievement.count==3 && publicAchievement[0].name=="First & second")
precondition(publicAchievement[0].percent==42.1 && publicAchievement[0].icon != nil)
precondition(publicAchievement[1].percent==nil && publicAchievement[1].icon==nil)
precondition(publicAchievement[2].percent==0 && publicAchievement[2].icon==nil)
do { _=try StoreSearch.parseAchievements("<h3>Login</h3>",appID:55);fatalError("unknown page must not be empty success") }
catch StoreSearch.Issue.format {}
print("V4-04 search empty, explicit Steam tags and public achievement catalogue")

do {
    let products = [
        StoreSearch.Hit(id: 2, name: "Example Deluxe", price: nil),
        StoreSearch.Hit(id: 1, name: "Example", price: nil),
        StoreSearch.Hit(id: 2, name: "Example", price: nil),
        StoreSearch.Hit(id: 3, name: "ELDEN RING", price: nil),
        StoreSearch.Hit(id: 0, name: "Example", price: nil)
    ]
    precondition(StoreSearch.localMatches(products, query: " Example ").map(\.id) == [1, 2])
    precondition(StoreSearch.localMatches(products, query: "老头环").first?.id == 3)
    precondition(StoreSearch.localMatches(products, query: "2").map(\.id) == [2])
    precondition(StoreSearch.localMatches(products, query: "   ").isEmpty)
    do { _ = try StoreSearch.parse(firstPage, start: Int.max, total: Int.max); fatalError("cursor overflow") }
    catch StoreSearch.Issue.format {}
    print("PASS: offline Steam product ID, alias, stable ranking, duplicate ownership and cursor bounds")
}
