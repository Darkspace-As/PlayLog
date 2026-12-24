import Foundation

/// Bounded local JPEG thumbnails; image decoding/downsampling happens in the UI
/// platform layer. This structural check is not a full JPEG decoder.
public enum PersonalCover {
    public static let maximumBytes=512*1024
    public static func valid(_ data:Data)->Bool {data.count>=4 && data.count<=maximumBytes && data.prefix(2)==Data([0xff,0xd8]) && data.suffix(2)==Data([0xff,0xd9])}
}
extension ReedenStore {
    public func cover(account:String,workID:String)throws->Data? {
        try requireSourceAvailable(account: account)
        guard let raw=try rows("SELECT jpeg FROM covers_v5 WHERE account=? AND work_id=?",[account,workID],{str($0,0)}).first ?? nil else{return nil}
        guard let data=Data(base64Encoded:raw),PersonalCover.valid(data) else{throw PersonalLibraryError.invalid};return data
    }
    public func setCover(account:String,workID:String,jpeg:Data)throws {
        try requireSourceAvailable(account: account)
        guard PersonalCover.valid(jpeg) else{throw PersonalLibraryError.invalid}
        guard !(try rows("SELECT 1 FROM works_v5 WHERE account=? AND id=?",[account,workID]){int($0,0)}).isEmpty else{throw PersonalLibraryError.missing}
        try exec("INSERT INTO covers_v5 VALUES(?,?,?) ON CONFLICT(account,work_id) DO UPDATE SET jpeg=excluded.jpeg",[account,workID,jpeg.base64EncodedString()])
    }
    public func removeCover(account:String,workID:String)throws {
        try requireSourceAvailable(account: account)
        try exec("DELETE FROM covers_v5 WHERE account=? AND work_id=?",[account,workID])}
}
