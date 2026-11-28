// send_quit_event.c: sends kAEQuitApplication to a process, the event the
// Dock's Quit sends, or, with "logout", the one loginwindow sends each app
// during a logout (kAEQuitReason = kAELogOut).
//
//   send_quit_event PID [logout]
//
// Built by spec/native_macos/app_host_spec.cr with `xcrun clang`.
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: send_quit_event PID [logout]\n");
        return 2;
    }
    pid_t pid = (pid_t)atoi(argv[1]);
    int logout = argc > 2 && strcmp(argv[2], "logout") == 0;

    AEAddressDesc target;
    OSErr err = AECreateDesc(typeKernelProcessID, &pid, sizeof(pid), &target);
    if (err != noErr) return 1;

    AppleEvent event;
    err = AECreateAppleEvent(kCoreEventClass, kAEQuitApplication, &target, kAutoGenerateReturnID,
                             kAnyTransactionID, &event);
    AEDisposeDesc(&target);
    if (err != noErr) return 1;

    if (logout) {
        OSType reason = kAELogOut;
        err = AEPutAttributePtr(&event, kAEQuitReason, typeEnumerated, &reason, sizeof(reason));
        if (err != noErr) return 1;
    }

    OSStatus status = AESendMessage(&event, NULL, kAENoReply, kAEDefaultTimeout);
    AEDisposeDesc(&event);
    if (status != noErr) {
        fprintf(stderr, "AESendMessage failed: %d\n", (int)status);
        return 1;
    }
    return 0;
}
