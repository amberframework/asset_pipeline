// send_quit_event.c: sends kAEQuitApplication to a process, the event the
// Dock's Quit sends, or, with a reason, the one loginwindow sends each app
// during a logout, restart or shutdown (kAEQuitReason).
//
//   send_quit_event PID [logout|restart|shutdown|really_logout|restart_dialog|shutdown_dialog]
//
// Built by spec/native_macos/app_host_spec.cr with `xcrun clang`.
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: send_quit_event PID [logout|restart|shutdown|really_logout|restart_dialog|shutdown_dialog]\n");
        return 2;
    }
    pid_t pid = (pid_t)atoi(argv[1]);
    OSType reason = 0;
    if (argc > 2) {
        if (strcmp(argv[2], "logout") == 0) reason = kAELogOut;
        else if (strcmp(argv[2], "restart") == 0) reason = kAERestart;
        else if (strcmp(argv[2], "shutdown") == 0) reason = kAEShutDown;
        else if (strcmp(argv[2], "really_logout") == 0) reason = kAEReallyLogOut;
        else if (strcmp(argv[2], "restart_dialog") == 0) reason = kAEShowRestartDialog;
        else if (strcmp(argv[2], "shutdown_dialog") == 0) reason = kAEShowShutdownDialog;
        else {
            fprintf(stderr, "unknown reason: %s\n", argv[2]);
            return 2;
        }
    }

    AEAddressDesc target;
    OSErr err = AECreateDesc(typeKernelProcessID, &pid, sizeof(pid), &target);
    if (err != noErr) return 1;

    AppleEvent event;
    err = AECreateAppleEvent(kCoreEventClass, kAEQuitApplication, &target, kAutoGenerateReturnID,
                             kAnyTransactionID, &event);
    AEDisposeDesc(&target);
    if (err != noErr) return 1;

    if (reason) {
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
