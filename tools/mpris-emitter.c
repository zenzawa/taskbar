/* Phase 8e test aid (NOT product code) — synthetic MPRIS player for verifying
 * MediaService and the preview media card end-to-end on a machine with no
 * real players (busctl --user list shows only activatable playerctld,
 * verified 2026-12-23). Mirrors tools/badge-emitter.c: holds the session-bus
 * connection open until killed or told to Quit.
 *
 * Registers org.mpris.MediaPlayer2.clankertest on /org/mpris/MediaPlayer2 with
 * the two MPRIS interfaces plus org.freedesktop.DBus.Properties (Get/GetAll).
 * DesktopEntry is "chromium.desktop" so it matches the taskbar's chromium tile
 * (tile AppId "chromium"); Identity is "Clanker Test Player" for the identity
 * fallback path. Play/Pause/PlayPause/Stop/Next/Previous/Seek/SetPosition log
 * a CALL line to stdout and emit PropertiesChanged, so UI button clicks are
 * verifiable from the emitter's log.
 *
 * Build (same nix dbus 1.16.2 paths as badge-emitter):
 *   gcc -O2 -o /tmp/mpris-emitter tools/mpris-emitter.c \
 *       -I/nix/store/l7viwvf7s8b34widh59qlibbb5fv6irz-dbus-1.16.2-dev/include/dbus-1.0 \
 *       -I/nix/store/ndadbpc4s7b5j2l9vsm2jw8pzfyn8r0v-dbus-1.16.2-lib/lib/dbus-1.0/include \
 *       -L/nix/store/ndadbpc4s7b5j2l9vsm2jw8pzfyn8r0v-dbus-1.16.2-lib/lib \
 *       -Wl,-rpath,/nix/store/ndadbpc4s7b5j2l9vsm2jw8pzfyn8r0v-dbus-1.16.2-lib/lib \
 *       -ldbus-1
 *
 * Run:  /tmp/mpris-emitter &        (kill by pid, or D-Bus Quit)
 */
#include <dbus/dbus.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define BUS_NAME "org.mpris.MediaPlayer2.clankertest"
#define OBJ_PATH "/org/mpris/MediaPlayer2"
#define IFACE_ROOT "org.mpris.MediaPlayer2"
#define IFACE_PLAYER "org.mpris.MediaPlayer2.Player"
#define PROPS_IFACE "org.freedesktop.DBus.Properties"

/* ---- fake player state ---- */
static const char *IDENTITY = "Clanker Test Player";
static const char *DESKTOP_ENTRY = "chromium.desktop";
static bool playing = false;
static int64_t position_us = 0;
static const int64_t LENGTH_US = 245000000; /* 4:05 */
static bool quit_flag = false;

/* Append a (string key, string value) dict entry. */
static void add_str_entry(DBusMessageIter *dict, const char *key, const char *val) {
    DBusMessageIter de, va;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &de);
    dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, "s", &va);
    dbus_message_iter_append_basic(&va, DBUS_TYPE_STRING, &val);
    dbus_message_iter_close_container(&de, &va);
    dbus_message_iter_close_container(dict, &de);
}

/* Variant signature for a property name (shared by Get/GetAll/PropertiesChanged). */
static const char *prop_sig(const char *name) {
    if (strcmp(name, "Rate") == 0) return "d";
    if (strcmp(name, "Position") == 0 || strcmp(name, "MinimumPosition") == 0
        || strcmp(name, "MaximumPosition") == 0) return "x";
    if (strcmp(name, "Metadata") == 0) return "a{sv}";
    if (strcmp(name, "SupportedUriSchemes") == 0) return "as";
    if (strcmp(name, "CanControl") == 0 || strcmp(name, "CanRaise") == 0
        || strcmp(name, "HasTrackList") == 0 || strcmp(name, "Seekable") == 0
        || strcmp(name, "CanPlay") == 0 || strcmp(name, "CanPause") == 0
        || strcmp(name, "CanGoNext") == 0 || strcmp(name, "CanGoPrevious") == 0
        || strcmp(name, "CanSeek") == 0) return "b";
    return "s";
}

