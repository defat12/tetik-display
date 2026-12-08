//
//  TetikAudio.c
//  Tetik Display ses sürücüsü (AudioServerPlugIn)
//
//  macOS'un Ses ayarlarında "Tetik Display" adında bir çıkış aygıtı oluşturur.
//  Bu çıkışa giden ses, aynı aygıtın giriş tarafına geri verilir (loopback).
//  Mac'teki Tetik Display uygulaması bu girişi okuyup sesi bağlı iPad/iPhone'a gönderir.
//
//  Aygıt: 48 kHz, 2 kanal, 32 bit float. Ses denetimi (volume) yok; sesi
//  iPad/iPhone'un kendi düğmeleriyle aç/kıs.
//
//  Kurulum: AudioDriver/install.sh  (derler, /Library/Audio/Plug-Ins/HAL'a kopyalar)
//

#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stddef.h>
#include <string.h>

// MARK: - Sabitler

enum {
    kObjectID_PlugIn       = kAudioObjectPlugInObject,
    kObjectID_Device       = 2,
    kObjectID_Stream_Input = 3,
    kObjectID_Stream_Output = 4,
};

#define kDeviceName          "Tetik Display"
#define kManufacturer        "Tetik Display"
#define kDeviceUID           "TetikDisplayAudio_UID"
#define kDeviceModelUID      "TetikDisplayAudio_ModelUID"
#define kSampleRate          48000.0
#define kChannels            2
#define kBytesPerFrame       (kChannels * sizeof(Float32))
#define kRingFrames          16384   // ~340 ms; zaman damgası periyodu da bu

// MARK: - Durum

static pthread_mutex_t          gStateMutex = PTHREAD_MUTEX_INITIALIZER;
static UInt32                   gRefCount = 0;
static AudioServerPlugInHostRef gHost = NULL;
static UInt32                   gIOCount = 0;
static UInt64                   gAnchorHostTime = 0;
static UInt64                   gNumberTimeStamps = 0;
static Float64                  gHostTicksPerFrame = 0;
static Boolean                  gInputActive = true;
static Boolean                  gOutputActive = true;
static Float32                  gRing[kRingFrames * kChannels];

// MARK: - Arayüz bildirimleri

static HRESULT  Tetik_QueryInterface(void* inDriver, REFIID inUUID, LPVOID* outInterface);
static ULONG    Tetik_AddRef(void* inDriver);
static ULONG    Tetik_Release(void* inDriver);
static OSStatus Tetik_Initialize(AudioServerPlugInDriverRef inDriver, AudioServerPlugInHostRef inHost);
static OSStatus Tetik_CreateDevice(AudioServerPlugInDriverRef inDriver, CFDictionaryRef inDescription, const AudioServerPlugInClientInfo* inClientInfo, AudioObjectID* outDeviceObjectID);
static OSStatus Tetik_DestroyDevice(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID);
static OSStatus Tetik_AddDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo);
static OSStatus Tetik_RemoveDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo);
static OSStatus Tetik_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo);
static OSStatus Tetik_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo);
static Boolean  Tetik_HasProperty(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress);
static OSStatus Tetik_IsPropertySettable(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, Boolean* outIsSettable);
static OSStatus Tetik_GetPropertyDataSize(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32* outDataSize);
static OSStatus Tetik_GetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, UInt32* outDataSize, void* outData);
static OSStatus Tetik_SetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, const void* inData);
static OSStatus Tetik_StartIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID);
static OSStatus Tetik_StopIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID);
static OSStatus Tetik_GetZeroTimeStamp(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, Float64* outSampleTime, UInt64* outHostTime, UInt64* outSeed);
static OSStatus Tetik_WillDoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, Boolean* outWillDo, Boolean* outWillDoInPlace);
static OSStatus Tetik_BeginIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo);
static OSStatus Tetik_DoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, AudioObjectID inStreamObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo, void* ioMainBuffer, void* ioSecondaryBuffer);
static OSStatus Tetik_EndIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo);

