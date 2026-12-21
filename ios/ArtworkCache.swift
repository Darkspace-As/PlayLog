import SwiftUI
import UIKit
import ImageIO

/// Public game artwork only; never cache account pages or credentials.
/// URLSession observes HTTP cache directives and a bounded cache may be reclaimed by iOS.
private final class PublicArtworkSession: NSObject, URLSessionTaskDelegate {
    static let shared=PublicArtworkSession()
    static func allows(_ url:URL) -> Bool {
        let hosts:Set<String> = ["cdn.cloudflare.steamstatic.com","cdn.akamai.steamstatic.com","cdn.fastly.steamstatic.com","shared.akamai.steamstatic.com","shared.fastly.steamstatic.com","shared.cloudflare.steamstatic.com","steamcdn-a.akamaihd.net","images.igdb.com"]
        return url.scheme=="https" && url.user==nil && url.password==nil && (url.port==nil || url.port==443) && hosts.contains(url.host?.lowercased() ?? "")
    }
    private var session:URLSession!
    private override init() {
        super.init()
        let config=URLSessionConfiguration.default
        config.urlCache=URLCache(memoryCapacity:12*1024*1024,diskCapacity:64*1024*1024,directory:URL.cachesDirectory.appending(path:"playlog-public-artwork"))
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=15;config.timeoutIntervalForResource=25
        session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(request.url.map(Self.allows)==true ? request:nil)
    }
    func image(_ url:URL) async throws -> UIImage {
        guard Self.allows(url) else {throw SyncProblem.rejected}
        let (data,response)=try await session.data(from:url)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              http.mimeType?.hasPrefix("image/")==true,data.count<=8*1024*1024,
              let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1200] as CFDictionary) else {throw SyncProblem.rejected}
        return UIImage(cgImage:image)
    }
}
struct PublicArtwork<Placeholder:View>: View {
    var url:URL?
    var fallback:URL?=nil
    var fit:Bool=false
    @ViewBuilder var placeholder:()->Placeholder
    @State private var image:UIImage?
    private var target:String { (url?.absoluteString ?? "")+"|"+(fallback?.absoluteString ?? "") }
    private var chosen:URL? { url ?? fallback }
    var body:some View {
        Group {
            if let image {Image(uiImage:image).resizable().aspectRatio(contentMode:fit ? .fit:.fill)}
            else if let chosen,!PublicArtworkSession.allows(chosen),chosen.scheme=="https" {
                // Unrecognized providers use the ordinary loader, not our disk artwork cache.
                AsyncImage(url:chosen) { phase in
                    if let image=phase.image {image.resizable().aspectRatio(contentMode:fit ? .fit:.fill)}
                    else if phase.error != nil,let fallback,fallback != chosen,PublicArtworkSession.allows(fallback) {
                        CachedArtworkFallback(url:fallback,fit:fit,placeholder:placeholder)
                    } else {placeholder()}
                }
            } else { placeholder() }
        }.task(id:target) {
            image=nil
            guard let chosen,PublicArtworkSession.allows(chosen) else {return}
            do {
                let picture=try await PublicArtworkSession.shared.image(chosen)
                if !Task.isCancelled {image=picture}
            } catch {
                if !Task.isCancelled,let fallback,fallback != chosen,PublicArtworkSession.allows(fallback),
                   let picture=try? await PublicArtworkSession.shared.image(fallback),!Task.isCancelled {image=picture}

            }
        }
    }
}

private struct CachedArtworkFallback<Placeholder:View>:View {
    let url:URL
    let fit:Bool
    @ViewBuilder var placeholder:()->Placeholder
    @State private var image:UIImage?
    var body:some View {
        Group {
            if let image {Image(uiImage:image).resizable().aspectRatio(contentMode:fit ? .fit:.fill)}
            else {placeholder()}
        }.task(id:url) {image=nil;if let item=try? await PublicArtworkSession.shared.image(url),!Task.isCancelled {image=item}}
    }
}