/* Append the current value of one property into an already-opened variant. */
static void append_prop_value(DBusMessageIter *va, const char *iface, const char *name) {
    if (strcmp(iface, IFACE_ROOT) == 0) {
        if (strcmp(name, "Identity") == 0) { dbus_message_iter_append_basic(va, DBUS_TYPE_STRING, &IDENTITY); return; }
        if (strcmp(name, "DesktopEntry") == 0) { dbus_message_iter_append_basic(va, DBUS_TYPE_STRING, &DESKTOP_ENTRY); return; }
        if (strcmp(name, "CanControl") == 0 || strcmp(name, "CanRaise") == 0
            || strcmp(name, "HasTrackList") == 0) {
            dbus_bool_t t = TRUE; dbus_message_iter_append_basic(va, DBUS_TYPE_BOOLEAN, &t); return;
        }
        if (strcmp(name, "SupportedUriSchemes") == 0) {
            DBusMessageIter arr;
            dbus_message_iter_open_container(va, DBUS_TYPE_ARRAY, "s", &arr);
            dbus_message_iter_close_container(va, &arr);
            return;
        }
        return;
    }
    if (strcmp(iface, IFACE_PLAYER) != 0) return;
    {
        const char *status = playing ? "Playing" : "Paused";
        if (strcmp(name, "PlaybackStatus") == 0) { dbus_message_iter_append_basic(va, DBUS_TYPE_STRING, &status); return; }
        if (strcmp(name, "LoopStatus") == 0) { const char *l = "None"; dbus_message_iter_append_basic(va, DBUS_TYPE_STRING, &l); return; }
        if (strcmp(name, "Rate") == 0) { double r = 1.0; dbus_message_iter_append_basic(va, DBUS_TYPE_DOUBLE, &r); return; }
        if (strcmp(name, "MinimumPosition") == 0) { int64_t z = 0; dbus_message_iter_append_basic(va, DBUS_TYPE_INT64, &z); return; }
        if (strcmp(name, "MaximumPosition") == 0) { dbus_message_iter_append_basic(va, DBUS_TYPE_INT64, &LENGTH_US); return; }
        if (strcmp(name, "Position") == 0) { dbus_message_iter_append_basic(va, DBUS_TYPE_INT64, &position_us); return; }
        if (strcmp(name, "Seekable") == 0 || strcmp(name, "CanPlay") == 0 || strcmp(name, "CanPause") == 0
            || strcmp(name, "CanControl") == 0 || strcmp(name, "CanGoNext") == 0
            || strcmp(name, "CanGoPrevious") == 0 || strcmp(name, "CanSeek") == 0) {
            dbus_bool_t t = TRUE; dbus_message_iter_append_basic(va, DBUS_TYPE_BOOLEAN, &t); return;
        }
        if (strcmp(name, "Metadata") == 0) {
            /* a{sv}: mpris:trackid(o), mpris:length(x), mpris:artUrl(s),
             * xesam:title(s), xesam:artist(as), xesam:album(s) */
            DBusMessageIter arr;
            dbus_message_iter_open_container(va, DBUS_TYPE_ARRAY, "{sv}", &arr);
            {
                const char *tid = "/org/mpris/MediaPlayer2/TrackList/1";
                DBusMessageIter de, v;
                dbus_message_iter_open_container(&arr, DBUS_TYPE_DICT_ENTRY, NULL, &de);
                const char *k = "mpris:trackid";
                dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &k);
                dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, "o", &v);
                dbus_message_iter_append_basic(&v, DBUS_TYPE_OBJECT_PATH, &tid);
                dbus_message_iter_close_container(&de, &v);
                dbus_message_iter_close_container(&arr, &de);
            }
            {
                DBusMessageIter de, v;
                const char *k = "mpris:length";
                dbus_message_iter_open_container(&arr, DBUS_TYPE_DICT_ENTRY, NULL, &de);
                dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &k);
                dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, "x", &v);
                dbus_message_iter_append_basic(&v, DBUS_TYPE_INT64, &LENGTH_US);
                dbus_message_iter_close_container(&de, &v);
                dbus_message_iter_close_container(&arr, &de);
            }
            add_str_entry(&arr, "mpris:artUrl", "");
            add_str_entry(&arr, "xesam:title", "Clanker Test Track");
            {
                DBusMessageIter de, v, sa;
                const char *k = "xesam:artist";
                dbus_message_iter_open_container(&arr, DBUS_TYPE_DICT_ENTRY, NULL, &de);
                dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &k);
                dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, "as", &v);
                dbus_message_iter_open_container(&v, DBUS_TYPE_ARRAY, "s", &sa);
                const char *artist = "Clanker";
                dbus_message_iter_append_basic(&sa, DBUS_TYPE_STRING, &artist);
                dbus_message_iter_close_container(&v, &sa);
                dbus_message_iter_close_container(&de, &v);
                dbus_message_iter_close_container(&arr, &de);
            }
            add_str_entry(&arr, "xesam:album", "Test Album");
            dbus_message_iter_close_container(va, &arr);
            return;
        }
    }
}