static AudioServerPlugInDriverInterface gInterface = {
    NULL,
    Tetik_QueryInterface,
    Tetik_AddRef,
    Tetik_Release,
    Tetik_Initialize,
    Tetik_CreateDevice,
    Tetik_DestroyDevice,
    Tetik_AddDeviceClient,
    Tetik_RemoveDeviceClient,
    Tetik_PerformDeviceConfigurationChange,
    Tetik_AbortDeviceConfigurationChange,
    Tetik_HasProperty,
    Tetik_IsPropertySettable,
    Tetik_GetPropertyDataSize,
    Tetik_GetPropertyData,
    Tetik_SetPropertyData,
    Tetik_StartIO,
    Tetik_StopIO,
    Tetik_GetZeroTimeStamp,
    Tetik_WillDoIOOperation,
    Tetik_BeginIOOperation,
    Tetik_DoIOOperation,
    Tetik_EndIOOperation
};
static AudioServerPlugInDriverInterface* gInterfacePtr = &gInterface;
static AudioServerPlugInDriverRef        gDriverRef = &gInterfacePtr;

// MARK: - Fabrika (Info.plist'teki CFPlugInFactories bunu çağırır)

void* TetikAudio_Create(CFAllocatorRef inAllocator, CFUUIDRef inRequestedTypeUUID);

void* TetikAudio_Create(CFAllocatorRef inAllocator, CFUUIDRef inRequestedTypeUUID) {
    (void)inAllocator;
    if (CFEqual(inRequestedTypeUUID, kAudioServerPlugInTypeUUID)) {
        return gDriverRef;
    }
    return NULL;
}

// MARK: - IUnknown

static HRESULT Tetik_QueryInterface(void* inDriver, REFIID inUUID, LPVOID* outInterface) {
    if (inDriver != gDriverRef || outInterface == NULL) return kAudioHardwareBadObjectError;
    CFUUIDRef requested = CFUUIDCreateFromUUIDBytes(NULL, inUUID);
    HRESULT result = E_NOINTERFACE;
    if (CFEqual(requested, IUnknownUUID) || CFEqual(requested, kAudioServerPlugInDriverInterfaceUUID)) {
        pthread_mutex_lock(&gStateMutex);
        ++gRefCount;
        pthread_mutex_unlock(&gStateMutex);
        *outInterface = gDriverRef;
        result = S_OK;
    }
    CFRelease(requested);
    return result;
}

static ULONG Tetik_AddRef(void* inDriver) {
    if (inDriver != gDriverRef) return 0;
    pthread_mutex_lock(&gStateMutex);
    ULONG count = ++gRefCount;
    pthread_mutex_unlock(&gStateMutex);
    return count;
}

static ULONG Tetik_Release(void* inDriver) {
    if (inDriver != gDriverRef) return 0;
    pthread_mutex_lock(&gStateMutex);
    if (gRefCount > 0) --gRefCount;
    ULONG count = gRefCount;
    pthread_mutex_unlock(&gStateMutex);
    return count;
}

// MARK: - Temel işlemler

static OSStatus Tetik_Initialize(AudioServerPlugInDriverRef inDriver, AudioServerPlugInHostRef inHost) {
    if (inDriver != gDriverRef) return kAudioHardwareBadObjectError;
    gHost = inHost;
    struct mach_timebase_info timebase;
    mach_timebase_info(&timebase);
    Float64 hostClockFrequency = ((Float64)timebase.denom / (Float64)timebase.numer) * 1000000000.0;
    gHostTicksPerFrame = hostClockFrequency / kSampleRate;
    memset(gRing, 0, sizeof(gRing));
    return kAudioHardwareNoError;
}

static OSStatus Tetik_CreateDevice(AudioServerPlugInDriverRef inDriver, CFDictionaryRef inDescription, const AudioServerPlugInClientInfo* inClientInfo, AudioObjectID* outDeviceObjectID) {
    (void)inDriver; (void)inDescription; (void)inClientInfo; (void)outDeviceObjectID;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus Tetik_DestroyDevice(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID) {
    (void)inDriver; (void)inDeviceObjectID;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus Tetik_AddDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo) {
    (void)inClientInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}

static OSStatus Tetik_RemoveDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo) {
    (void)inClientInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}

static OSStatus Tetik_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo) {
    (void)inChangeAction; (void)inChangeInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}

static OSStatus Tetik_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo) {
    (void)inChangeAction; (void)inChangeInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}

// MARK: - Yardımcılar

static AudioStreamBasicDescription StreamFormat(void) {
    AudioStreamBasicDescription format;
    memset(&format, 0, sizeof(format));
    format.mSampleRate = kSampleRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked;
    format.mBytesPerPacket = kBytesPerFrame;
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = kBytesPerFrame;
    format.mChannelsPerFrame = kChannels;
    format.mBitsPerChannel = 32;
    return format;
}

