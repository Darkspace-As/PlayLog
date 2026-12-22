import SwiftUI
import UIKit
import ImageIO

/// Public game artwork only; never cache account pages or credentials.
/// URLSession observes HTTP cache directives and a bounded cache may be reclaimed by iOS.
final class PublicArtworkSession: NSObject, URLSessionTaskDelegate {
    static let shared=PublicArtworkSession()
    static func allows(_ url:URL) -> Bool {
        let hosts:Set<String> = ["cdn.cloudflare.steamstatic.com","cdn.akamai.steamstatic.com","cdn.fastly.steamstatic.com","shared.akamai.steamstatic.com","shared.fastly.steamstatic.com","shared.cloudflare.steamstatic.com","steamcdn-a.akamaihd.net","images.igdb.com"]
        let domains=["gog-statics.com","epicgames.com","unrealengine.com","psnprofiles.com","playstation.net","xboxlive.com","xbox.com","microsoft.com","nintendo.com","nintendo.net","nintendo.co.jp","steamstatic.com","steamusercontent.com"]
        let host=url.host?.lowercased() ?? ""
        return url.scheme=="https" && url.user==nil && url.password==nil && (url.port==nil || url.port==443) && (hosts.contains(host) || domains.contains { host.hasSuffix("."+$0) })
    }
    private var session:URLSession!
    private override init() {
        super.init()
        let config=URLSessionConfiguration.default
        config.urlCache=URLCache(memoryCapacity:12*1024*1024,diskCapacity:64*1024*1024,directory:URL.cachesDirectory.appending(path:"playlog-public-artwork"))
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil
        config.httpMaximumConnectionsPerHost=5
        config.timeoutIntervalForRequest=8;config.timeoutIntervalForResource=15
        session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(request.url.map(Self.allows)==true ? request:nil)
    }
    static func offlineCopy(_ request:URLRequest,cache:URLCache?) -> CachedURLResponse? {
        guard let url=request.url,allows(url),url.query==nil,
              let stored=cache?.cachedResponse(for:request),
              let http=stored.response as? HTTPURLResponse,http.statusCode==200,
              let final=http.url,allows(final),final.query==nil,
              http.mimeType?.hasPrefix("image/")==true else {return nil}
        let policy=(http.value(forHTTPHeaderField:"Cache-Control") ?? "").lowercased()
        guard !["no-store","no-cache","must-revalidate","private"].contains(where:{policy.contains($0)}) else {return nil}
        return stored
    }
    func image(_ url:URL, resolution:ArtworkResolution = .display, reload:Bool = false) async throws -> UIImage {
        guard Self.allows(url) else {throw SyncProblem.rejected}
        let policy: URLRequest.CachePolicy = reload ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
        let request=URLRequest(url:url,cachePolicy:policy)
        let data:Data,response:URLResponse
        do {
            (data,response)=try await session.data(for:request)
        } catch let error as URLError {
            guard [.notConnectedToInternet,.networkConnectionLost,.timedOut,.cannotFindHost,.cannotConnectToHost,.dnsLookupFailed].contains(error.code),
                  let copy=Self.offlineCopy(URLRequest(url:url),cache:session.configuration.urlCache) else {throw error}
            data=copy.data
            response=copy.response
        }
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              let final=http.url,Self.allows(final),http.mimeType?.hasPrefix("image/")==true,data.count<=8*1024*1024,
              let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:resolution.rawValue] as CFDictionary) else {throw SyncProblem.rejected}
        return UIImage(cgImage:image)
    }
}
/// Small cards decode fewer pixels; a cached thumbnail never substitutes for
/// a requested large image. The underlying bounded HTTP cache stays shared.
enum ArtworkResolution:Int,Hashable {case thumbnail=384,display=768,hero=1200}
struct ArtworkKey:Hashable {
    let url:URL
    let resolution:ArtworkResolution
    var cacheKey:NSString {("\(resolution.rawValue)|"+url.absoluteString) as NSString}
}
/// Share in-flight work across the carousel, thumbnails and game detail.
@MainActor final class ArtworkPool {
    static let shared=ArtworkPool()
    private var jobs=[ArtworkKey:Task<UIImage,Error>]()
    private let misses=NSCache<NSURL,NSDate>()
    private let memory=NSCache<NSString,UIImage>()
    init() {
        memory.totalCostLimit=36*1024*1024
        misses.countLimit=512
    }
    func cached(_ url:URL,resolution:ArtworkResolution = .display)->UIImage? {memory.object(forKey:ArtworkKey(url:url,resolution:resolution).cacheKey)}
    static func mayAttempt(failed:Date, retry:Date, now:Date) -> Bool {
        retry > failed || now.timeIntervalSince(failed) >= 45
    }