static const char *ROOT_KEYS[] = { "Identity", "DesktopEntry", "CanControl", "CanRaise",
                                   "HasTrackList", "SupportedUriSchemes" };
static const char *PLAYER_KEYS[] = { "PlaybackStatus", "Metadata", "LoopStatus", "Rate",
                                     "MinimumPosition", "MaximumPosition", "Position", "Seekable",
                                     "CanPlay", "CanPause", "CanControl", "CanGoNext",
                                     "CanGoPrevious", "CanSeek" };

static void emit_props(DBusConnection *conn, const char *iface, const char **keys, int nkeys) {
    /* Per the D-Bus spec the PropertiesChanged signal lives on
     * org.freedesktop.DBus.Properties; the interface whose properties changed
     * goes in the FIRST BODY STRING argument only. (Putting it in the message
     * header interface was a one-line bug that made Quickshell's subscription
     * never match — found 2026-12-24, see mpris-problem-notes.md.) */
    DBusMessage *msg = dbus_message_new_signal(OBJ_PATH, PROPS_IFACE, "PropertiesChanged");
    if (!msg) return;
    DBusMessageIter iter, dict;
    dbus_message_iter_init_append(msg, &iter);
    dbus_message_iter_append_basic(&iter, DBUS_TYPE_STRING, &iface);
    dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict);
    for (int i = 0; i < nkeys; i++) {
        const char *k = keys[i];
        DBusMessageIter de, va;
        dbus_message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, NULL, &de);
        dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &k);
        dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, prop_sig(k), &va);
        append_prop_value(&va, iface, k);
        dbus_message_iter_close_container(&de, &va);
        dbus_message_iter_close_container(&dict, &de);
    }
    dbus_message_iter_close_container(&iter, &dict);
    {
        DBusMessageIter arr; /* trailing empty string array */
        dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "s", &arr);
        dbus_message_iter_close_container(&iter, &arr);
    }
    dbus_connection_send(conn, msg, NULL);
    dbus_connection_flush(conn);
    dbus_message_unref(msg);
}

/* MPRIS2 position changes are announced with the Seeked signal on the Player
 * interface (clients poll Get("Position")); not via PropertiesChanged. */
static void emit_seeked(DBusConnection *conn) {
    DBusMessage *msg = dbus_message_new_signal(OBJ_PATH, IFACE_PLAYER, "Seeked");
    if (!msg) return;
    DBusMessageIter iter;
    dbus_message_iter_init_append(msg, &iter);
    dbus_message_iter_append_basic(&iter, DBUS_TYPE_INT64, &position_us);
    dbus_connection_send(conn, msg, NULL);
    dbus_connection_flush(conn);
    dbus_message_unref(msg);
}