static Boolean IsStream(AudioObjectID inObjectID) {
    return inObjectID == kObjectID_Stream_Input || inObjectID == kObjectID_Stream_Output;
}

/// Aygıtın verilen kapsamdaki akışları: girişte 1, çıkışta 1, global'de 2.
static UInt32 DeviceStreams(AudioObjectPropertyScope inScope, AudioObjectID* outIDs, UInt32 inMax) {
    UInt32 count = 0;
    if ((inScope == kAudioObjectPropertyScopeGlobal || inScope == kAudioObjectPropertyScopeInput) && count < inMax) {
        if (outIDs) outIDs[count] = kObjectID_Stream_Input;
        ++count;
    }
    if ((inScope == kAudioObjectPropertyScopeGlobal || inScope == kAudioObjectPropertyScopeOutput) && count < inMax) {
        if (outIDs) outIDs[count] = kObjectID_Stream_Output;
        ++count;
    }
    return count;
}

// MARK: - Özellikler

static Boolean Tetik_HasProperty(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress) {
    UInt32 size = 0;
    return inDriver == gDriverRef && inAddress != NULL &&
        Tetik_GetPropertyDataSize(inDriver, inObjectID, inClientProcessID, inAddress, 0, NULL, &size) == kAudioHardwareNoError;
}

static OSStatus Tetik_IsPropertySettable(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, Boolean* outIsSettable) {
    if (inDriver != gDriverRef || inAddress == NULL || outIsSettable == NULL) return kAudioHardwareIllegalOperationError;
    if (!Tetik_HasProperty(inDriver, inObjectID, inClientProcessID, inAddress)) return kAudioHardwareUnknownPropertyError;
    *outIsSettable = false;
    if (IsStream(inObjectID)) {
        switch (inAddress->mSelector) {
            case kAudioStreamPropertyIsActive:
            case kAudioStreamPropertyVirtualFormat:
            case kAudioStreamPropertyPhysicalFormat:
                *outIsSettable = true;
                break;
        }
    } else if (inObjectID == kObjectID_Device && inAddress->mSelector == kAudioDevicePropertyNominalSampleRate) {
        *outIsSettable = true; // sadece 48 kHz kabul edilir
    }
    return kAudioHardwareNoError;
}

