#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

// Acquires the per-session mutex that guards against multiple instances.
// Returns true if this process is the primary instance, or false if another
// instance already owns the mutex.
bool AcquireSingleInstanceMutex();

// Creates the hidden top-level window that receives activation requests from
// later launches. Must be called on the thread that runs the message loop.
// Returns true if the window was created.
bool CreateSingleInstanceWindow(HINSTANCE instance);

// Registers the application's main window so that activation requests can
// bring it to the foreground. A request that arrived before the window existed
// is handled immediately.
void SetSingleInstanceMainWindow(HWND window);

// Asks the primary instance to bring its main window to the foreground.
// Retries for a short while because the primary instance may still be creating
// its window right after startup. Returns true if the request was delivered.
bool ActivateExistingInstance();

// Marks the process as shutting down. Activation requests received from then on
// are ignored, so the hidden window is not shown again while the shutdown
// finishes.
void SetSingleInstanceQuitting(bool quitting);

// Returns true while the process is shutting down.
bool IsSingleInstanceQuitting();

// Releases the mutex acquired by AcquireSingleInstanceMutex(). For the primary
// instance it also destroys the hidden window and unregisters its class.
void ReleaseSingleInstance();

#endif  // RUNNER_SINGLE_INSTANCE_H_
