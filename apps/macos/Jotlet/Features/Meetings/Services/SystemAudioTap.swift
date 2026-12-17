import AVFoundation
import CoreAudio
import Foundation

/// Captures system-wide audio (Zoom, Meet, Teams, etc.) on macOS 15+ using
/// Core Audio Process Taps without requiring virtual audio drivers.
final class SystemAudioTap: @unchecked Sendable {
    enum TapError: Error {
        case createTapFailed(OSStatus)
        case createAggregateDeviceFailed(OSStatus)
        case readStreamFormatFailed(OSStatus)
        case createIOProcFailed(OSStatus)
        case startDeviceFailed(OSStatus)
    }

    private let lock = NSLock()
    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let callbackQueue = DispatchQueue(label: "com.hectortorrez.jotlet.systemAudioTap")

    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        stop()

        let excludedProcesses = currentProcessAudioObjectID().map { [$0] } ?? []
        let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: excludedProcesses)
        tapDescription.uuid = UUID()
        tapDescription.muteBehavior = .unmuted

        var createdTapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &createdTapID)
        guard tapStatus == noErr, createdTapID != kAudioObjectUnknown else {
            throw TapError.createTapFailed(tapStatus)
        }
        lock.withLock { tapID = createdTapID }

        let tapUID = tapDescription.uuid.uuidString
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Jotlet Meeting Tap",
            kAudioAggregateDeviceUIDKey: "com.hectortorrez.jotlet.tap.\(tapUID)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapUID
                ]
            ]
        ]

        var createdAggregateID: AudioObjectID = kAudioObjectUnknown
        let aggregateStatus = AudioHardwareCreateAggregateDevice(
            aggregateDescription as CFDictionary,
            &createdAggregateID
        )
        guard aggregateStatus == noErr, createdAggregateID != kAudioObjectUnknown else {
            stop()
            throw TapError.createAggregateDeviceFailed(aggregateStatus)
        }
        lock.withLock { aggregateDeviceID = createdAggregateID }

        var streamFormat = AudioStreamBasicDescription()
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var formatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let formatStatus = AudioObjectGetPropertyData(
            createdTapID,
            &formatAddress,
            0,
            nil,
            &formatSize,
            &streamFormat
        )
        guard formatStatus == noErr, let pcmFormat = AVAudioFormat(streamDescription: &streamFormat) else {
            stop()
            throw TapError.readStreamFormatFailed(formatStatus)
        }

        var procID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, createdAggregateID, callbackQueue) { _, inInputData, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(
                pcmFormat: pcmFormat,
                bufferListNoCopy: inInputData,
                deallocator: nil
            ) else {
                return
            }
            // Copy into an owned buffer before handing off to Speech recognition.
            guard let copy = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: buffer.frameLength) else {
                return
            }
            copy.frameLength = buffer.frameLength
            if pcmFormat.isInterleaved {
                let srcList = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
                let dstList = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
                for index in 0..<min(srcList.count, dstList.count) {
                    if let srcData = srcList[index].mData, let dstData = dstList[index].mData {
                        let byteCount = min(Int(srcList[index].mDataByteSize), Int(dstList[index].mDataByteSize))
                        memcpy(dstData, srcData, byteCount)
                    }
                }
            } else if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
                let channelCount = Int(pcmFormat.channelCount)
                let byteCount = Int(buffer.frameLength) * MemoryLayout<Float>.size
                for channel in 0..<channelCount {
                    memcpy(dst[channel], src[channel], byteCount)
                }
            }
            onBuffer(copy)
        }

        guard ioStatus == noErr, let procID else {
            stop()
            throw TapError.createIOProcFailed(ioStatus)
        }
        lock.withLock { ioProcID = procID }

        let startStatus = AudioDeviceStart(createdAggregateID, procID)
        guard startStatus == noErr else {
            stop()
            throw TapError.startDeviceFailed(startStatus)
        }
    }

    func stop() {
        let (aggID, proc, tap): (AudioObjectID, AudioDeviceIOProcID?, AudioObjectID) = lock.withLock {
            let state = (aggregateDeviceID, ioProcID, tapID)
            ioProcID = nil
            aggregateDeviceID = kAudioObjectUnknown
            tapID = kAudioObjectUnknown
            return state
        }
        if aggID != kAudioObjectUnknown {
            if let proc {
                AudioDeviceStop(aggID, proc)
                AudioDeviceDestroyIOProcID(aggID, proc)
            }
            AudioHardwareDestroyAggregateDevice(aggID)
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
        }
    }

    deinit {
        stop()
    }

    private func currentProcessAudioObjectID() -> AudioObjectID? {
        var pid = ProcessInfo.processInfo.processIdentifier
        var objectID: AudioObjectID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &pid,
            &size,
            &objectID
        )
        return status == noErr && objectID != kAudioObjectUnknown ? objectID : nil
    }
}