static OSStatus Tetik_GetPropertyDataSize(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32* outDataSize) {
    (void)inClientProcessID; (void)inQualifierDataSize; (void)inQualifierData;
    if (inDriver != gDriverRef || inAddress == NULL || outDataSize == NULL) return kAudioHardwareIllegalOperationError;

    switch (inObjectID) {
    case kObjectID_PlugIn:
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass:
            case kAudioObjectPropertyClass:
                *outDataSize = sizeof(AudioClassID); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwner:
            case kAudioPlugInPropertyTranslateUIDToDevice:
                *outDataSize = sizeof(AudioObjectID); return kAudioHardwareNoError;
            case kAudioObjectPropertyManufacturer:
            case kAudioPlugInPropertyResourceBundle:
                *outDataSize = sizeof(CFStringRef); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwnedObjects:
            case kAudioPlugInPropertyDeviceList:
                *outDataSize = sizeof(AudioObjectID); return kAudioHardwareNoError;
        }
        break;

    case kObjectID_Device:
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass:
            case kAudioObjectPropertyClass:
                *outDataSize = sizeof(AudioClassID); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwner:
                *outDataSize = sizeof(AudioObjectID); return kAudioHardwareNoError;
            case kAudioObjectPropertyName:
            case kAudioObjectPropertyManufacturer:
            case kAudioDevicePropertyDeviceUID:
            case kAudioDevicePropertyModelUID:
                *outDataSize = sizeof(CFStringRef); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwnedObjects:
            case kAudioDevicePropertyStreams:
                *outDataSize = DeviceStreams(inAddress->mScope, NULL, 2) * sizeof(AudioObjectID); return kAudioHardwareNoError;
            case kAudioObjectPropertyControlList:
                *outDataSize = 0; return kAudioHardwareNoError;
            case kAudioDevicePropertyRelatedDevices:
                *outDataSize = sizeof(AudioObjectID); return kAudioHardwareNoError;
            case kAudioDevicePropertyTransportType:
            case kAudioDevicePropertyClockDomain:
            case kAudioDevicePropertyDeviceIsAlive:
            case kAudioDevicePropertyDeviceIsRunning:
            case kAudioDevicePropertyDeviceCanBeDefaultDevice:
            case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
            case kAudioDevicePropertyLatency:
            case kAudioDevicePropertySafetyOffset:
            case kAudioDevicePropertyIsHidden:
            case kAudioDevicePropertyZeroTimeStampPeriod:
                *outDataSize = sizeof(UInt32); return kAudioHardwareNoError;
            case kAudioDevicePropertyNominalSampleRate:
                *outDataSize = sizeof(Float64); return kAudioHardwareNoError;
            case kAudioDevicePropertyAvailableNominalSampleRates:
                *outDataSize = sizeof(AudioValueRange); return kAudioHardwareNoError;
            case kAudioDevicePropertyPreferredChannelsForStereo:
                *outDataSize = 2 * sizeof(UInt32); return kAudioHardwareNoError;
            case kAudioDevicePropertyPreferredChannelLayout:
                *outDataSize = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) + kChannels * sizeof(AudioChannelDescription));
                return kAudioHardwareNoError;
        }
        break;

    case kObjectID_Stream_Input:
    case kObjectID_Stream_Output:
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass:
            case kAudioObjectPropertyClass:
                *outDataSize = sizeof(AudioClassID); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwner:
                *outDataSize = sizeof(AudioObjectID); return kAudioHardwareNoError;
            case kAudioObjectPropertyOwnedObjects:
                *outDataSize = 0; return kAudioHardwareNoError;
            case kAudioStreamPropertyIsActive:
            case kAudioStreamPropertyDirection:
            case kAudioStreamPropertyTerminalType:
            case kAudioStreamPropertyStartingChannel:
            case kAudioStreamPropertyLatency:
                *outDataSize = sizeof(UInt32); return kAudioHardwareNoError;
            case kAudioStreamPropertyVirtualFormat:
            case kAudioStreamPropertyPhysicalFormat:
                *outDataSize = sizeof(AudioStreamBasicDescription); return kAudioHardwareNoError;
            case kAudioStreamPropertyAvailableVirtualFormats:
            case kAudioStreamPropertyAvailablePhysicalFormats:
                *outDataSize = sizeof(AudioStreamRangedDescription); return kAudioHardwareNoError;
        }
        break;
    }
    return kAudioHardwareUnknownPropertyError;
}

#define REQUIRE_SIZE(type) do { if (inDataSize < sizeof(type)) return kAudioHardwareBadPropertySizeError; } while (0)
#define RETURN_VALUE(type, value) do { REQUIRE_SIZE(type); *((type*)outData) = (value); *outDataSize = sizeof(type); return kAudioHardwareNoError; } while (0)