    func fetch(_ url:URL, retry:Date = .distantPast, resolution:ArtworkResolution = .display) async throws -> UIImage {
        let key=ArtworkKey(url:url,resolution:resolution)
        if let image=cached(url,resolution:resolution) {return image}
        if let job=jobs[key] {return try await job.value}
        let failed = misses.object(forKey:url as NSURL) as Date?
        if let failed, !Self.mayAttempt(failed:failed,retry:retry,now:Date()) { throw SyncProblem.rejected }
        let task=Task {try await PublicArtworkSession.shared.image(url,resolution:resolution,reload:failed != nil)}
        jobs[key]=task
        defer {jobs[key]=nil}
        do {
            let image=try await task.value
            misses.removeObject(forKey:url as NSURL)
            memory.setObject(image,forKey:key.cacheKey,cost:image.cgImage.map{$0.bytesPerRow*$0.height} ?? Int(image.size.width*image.size.height)*4)
            return image
        } catch {
            misses.setObject(Date() as NSDate,forKey:url as NSURL)
            throw error
        }
    }
}

enum ArtShape {case poster,wide,hero}
enum GameImages {
    static func steamID(_ source:String)->Int? {
        guard let url=URL(string:source),PublicArtworkSession.allows(url),url.host?.hasSuffix(".steamstatic.com")==true else {return nil}
        let parts=url.pathComponents
        guard let i=parts.firstIndex(of:"apps"),parts.indices.contains(i+1) else {return nil}
        return Int(parts[i+1])
    }
    static func sources(_ address:String,steam:Int?,shape:ArtShape,extra:URL?=nil)->[URL] {
        var list=[URL]()
        func add(_ url:URL?) {
            guard let url,url.scheme=="https",url.user==nil,url.password==nil,!list.contains(url) else {return}
            list.append(url)
        }
        let derived=steamID(address)
        // A stale cover for a different Steam product must not outrank the
        // explicit AppID. Non-Steam metadata may intentionally use a matched
        // Steam image; only reject when both identities are explicitly known.
        let supplied=(steam != nil && derived != nil && steam != derived) ? nil:URL(string:address)
        if let id=steam ?? derived,id>0,id<=Int(UInt32.max) {
            let base="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(id)/"
            let legacy="https://cdn.akamai.steamstatic.com/steam/apps/\(id)/"
            let preferred=shape == .hero ? "library_hero.jpg" : shape == .poster ? "library_600x900.jpg" : "header.jpg"
            if supplied?.host=="cdn.cloudflare.steamstatic.com" {add(URL(string:base+preferred))}
            if derived==nil || address.contains(preferred) || (shape == .wide && !address.contains("600x900") && !address.contains("library_hero")) {add(supplied)}
            // Modern Steam artwork often has a versioned hash directory.
            // A sibling asset may be available there even if the bare URL 404s.
            if let supplied,derived==id,supplied.query==nil,
               supplied.pathComponents.contains("apps"),
               ["header.jpg","library_600x900.jpg","library_hero.jpg","capsule_184x69.jpg","capsule_616x353.jpg"].contains(supplied.lastPathComponent) {
                add(supplied.deletingLastPathComponent().appendingPathComponent(preferred))
            }
            add(URL(string:base+preferred))
            add(URL(string:legacy+preferred))
            add(supplied)
            add(URL(string:base+"header.jpg"))
            add(URL(string:legacy+"header.jpg"))
        } else {
            add(supplied)
            if let url=supplied,url.host?.hasSuffix(".gog-statics.com")==true,url.pathExtension.isEmpty {add(url.appendingPathExtension("jpg"))}
        }
        add(extra)
        return list
    }
}

private struct ArtworkRetryKey: EnvironmentKey {
    static let defaultValue = Date.distantPast
}
extension EnvironmentValues {
    var artworkRetry: Date {
        get { self[ArtworkRetryKey.self] }
        set { self[ArtworkRetryKey.self] = newValue }
    }
}
private struct ArtworkRequest: Hashable {
    let paths: [URL]
    let retry: Date
    let resolution:ArtworkResolution
}

