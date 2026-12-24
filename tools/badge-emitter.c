/* Phase 8d test aid (NOT product code) — persistent Unity LauncherEntry
 * emitter for verifying BadgeService end-to-end without a real publishing
 * app. Plasma 6.6 dropped Unity support and nothing on this session emits
 * com.canonical.Unity.LauncherEntry signals (verified 2026-12-23), so a
 * synthetic emitter is the only route to the §7.14 exit criteria.
 *
 * Unlike one-shot `gdbus emit` (whose sender exits immediately, which per
 * reference-dock semantics would drop the badge), this holds the session-
 * bus connection open until "quit"/EOF, so badges persist like a real app's.
 * Reads simple commands from stdin and emits one Update signal per command
 * (partial updates exercise BadgeService's merge path):
 *
 *   count 7               unread count
 *   count-visible true    show/hide the count
 *   progress .65          0..1
 *   progress-visible true show/hide the bar
 *   urgent true           demands-attention flag
 *   clear                 send all five properties cleared
 *   quit                  exit (connection drops)
 *
 * Build (re-derive the dbus paths per rebuild — never pin store hashes; they
 * break on every dbus upgrade, and dbus is NOT in the system profile closure
 * /run/current-system/sw, verified 2026-12-24). Derive dev/lib from nixpkgs
 * with your usual invocation (e.g. `nix build --no-link --print-out-paths
 * nixpkgs#dbus.dev` / `...#dbus.lib`, adjusting the ref form as needed); the
 * lib output also carries the arch-specific header; rpath so the binary finds
 * libdbus at runtime:
 *   gcc -O2 -o /tmp/badge-emitter tools/badge-emitter.c \
 *       -I<dbus-dev>/include/dbus-1.0 \
 *       -I<dbus-lib>/lib/dbus-1.0/include \
 *       -L<dbus-lib>/lib \
 *       -Wl,-rpath,<dbus-lib>/lib \
 *       -ldbus-1
 *
 * Run (a background sleep holds the fifo open so the emitter never sees EOF):
 *   mkfifo /tmp/be-in
 *   /tmp/badge-emitter chromium.desktop < /tmp/be-in &
 *   sleep 100000 > /tmp/be-in &
 *   echo 'count 7'           > /tmp/be-in
 *   echo 'count-visible true' > /tmp/be-in
 *   ...
 *   echo 'quit'              > /tmp/be-in
 */
#include <dbus/dbus.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define OBJ_PATH "/"
#define IFACE "com.canonical.Unity.LauncherEntry"
#define MEMBER "Update"

/* Append one (string key, variant value) dict entry to an a{sv} iterator. */
static void add_entry(DBusMessageIter *dict, const char *key,
                      int type, const char *sig, const void *val) {
    DBusMessageIter de, va;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &de);
    dbus_message_iter_append_basic(&de, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&de, DBUS_TYPE_VARIANT, sig, &va);
    dbus_message_iter_append_basic(&va, type, val);
    dbus_message_iter_close_container(&de, &va);
    dbus_message_iter_close_container(dict, &de);
}

static void send_msg(DBusConnection *conn, DBusMessage *msg) {
    if (!dbus_connection_send(conn, msg, NULL))
        fprintf(stderr, "send failed\n");
    dbus_connection_flush(conn);
    dbus_message_unref(msg);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: badge-emitter <desktop-id|application://uri>\n");
        return 2;
    }
    char uri[512];
    if (strncmp(argv[1], "application://", 12) == 0)
        snprintf(uri, sizeof(uri), "%s", argv[1]);
    else
        snprintf(uri, sizeof(uri), "application://%s", argv[1]);

    DBusError err;
    dbus_error_init(&err);
    DBusConnection *conn = dbus_bus_get_private(DBUS_BUS_SESSION, &err);
    if (dbus_error_is_set(&err)) {
        fprintf(stderr, "session bus: %s\n", err.message);
        return 1;
    }
    printf("connected; emitting for %s\n", uri);
    fflush(stdout);

    char line[256];
    while (fgets(line, sizeof(line), stdin)) {
        size_t n = strlen(line);
        while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r' || line[n - 1] == ' '))
            line[--n] = 0;
        if (n == 0) continue;

        char cmd[64], val[128];
        int ntok = sscanf(line, "%63s %127s", cmd, val);
        if (strcmp(cmd, "quit") == 0) break;

        DBusMessage *msg = dbus_message_new_signal(OBJ_PATH, IFACE, MEMBER);
        if (msg == NULL) { fprintf(stderr, "oom\n"); break; }
        DBusMessageIter outer, arr;
        dbus_message_iter_init_append(msg, &outer);
        // append_basic wants the address of a char* variable (not the array).
        const char *uri_ptr = uri;
        dbus_message_iter_append_basic(&outer, DBUS_TYPE_STRING, &uri_ptr);
        dbus_message_iter_open_container(&outer, DBUS_TYPE_ARRAY, "{sv}", &arr);

        if (strcmp(cmd, "clear") == 0) {
            int32_t c = 0; double p = 0.0; int32_t f = 0;
            add_entry(&arr, "count", DBUS_TYPE_INT32, "i", &c);
            add_entry(&arr, "count-visible", DBUS_TYPE_BOOLEAN, "b", &f);
            add_entry(&arr, "progress", DBUS_TYPE_DOUBLE, "d", &p);
            add_entry(&arr, "progress-visible", DBUS_TYPE_BOOLEAN, "b", &f);
            add_entry(&arr, "urgent", DBUS_TYPE_BOOLEAN, "b", &f);
        } else if (ntok == 2 &&
                   (strcmp(cmd, "count") == 0 || strcmp(cmd, "progress") == 0 ||
                    strcmp(cmd, "count-visible") == 0 || strcmp(cmd, "progress-visible") == 0 ||
                    strcmp(cmd, "urgent") == 0)) {
            if (strcmp(cmd, "count") == 0) {
                int32_t v = (int32_t)strtol(val, NULL, 10);
                add_entry(&arr, "count", DBUS_TYPE_INT32, "i", &v);
            } else if (strcmp(cmd, "progress") == 0) {
                double v = strtod(val, NULL);
                add_entry(&arr, "progress", DBUS_TYPE_DOUBLE, "d", &v);
            } else {
                int32_t v = (strcmp(val, "true") == 0 || strcmp(val, "1") == 0) ? 1 : 0;
                add_entry(&arr, cmd, DBUS_TYPE_BOOLEAN, "b", &v);
            }
        } else {
            fprintf(stderr, "line: <count|progress|count-visible|progress-visible|urgent> "
                            "<value> | clear | quit\n");
            dbus_message_iter_close_container(&outer, &arr);
            dbus_message_unref(msg);
            continue;
        }
        dbus_message_iter_close_container(&outer, &arr);
        send_msg(conn, msg);
        printf("emitted: %s\n", line);
        fflush(stdout);
    }
    dbus_connection_close(conn);
    dbus_connection_unref(conn);
    printf("bye\n");
    return 0;
}