static OSStatus Tetik_GetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, UInt32* outDataSize, void* outData) {
    (void)inClientProcessID;
    if (inDriver != gDriverRef || inAddress == NULL || outDataSize == NULL || outData == NULL) return kAudioHardwareIllegalOperationError;

    switch (inObjectID) {
    case kObjectID_PlugIn:
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass: RETURN_VALUE(AudioClassID, kAudioObjectClassID);
            case kAudioObjectPropertyClass: RETURN_VALUE(AudioClassID, kAudioPlugInClassID);
            case kAudioObjectPropertyOwner: RETURN_VALUE(AudioObjectID, kAudioObjectUnknown);
            case kAudioObjectPropertyManufacturer: RETURN_VALUE(CFStringRef, CFSTR(kManufacturer));
            case kAudioPlugInPropertyResourceBundle: RETURN_VALUE(CFStringRef, CFSTR(""));
            case kAudioObjectPropertyOwnedObjects:
            case kAudioPlugInPropertyDeviceList:
                if (inDataSize < sizeof(AudioObjectID)) { *outDataSize = 0; return kAudioHardwareNoError; }
                RETURN_VALUE(AudioObjectID, kObjectID_Device);
            case kAudioPlugInPropertyTranslateUIDToDevice: {
                AudioObjectID result = kAudioObjectUnknown;
                if (inQualifierDataSize == sizeof(CFStringRef) && inQualifierData != NULL) {
                    CFStringRef uid = *((const CFStringRef*)inQualifierData);
                    if (uid != NULL && CFStringCompare(uid, CFSTR(kDeviceUID), 0) == kCFCompareEqualTo) {
                        result = kObjectID_Device;
                    }
                }
                RETURN_VALUE(AudioObjectID, result);
            }
        }
        break;

    case kObjectID_Device:
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass: RETURN_VALUE(AudioClassID, kAudioObjectClassID);
            case kAudioObjectPropertyClass: RETURN_VALUE(AudioClassID, kAudioDeviceClassID);
            case kAudioObjectPropertyOwner: RETURN_VALUE(AudioObjectID, kObjectID_PlugIn);
            case kAudioObjectPropertyName: RETURN_VALUE(CFStringRef, CFSTR(kDeviceName));
            case kAudioObjectPropertyManufacturer: RETURN_VALUE(CFStringRef, CFSTR(kManufacturer));
            case kAudioDevicePropertyDeviceUID: RETURN_VALUE(CFStringRef, CFSTR(kDeviceUID));
            case kAudioDevicePropertyModelUID: RETURN_VALUE(CFStringRef, CFSTR(kDeviceModelUID));
            case kAudioObjectPropertyOwnedObjects:
            case kAudioDevicePropertyStreams: {
                UInt32 count = DeviceStreams(inAddress->mScope, (AudioObjectID*)outData, inDataSize / sizeof(AudioObjectID));
                *outDataSize = count * sizeof(AudioObjectID);
                return kAudioHardwareNoError;
            }
            case kAudioObjectPropertyControlList:
                *outDataSize = 0; return kAudioHardwareNoError;
            case kAudioDevicePropertyRelatedDevices: RETURN_VALUE(AudioObjectID, kObjectID_Device);
            case kAudioDevicePropertyTransportType: RETURN_VALUE(UInt32, kAudioDeviceTransportTypeVirtual);
            case kAudioDevicePropertyClockDomain: RETURN_VALUE(UInt32, 0);
            case kAudioDevicePropertyDeviceIsAlive: RETURN_VALUE(UInt32, 1);
            case kAudioDevicePropertyDeviceIsRunning: {
                pthread_mutex_lock(&gStateMutex);
                UInt32 running = gIOCount > 0 ? 1 : 0;
                pthread_mutex_unlock(&gStateMutex);
                RETURN_VALUE(UInt32, running);
            }
            case kAudioDevicePropertyDeviceCanBeDefaultDevice:
                // Çıkış olarak seçilebilir; mikrofon yerine geçmesin.
                RETURN_VALUE(UInt32, inAddress->mScope == kAudioObjectPropertyScopeInput ? 0 : 1);
            case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
                RETURN_VALUE(UInt32, inAddress->mScope == kAudioObjectPropertyScopeInput ? 0 : 1);
            case kAudioDevicePropertyLatency: RETURN_VALUE(UInt32, 0);
            case kAudioDevicePropertySafetyOffset: RETURN_VALUE(UInt32, 0);
            case kAudioDevicePropertyIsHidden: RETURN_VALUE(UInt32, 0);
            case kAudioDevicePropertyZeroTimeStampPeriod: RETURN_VALUE(UInt32, kRingFrames);
            case kAudioDevicePropertyNominalSampleRate: RETURN_VALUE(Float64, kSampleRate);
            case kAudioDevicePropertyAvailableNominalSampleRates: {
                AudioValueRange range = { kSampleRate, kSampleRate };
                if (inDataSize < sizeof(AudioValueRange)) { *outDataSize = 0; return kAudioHardwareNoError; }
                RETURN_VALUE(AudioValueRange, range);
            }
            case kAudioDevicePropertyPreferredChannelsForStereo: {
                if (inDataSize < 2 * sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
                ((UInt32*)outData)[0] = 1;
                ((UInt32*)outData)[1] = 2;
                *outDataSize = 2 * sizeof(UInt32);
                return kAudioHardwareNoError;
            }
            case kAudioDevicePropertyPreferredChannelLayout: {
                UInt32 size = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) + kChannels * sizeof(AudioChannelDescription));
                if (inDataSize < size) return kAudioHardwareBadPropertySizeError;
                AudioChannelLayout* layout = (AudioChannelLayout*)outData;
                memset(layout, 0, size);
                layout->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
                layout->mNumberChannelDescriptions = kChannels;
                layout->mChannelDescriptions[0].mChannelLabel = kAudioChannelLabel_Left;
                layout->mChannelDescriptions[1].mChannelLabel = kAudioChannelLabel_Right;
                *outDataSize = size;
                return kAudioHardwareNoError;
            }
        }
        break;

    case kObjectID_Stream_Input:
    case kObjectID_Stream_Output: {
        Boolean isInput = inObjectID == kObjectID_Stream_Input;
        switch (inAddress->mSelector) {
            case kAudioObjectPropertyBaseClass: RETURN_VALUE(AudioClassID, kAudioObjectClassID);
            case kAudioObjectPropertyClass: RETURN_VALUE(AudioClassID, kAudioStreamClassID);
            case kAudioObjectPropertyOwner: RETURN_VALUE(AudioObjectID, kObjectID_Device);
            case kAudioObjectPropertyOwnedObjects:
                *outDataSize = 0; return kAudioHardwareNoError;
            case kAudioStreamPropertyIsActive: {
                pthread_mutex_lock(&gStateMutex);
                UInt32 active = isInput ? gInputActive : gOutputActive;
                pthread_mutex_unlock(&gStateMutex);
                RETURN_VALUE(UInt32, active);
            }
            case kAudioStreamPropertyDirection: RETURN_VALUE(UInt32, isInput ? 1 : 0);
            case kAudioStreamPropertyTerminalType:
                RETURN_VALUE(UInt32, isInput ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeSpeaker);
            case kAudioStreamPropertyStartingChannel: RETURN_VALUE(UInt32, 1);
            case kAudioStreamPropertyLatency: RETURN_VALUE(UInt32, 0);
            case kAudioStreamPropertyVirtualFormat:
            case kAudioStreamPropertyPhysicalFormat:
                RETURN_VALUE(AudioStreamBasicDescription, StreamFormat());
            case kAudioStreamPropertyAvailableVirtualFormats:
            case kAudioStreamPropertyAvailablePhysicalFormats: {
                if (inDataSize < sizeof(AudioStreamRangedDescription)) { *outDataSize = 0; return kAudioHardwareNoError; }
                AudioStreamRangedDescription ranged;
                ranged.mFormat = StreamFormat();
                ranged.mSampleRateRange.mMinimum = kSampleRate;
                ranged.mSampleRateRange.mMaximum = kSampleRate;
                RETURN_VALUE(AudioStreamRangedDescription, ranged);
            }
        }
        break;
    }
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus Tetik_SetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, const void* inData) {
    (void)inClientProcessID; (void)inQualifierDataSize; (void)inQualifierData;
    if (inDriver != gDriverRef || inAddress == NULL || inData == NULL) return kAudioHardwareIllegalOperationError;

    if (inObjectID == kObjectID_Device && inAddress->mSelector == kAudioDevicePropertyNominalSampleRate) {
        if (inDataSize < sizeof(Float64)) return kAudioHardwareBadPropertySizeError;
        return *((const Float64*)inData) == kSampleRate ? kAudioHardwareNoError : kAudioHardwareIllegalOperationError;
    }

    if (IsStream(inObjectID)) {
        switch (inAddress->mSelector) {
            case kAudioStreamPropertyIsActive: {
                if (inDataSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
                Boolean active = *((const UInt32*)inData) != 0;
                pthread_mutex_lock(&gStateMutex);
                if (inObjectID == kObjectID_Stream_Input) gInputActive = active; else gOutputActive = active;
                pthread_mutex_unlock(&gStateMutex);
                if (gHost != NULL) {
                    AudioObjectPropertyAddress changed = { kAudioStreamPropertyIsActive, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
                    gHost->PropertiesChanged(gHost, inObjectID, 1, &changed);
                }
                return kAudioHardwareNoError;
            }
            case kAudioStreamPropertyVirtualFormat:
            case kAudioStreamPropertyPhysicalFormat: {
                if (inDataSize < sizeof(AudioStreamBasicDescription)) return kAudioHardwareBadPropertySizeError;
                const AudioStreamBasicDescription* format = (const AudioStreamBasicDescription*)inData;
                AudioStreamBasicDescription ours = StreamFormat();
                Boolean same = format->mFormatID == ours.mFormatID
                    && format->mSampleRate == ours.mSampleRate
                    && format->mChannelsPerFrame == ours.mChannelsPerFrame
                    && format->mBitsPerChannel == ours.mBitsPerChannel;
                return same ? kAudioHardwareNoError : kAudioDeviceUnsupportedFormatError;
            }
        }
    }
    return kAudioHardwareUnknownPropertyError;
}

// MARK: - G/Ç

static OSStatus Tetik_StartIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gStateMutex);
    if (gIOCount == 0) {
        gNumberTimeStamps = 0;
        gAnchorHostTime = mach_absolute_time();
        memset(gRing, 0, sizeof(gRing));
    }
    ++gIOCount;
    pthread_mutex_unlock(&gStateMutex);
    return kAudioHardwareNoError;
}