struct PublicArtwork<Placeholder:View>: View {
    @Environment(\.artworkRetry) private var retry
    var url:URL?
    var fallback:URL?=nil
    var fit:Bool=false
    var alternatives:[URL]=[]
    var resolution:ArtworkResolution = .display
    @ViewBuilder var placeholder:()->Placeholder
    @State private var loaded:(URL,ArtworkResolution,UIImage)?
    private var paths:[URL] {
        ([url].compactMap{$0}+alternatives+[fallback].compactMap{$0}).filter{$0.scheme=="https" && $0.user==nil && $0.password==nil}
    }
    private func rendered(_ image:UIImage)->some View {
        Image(uiImage:image).resizable().aspectRatio(contentMode:fit ? .fit:.fill)
    }
    var body:some View {
        let choices=paths
        Group {
            if let loaded,choices.contains(loaded.0),loaded.1==resolution {rendered(loaded.2)}
            else if let ready=choices.lazy.compactMap({ ArtworkPool.shared.cached($0,resolution:resolution) }).first {rendered(ready)}
            else if let first=choices.first,!choices.contains(where:PublicArtworkSession.allows) {
                AsyncImage(url:first) { phase in
                    if let image=phase.image {image.resizable().aspectRatio(contentMode:fit ? .fit:.fill)}
                    else {placeholder()}
                }
                .id(retry)
            } else {placeholder()}
        }.task(id:ArtworkRequest(paths:choices,retry:retry,resolution:resolution)) {
            if let loaded,loaded.0 == choices.first,loaded.1==resolution {return}
            if retry == .distantPast, let loaded,choices.contains(loaded.0),loaded.1==resolution {return}
            if let loaded, !choices.contains(loaded.0) || loaded.1 != resolution {self.loaded=nil}
            for candidate in choices where PublicArtworkSession.allows(candidate) {
                guard !Task.isCancelled else {return}
                if let picture=try? await ArtworkPool.shared.fetch(candidate,retry:retry,resolution:resolution),!Task.isCancelled {
                    loaded=(candidate,resolution,picture);return
                }
            }
        }
    }
}

/// Local illustration remains readable when providers have no matching art.
struct GamePrint:View {
    let title:String
    var body:some View {
        let seed=title.utf8.reduce(0){($0*31+Int($1))%360}
        let hue=Double(seed)/360
        Canvas { context,size in
            let w=size.width,h=size.height
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:[
                Color(hue:hue,saturation:0.65,brightness:0.92),Color(hue:(hue+0.14).truncatingRemainder(dividingBy:1),saturation:0.84,brightness:0.36)
            ]),startPoint:.zero,endPoint:CGPoint(x:w,y:h)))
            let r=min(w,h)*0.36
            context.fill(Path(ellipseIn:CGRect(x:w*0.64,y:h*0.12,width:r,height:r)),with:.color(.white.opacity(0.58)))
            for depth in 0..<3 {
                var ridge=Path()
                ridge.move(to:CGPoint(x:0,y:h))
                for i in 0...14 {
                    let height=0.38+Double(depth)*0.16+sin(Double(seed+i*11+depth)*0.72)*0.13
                    ridge.addLine(to:CGPoint(x:w*CGFloat(i)/14,y:h*CGFloat(height)))
                }
                ridge.addLine(to:CGPoint(x:w,y:h));ridge.closeSubpath()
                context.fill(ridge,with:.color(.black.opacity(0.19+Double(depth)*0.12)))
            }
        }.overlay {
            Text(title).multilineTextAlignment(.center).font(.subheadline.bold()).foregroundStyle(.white)
                .lineLimit(3).minimumScaleFactor(0.72).shadow(radius:3).padding(6)
        }
    }
}
struct GameCover:View {
    let title:String
    var source:String=""
    var steam:Int?=nil
    var shape:ArtShape = .wide
    var extra:URL?=nil
    var resolution:ArtworkResolution?=nil
    var body:some View {
        let paths=GameImages.sources(source,steam:steam,shape:shape,extra:extra)
        Color.clear.overlay {
            PublicArtwork(url:paths.first,alternatives:Array(paths.dropFirst()),resolution:resolution ?? (shape == .hero ? .hero:.display)) {GamePrint(title:shape == .hero ? "" : title)}
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