static void send_error(DBusConnection *conn, DBusMessage *msg, const char *name, const char *text) {
    DBusMessage *err = dbus_message_new_error(msg, name, text);
    if (err) { dbus_connection_send(conn, err, NULL); dbus_message_unref(err); }
}

static bool known_prop(const char *iface, const char *prop) {
    int n;
    const char **keys;
    if (strcmp(iface, IFACE_ROOT) == 0) { keys = ROOT_KEYS; n = (int)(sizeof(ROOT_KEYS) / sizeof(char *)); }
    else if (strcmp(iface, IFACE_PLAYER) == 0) { keys = PLAYER_KEYS; n = (int)(sizeof(PLAYER_KEYS) / sizeof(char *)); }
    else return false;
    for (int i = 0; i < n; i++) if (strcmp(keys[i], prop) == 0) return true;
    return false;
}

static DBusHandlerResult dispatch(DBusConnection *conn, DBusMessage *msg, void *data) {
    const char *path = dbus_message_get_path(msg);
    const char *iface = dbus_message_get_interface(msg);
    const char *member = dbus_message_get_member(msg);
    if (!path || !member) return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    if (strcmp(path, OBJ_PATH) != 0) return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;

    if (iface && strcmp(iface, PROPS_IFACE) == 0) {
        if (strcmp(member, "Get") == 0 || strcmp(member, "GetAll") == 0) {
            const char *want_iface = NULL, *want_prop = NULL;
            if (strcmp(member, "Get") == 0) {
                dbus_message_get_args(msg, NULL, DBUS_TYPE_STRING, &want_iface,
                                      DBUS_TYPE_STRING, &want_prop, DBUS_TYPE_INVALID);
            } else {
                dbus_message_get_args(msg, NULL, DBUS_TYPE_STRING, &want_iface, DBUS_TYPE_INVALID);
            }
            if (!want_iface) return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
            if (strcmp(member, "Get") == 0 && !known_prop(want_iface, want_prop ? want_prop : "")) {
                send_error(conn, msg, DBUS_ERROR_INVALID_ARGS, "unknown property");
                return DBUS_HANDLER_RESULT_HANDLED;
            }
            DBusMessage *rep = dbus_message_new_method_return(msg);
            DBusMessageIter iter;
            dbus_message_iter_init_append(rep, &iter);
            if (strcmp(member, "Get") == 0) {
                DBusMessageIter va;
                dbus_message_iter_open_container(&iter, DBUS_TYPE_VARIANT, prop_sig(want_prop), &va);
                append_prop_value(&va, want_iface, want_prop);
                dbus_message_iter_close_container(&iter, &va);
            } else {
                DBusMessageIter dict;
                const char **keys = NULL;
                int n = 0;
                if (strcmp(want_iface, IFACE_ROOT) == 0) { keys = ROOT_KEYS; n = (int)(sizeof(ROOT_KEYS) / sizeof(char *)); }
                else if (strcmp(want_iface, IFACE_PLAYER) == 0) { keys = PLAYER_KEYS; n = (int)(sizeof(PLAYER_KEYS) / sizeof(char *)); }
                else { dbus_message_unref(rep); send_error(conn, msg, DBUS_ERROR_INVALID_ARGS, "unknown interface"); return DBUS_HANDLER_RESULT_HANDLED; }
                dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict);
                for (int i = 0; i < n; i++) {
                    DBusMessageIter de, va;
                    dbus_message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, NULL, &de);
                    dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &keys[i]);
                    dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, prop_sig(keys[i]), &va);
                    append_prop_value(&va, want_iface, keys[i]);
                    dbus_message_iter_close_container(&de, &va);
                    dbus_message_iter_close_container(&dict, &de);
                }
                dbus_message_iter_close_container(&iter, &dict);
            }
            dbus_connection_send(conn, rep, NULL);
            dbus_message_unref(rep);
            return DBUS_HANDLER_RESULT_HANDLED;
        }
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }

    if (iface && strcmp(iface, IFACE_PLAYER) == 0) {
        printf("CALL %s\n", member); fflush(stdout);
        if (strcmp(member, "Play") == 0 || strcmp(member, "Pause") == 0
            || strcmp(member, "PlayPause") == 0 || strcmp(member, "Stop") == 0) {
            if (strcmp(member, "Play") == 0) playing = true;
            else if (strcmp(member, "Pause") == 0) playing = false;
            else if (strcmp(member, "PlayPause") == 0) playing = !playing;
            else { playing = false; position_us = 0; }
            const char *k1 = "PlaybackStatus";
            emit_props(conn, IFACE_PLAYER, &k1, 1);
            if (strcmp(member, "Stop") == 0) emit_seeked(conn);
        } else if (strcmp(member, "Next") == 0 || strcmp(member, "Previous") == 0) {
            position_us = 0;
            emit_seeked(conn);
        } else if (strcmp(member, "Seek") == 0) {
            int64_t off = 0;
            dbus_message_get_args(msg, NULL, DBUS_TYPE_INT64, &off, DBUS_TYPE_INVALID);
            position_us = position_us + off < 0 ? 0 : position_us + off;
            emit_seeked(conn);
        } else if (strcmp(member, "SetPosition") == 0) {
            const char *op = NULL; int64_t pos = 0;
            dbus_message_get_args(msg, NULL, DBUS_TYPE_OBJECT_PATH, &op,
                                  DBUS_TYPE_INT64, &pos, DBUS_TYPE_INVALID);
            position_us = pos < 0 ? 0 : pos;
            emit_seeked(conn);
        } else if (strcmp(member, "OpenUri") == 0 || strcmp(member, "Raise") == 0) {
            /* logged above; no state change */
        } else {
            send_error(conn, msg, DBUS_ERROR_UNKNOWN_METHOD, member);
            return DBUS_HANDLER_RESULT_HANDLED;
        }
        DBusMessage *rep = dbus_message_new_method_return(msg);
        dbus_connection_send(conn, rep, NULL);
        dbus_message_unref(rep);
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    if (iface && strcmp(iface, IFACE_ROOT) == 0) {
        printf("CALL root.%s\n", member); fflush(stdout);
        if (strcmp(member, "Quit") == 0) quit_flag = true;
        DBusMessage *rep = dbus_message_new_method_return(msg);
        dbus_connection_send(conn, rep, NULL);
        dbus_message_unref(rep);
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

int main(void) {
    DBusError err;
    dbus_error_init(&err);
    DBusConnection *conn = dbus_bus_get(DBUS_BUS_SESSION, &err);
    if (!conn || dbus_error_is_set(&err)) {
        fprintf(stderr, "bus connect failed: %s\n", err.message ? err.message : "?");
        return 1;
    }
    int reply = dbus_bus_request_name(conn, BUS_NAME, DBUS_NAME_FLAG_DO_NOT_QUEUE, &err);
    if (dbus_error_is_set(&err)) {
        fprintf(stderr, "name request failed: %s\n", err.message);
        dbus_error_free(&err);
        return 1;
    }
    if (reply != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER) {
        fprintf(stderr, "name not primary owner (reply %d)\n", reply);
        return 1;
    }
    static const DBusObjectPathVTable vt = { .unregister_function = NULL, .message_function = dispatch };
    if (!dbus_connection_register_object_path(conn, OBJ_PATH, &vt, NULL)) {
        fprintf(stderr, "object path registration failed\n");
        return 1;
    }
    printf("mpris-emitter ready as %s on %s\n", BUS_NAME, OBJ_PATH); fflush(stdout);
    while (!quit_flag) {
        if (!dbus_connection_read_write(conn, 200)) break;
        dbus_connection_dispatch(conn);
    }
    dbus_connection_flush(conn);
    dbus_connection_close(conn);
    return 0;
}