static OSStatus Tetik_StopIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gStateMutex);
    if (gIOCount > 0) --gIOCount;
    pthread_mutex_unlock(&gStateMutex);
    return kAudioHardwareNoError;
}

static OSStatus Tetik_GetZeroTimeStamp(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, Float64* outSampleTime, UInt64* outHostTime, UInt64* outSeed) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gStateMutex);
    UInt64 now = mach_absolute_time();
    Float64 ticksPerRing = gHostTicksPerFrame * (Float64)kRingFrames;
    Float64 offset = (Float64)(gNumberTimeStamps + 1) * ticksPerRing;
    UInt64 next = gAnchorHostTime + (UInt64)offset;
    if (next <= now) {
        ++gNumberTimeStamps;
    }
    *outSampleTime = (Float64)(gNumberTimeStamps * kRingFrames);
    *outHostTime = gAnchorHostTime + (UInt64)((Float64)gNumberTimeStamps * ticksPerRing);
    *outSeed = 1;
    pthread_mutex_unlock(&gStateMutex);
    return kAudioHardwareNoError;
}

static OSStatus Tetik_WillDoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, Boolean* outWillDo, Boolean* outWillDoInPlace) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    Boolean will = inOperationID == kAudioServerPlugInIOOperationReadInput
                || inOperationID == kAudioServerPlugInIOOperationWriteMix;
    if (outWillDo) *outWillDo = will;
    if (outWillDoInPlace) *outWillDoInPlace = true;
    return kAudioHardwareNoError;
}

