import Foundation

/// Every failure the user can see, in plain words.
enum AppError: LocalizedError, Equatable {
    case unreadableMedia, unsupportedFormat, missingMedia, permissionDenied(String), cameraUnavailable
    case insufficientStorage, exportFailed(String), cancelled, noSubject, noFace, unsupportedDevice(String), recordingInterrupted

    var errorDescription: String? {
        switch self {
        case .unreadableMedia: String(localized: "This photo or video couldn't be opened.")
        case .unsupportedFormat: String(localized: "This file format isn't supported.")
        case .missingMedia: String(localized: "Some media in this project is missing.")
        case .permissionDenied(let what): String(localized: "Lumivexa doesn't have access to \(what). You can allow it in Settings.")
        case .cameraUnavailable: String(localized: "The camera isn't available on this device right now.")
        case .insufficientStorage: String(localized: "There isn't enough free storage. Free up some space and try again.")
        case .exportFailed(let why): String(localized: "The export didn't finish. \(why)")
        case .cancelled: String(localized: "Cancelled.")
        case .noSubject: String(localized: "No clear subject was found in this picture.")
        case .noFace: String(localized: "No face was found in this picture.")
        case .unsupportedDevice(let what): String(localized: "\(what) isn't supported on this device.")
        case .recordingInterrupted: String(localized: "Recording was interrupted. The part recorded so far was kept.")
        }
    }
}
