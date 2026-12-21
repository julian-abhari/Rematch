//
//  MediaItem.swift
//  Rematch
//
//  Media attachment for matches
//

import Foundation

/// Media item attached to a match
struct MediaItem: Codable, Equatable {
    enum MediaType: String, Codable {
        case photo
        case video
        
        var displayName: String {
            switch self {
            case .photo: "Photo"
            case .video: "Video"
            }
        }
    }
    
    var type: MediaType
    var path: String
    var thumbPath: String?
}
