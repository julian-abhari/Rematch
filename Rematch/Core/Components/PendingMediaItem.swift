//
//  PendingMediaItem.swift
//  Rematch
//
//  A picked photo/video (temp file URL) waiting to be uploaded. The legacy MediaPicker view and
//  MediaUploadHelper were removed: MatchMediaDraft + MediaUploadCoordinator replaced them.
//

import Foundation

struct PendingMediaItem: Identifiable {
    let id = UUID()
    var url: URL
    var type: MediaType

    enum MediaType {
        case photo
        case video
    }
}
