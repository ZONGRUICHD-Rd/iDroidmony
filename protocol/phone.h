// What the machine's first program (ios/guest/phone.cc) and the app on iOS (ios/App/Phone.swift) say to each other about the phone's own parts, over the serial port moe.n4tsu.droidmony.dev: this head, then `n` bytes.
// The payloads are the structures that HarmonyOS' drivers send (disp.h, vib.h, sen.h, cam.h). What is large (pictures of the camera, films) does not go through here: it lies in memory that both see, a resource of the graphics card.
#pragma once
#include <stdint.h>
enum { PH_MAGIC = 0x31564544, PH_MOST = 1 << 20 };
typedef struct { uint32_t magic, kind, id, n; } PhoneHead;
enum {
    PH_ANSWER = 1,  // to the question with this id
    PH_LAND,        // guest asks, once, before HarmonyOS starts: whom it is to trust. Answer: text, see prepare.cc (trust)
    PH_VIBRATE,     // VibMsg
    PH_LIGHT,       // uint32_t: how bright HarmonyOS wants the panel, 0..255
    PH_SENSORS,     // question. Answer: SenInfo[]
    PH_SENSOR,      // SenCmd
    PH_SENSED,      // app: SenEv; its time is put in by the guest
    PH_TORCH,       // question: float, 0 off. Answer: int32_t, 0 good
    PH_CAMERAS,     // question. Answer: CamInfo[]
    PH_CAMERA,      // question, id2 = id: PhoneCamera. Answer: PhoneCamera
    PH_CAMERA_SET,  // CMsg, of the camera `id`
    PH_CAMERA_SHOT, // CMsg
    PH_CAMERA_SHUT,
    PH_FRAME,       // app: uint32_t slot, a picture lies there; guest: the slot is free again
    PH_PHOTO,       // app: PhonePhoto
    PH_MIC,         // question: uint32_t rate, channels, format (as D_MIC), stream. Answer: int32_t
    PH_MIC_SHUT,    // of the stream `id`
    PH_HEARD,       // app: samples for the stream `id`
    PH_VIDEO,       // question: PhoneVideo; answer: int32_t. The decoder is known by `video`
    PH_VIDEO_DO,    // question: uint32_t video, rest; VMsg. Answer: VMsg
    PH_VIDEO_SHUT,  // of the decoder `id`
    PH_FILE,        // app: a file comes for the path in HarmonyOS that is the payload; PH_FILE_PART: bytes; PH_FILE_END. Answer to that: text, empty if it is good
    PH_FILE_PART,
    PH_FILE_END,
    PH_FETCH,       // app: a path; the guest sends PH_FETCHED with parts, the last one empty; id as asked
    PH_FETCHED,
    PH_APPS,        // guest asks, once, before HarmonyOS starts: which of its apps the user wants. Answer: text, see ios/guest/apps.h (Chosen)
};
typedef struct { uint32_t memory, camera; uint64_t room; int32_t w, h, pw, ph, stride, slots, err; float zoom; uint32_t frame, at; } PhoneCamera; // memory: the resource; asked for: w, h, pw, ph (photos). Answer: what it is, `slots` pictures of `frame` bytes each (NV21), then, at `at`, the photo
typedef struct { uint32_t id, len; int32_t err, raw, w, h, stride, rest; } PhonePhoto;                                                                  // raw: NV21, else JPEG
typedef struct { uint32_t memory, video, codec, rest; uint64_t room, out; } PhoneVideo;                                                                  // what goes in lies at 0, a finished picture at `out`
