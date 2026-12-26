#if os(iOS)
import Foundation
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import UIKit
import BookLogCore

// Read only the selected file, limit compressed bytes and source dimensions,
// generate a small orientation-corrected thumbnail, and strip source metadata.
enum LocalCoverImage {
    static func preview(_ data:Data)->UIImage? {
        guard PersonalCover.valid(data),let source=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),let p=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],let width=p[kCGImagePropertyPixelWidth] as? Int,let height=p[kCGImagePropertyPixelHeight] as? Int,(1...768).contains(width),(1...768).contains(height),let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:768,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return nil}
        return UIImage(cgImage:image)
    }
    static func thumbnail(from url:URL)throws->Data {
        let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
        let input=try BoundedLocalFile.read(url,maxBytes:20*1024*1024);guard !input.isEmpty,let source=CGImageSourceCreateWithData(input as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],let w=properties[kCGImagePropertyPixelWidth] as? Int,let h=properties[kCGImagePropertyPixelHeight] as? Int,w>0,h>0,w<=16000,h<=16000,w<=100_000_000/h else{throw PersonalLibraryError.invalid}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true,kCGImageSourceThumbnailMaxPixelSize:768]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else{throw PersonalLibraryError.invalid}
        for quality in [0.85,0.65,0.45,0.25] {
            let result=NSMutableData();guard let destination=CGImageDestinationCreateWithData(result as CFMutableData,UTType.jpeg.identifier as CFString,1,nil) else{continue}
            CGImageDestinationAddImage(destination,image,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
            if CGImageDestinationFinalize(destination),PersonalCover.valid(result as Data){return result as Data}
        }
        throw PersonalLibraryError.invalid
    }
}
#endif