static OSStatus Tetik_BeginIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo) {
    (void)inClientID; (void)inOperationID; (void)inIOBufferFrameSize; (void)inIOCycleInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}

/// Çıkışa yazılan ses halka tampona örnek zamanına göre yazılır; giriş aynı
/// zamandan okur ve okunan bölgeyi sıfırlar (kimse çalmazsa sessizlik gelsin).
static OSStatus Tetik_DoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, AudioObjectID inStreamObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo, void* ioMainBuffer, void* ioSecondaryBuffer) {
    (void)inClientID; (void)ioSecondaryBuffer;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    if (ioMainBuffer == NULL || inIOCycleInfo == NULL || inIOBufferFrameSize > kRingFrames) return kAudioHardwareNoError;

    Float32* buffer = (Float32*)ioMainBuffer;
    if (inOperationID == kAudioServerPlugInIOOperationWriteMix && inStreamObjectID == kObjectID_Stream_Output) {
        UInt64 start = (UInt64)inIOCycleInfo->mOutputTime.mSampleTime % kRingFrames;
        UInt32 first = (UInt32)(kRingFrames - start) < inIOBufferFrameSize ? (UInt32)(kRingFrames - start) : inIOBufferFrameSize;
        memcpy(&gRing[start * kChannels], buffer, first * kBytesPerFrame);
        memcpy(&gRing[0], buffer + first * kChannels, (inIOBufferFrameSize - first) * kBytesPerFrame);
    } else if (inOperationID == kAudioServerPlugInIOOperationReadInput && inStreamObjectID == kObjectID_Stream_Input) {
        UInt64 start = (UInt64)inIOCycleInfo->mInputTime.mSampleTime % kRingFrames;
        UInt32 first = (UInt32)(kRingFrames - start) < inIOBufferFrameSize ? (UInt32)(kRingFrames - start) : inIOBufferFrameSize;
        memcpy(buffer, &gRing[start * kChannels], first * kBytesPerFrame);
        memcpy(buffer + first * kChannels, &gRing[0], (inIOBufferFrameSize - first) * kBytesPerFrame);
        memset(&gRing[start * kChannels], 0, first * kBytesPerFrame);
        memset(&gRing[0], 0, (inIOBufferFrameSize - first) * kBytesPerFrame);
    }
    return kAudioHardwareNoError;
}

static OSStatus Tetik_EndIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo) {
    (void)inClientID; (void)inOperationID; (void)inIOBufferFrameSize; (void)inIOCycleInfo;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) return kAudioHardwareBadObjectError;
    return kAudioHardwareNoError;
}
