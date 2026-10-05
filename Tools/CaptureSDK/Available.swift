import CoreMedia
import Foundation
import ScreenCaptureKit

@MainActor
func pickerDeclarations(observer: any SCContentSharingPickerObserver) {
    let picker = SCContentSharingPicker.shared
    _ = picker.isAvailable
    var configuration = SCContentSharingPickerConfiguration()
    configuration.showsMicrophoneControl = false
    configuration.showsCameraControl = false
    picker.defaultConfiguration = configuration
    picker.add(observer)
    picker.isActive = true
    picker.present()
    picker.presentForCurrentApplication()
    picker.remove(observer)
}

func streamDeclarations(filter: SCContentFilter, output: any SCStreamOutput, delegate: any SCStreamDelegate) throws {
    let configuration = SCStreamConfiguration()
    configuration.width = CapturedVideoSession.captureWidth
    configuration.height = CapturedVideoSession.captureHeight
    configuration.capturesAudio = false
    let stream = SCStream(filter: filter, configuration: configuration, delegate: delegate)
    try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "capture-audit"))
    stream.startCapture { _ in }
    stream.stopCapture { _ in }
    try stream.removeStreamOutput(output, type: .screen)
    _ = SCStreamFrameInfo.status
    _ = SCStreamFrameInfo.videoOrientation
    _ = SCStreamFrameInfo.contentRect
    _ = SCStreamFrameInfo.scaleFactor
    _ = SCFrameStatus.complete
    _ = SCStreamError.Code.userStopped
    _ = SCStreamError.Code.missingBackgroundMode
}
