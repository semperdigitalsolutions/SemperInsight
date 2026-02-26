import AVFoundation
import CoreMedia

extension CMSampleBuffer {
    func toAVAudioPCMBuffer() -> AVAudioPCMBuffer? {
        guard let formatDescription = formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            Log.audio.debug("toAVAudioPCMBuffer: no format description or ASBD")
            return nil
        }

        // Force non-interleaved format — SCStream delivers interleaved Float32,
        // but AVAudioPCMBuffer.floatChannelData is nil for interleaved buffers,
        // which causes the memcpy to silently produce an all-zeros (silent) buffer.
        let sampleRate = asbd.pointee.mSampleRate
        let channelCount = asbd.pointee.mChannelsPerFrame
        let isFloat = (asbd.pointee.mFormatFlags & kAudioFormatFlagIsFloat) != 0

        guard let avFormat = AVAudioFormat(
            commonFormat: isFloat ? .pcmFormatFloat32 : .pcmFormatInt16,
            sampleRate: sampleRate,
            channels: channelCount,
            interleaved: false  // Force non-interleaved so floatChannelData works
        ) else {
            Log.audio.debug("toAVAudioPCMBuffer: failed to create AVAudioFormat (rate=\(sampleRate), ch=\(channelCount))")
            return nil
        }

        guard let blockBuffer = CMSampleBufferGetDataBuffer(self) else {
            Log.audio.debug("toAVAudioPCMBuffer: no data buffer in CMSampleBuffer")
            return nil
        }

        let frameCount = CMSampleBufferGetNumSamples(self)
        guard frameCount > 0 else {
            Log.audio.debug("toAVAudioPCMBuffer: zero frames")
            return nil
        }

        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: avFormat, frameCapacity: AVAudioFrameCount(frameCount)) else {
            Log.audio.debug("toAVAudioPCMBuffer: failed to create AVAudioPCMBuffer")
            return nil
        }

        pcmBuffer.frameLength = AVAudioFrameCount(frameCount)

        var dataPointer: UnsafeMutablePointer<Int8>?
        var totalLength: Int = 0
        let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &totalLength, dataPointerOut: &dataPointer)

        guard status == kCMBlockBufferNoErr, let srcData = dataPointer else {
            Log.audio.debug("toAVAudioPCMBuffer: CMBlockBufferGetDataPointer failed (status=\(status))")
            return nil
        }

        // Copy raw audio bytes into the non-interleaved PCM buffer.
        // For mono (channelCount == 1), interleaved and non-interleaved are identical.
        // For stereo, we deinterleave the source data into separate channel buffers.
        if isFloat, let floatData = pcmBuffer.floatChannelData {
            if channelCount == 1 {
                let byteCount = min(totalLength, frameCount * MemoryLayout<Float>.size)
                memcpy(floatData[0], srcData, byteCount)
            } else {
                // Deinterleave: source is [L0,R0,L1,R1,...] → separate [L0,L1,...] and [R0,R1,...]
                srcData.withMemoryRebound(to: Float.self, capacity: frameCount * Int(channelCount)) { srcFloats in
                    for frame in 0..<frameCount {
                        for ch in 0..<Int(channelCount) {
                            floatData[ch][frame] = srcFloats[frame * Int(channelCount) + ch]
                        }
                    }
                }
            }
        } else if let int16Data = pcmBuffer.int16ChannelData {
            if channelCount == 1 {
                let byteCount = min(totalLength, frameCount * MemoryLayout<Int16>.size)
                memcpy(int16Data[0], srcData, byteCount)
            } else {
                srcData.withMemoryRebound(to: Int16.self, capacity: frameCount * Int(channelCount)) { srcInt16s in
                    for frame in 0..<frameCount {
                        for ch in 0..<Int(channelCount) {
                            int16Data[ch][frame] = srcInt16s[frame * Int(channelCount) + ch]
                        }
                    }
                }
            }
        } else {
            Log.audio.debug("toAVAudioPCMBuffer: no channel data available (format mismatch)")
            return nil
        }

        return pcmBuffer
    }
}
