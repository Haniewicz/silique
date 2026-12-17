#ifndef RUNNER_CLIPBOARD_CHANNEL_H_
#define RUNNER_CLIPBOARD_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>

// Registers the native image clipboard channel (`silique.notes/clipboard`) on
// the engine rendering into |view|.
//
// Call exactly once on the GTK main thread, after the view owns a running
// engine (the runners call it right after fl_register_plugins()). The channel
// is owned by the engine's binary messenger afterwards, so callers do not need
// to keep the returned pointer.
void silique_clipboard_channel_register(FlView* view);

#endif  // RUNNER_CLIPBOARD_CHANNEL_H_
