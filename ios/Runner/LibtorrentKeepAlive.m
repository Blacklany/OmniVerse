// Keep libtorrent FFI symbols alive in the Runner binary.
// Dart resolves them via DynamicLibrary.process() / dlsym(RTLD_DEFAULT),
// so they must be linked in AND present in the dynamic symbol table
// (see libtorrent_exports.txt + -export_dynamic in OTHER_LDFLAGS).
// Without real references the linker dead-strips the static archive.
#import <Foundation/Foundation.h>

extern void lt_add_magnet(void);
extern void lt_add_torrent_file(void);
extern void lt_create_session(void);
extern void lt_destroy_session(void);
extern void lt_get_all_statuses(void);
extern void lt_get_all_stream_statuses(void);
extern void lt_get_file_count(void);
extern void lt_get_files(void);
extern void lt_get_status(void);
extern void lt_get_stream_status(void);
extern void lt_get_torrent_count(void);
extern void lt_last_error(void);
extern void lt_pause_torrent(void);
extern void lt_poll_alerts(void);
extern void lt_recheck_torrent(void);
extern void lt_remove_torrent(void);
extern void lt_resume_torrent(void);
extern void lt_set_download_limit(void);
extern void lt_set_file_priorities(void);
extern void lt_set_upload_limit(void);
extern void lt_start_stream(void);
extern void lt_stop_stream(void);
extern void lt_version(void);

__attribute__((used))
static void *const kLibtorrentKeepAlive[] = {
    (void *)lt_add_magnet,
    (void *)lt_add_torrent_file,
    (void *)lt_create_session,
    (void *)lt_destroy_session,
    (void *)lt_get_all_statuses,
    (void *)lt_get_all_stream_statuses,
    (void *)lt_get_file_count,
    (void *)lt_get_files,
    (void *)lt_get_status,
    (void *)lt_get_stream_status,
    (void *)lt_get_torrent_count,
    (void *)lt_last_error,
    (void *)lt_pause_torrent,
    (void *)lt_poll_alerts,
    (void *)lt_recheck_torrent,
    (void *)lt_remove_torrent,
    (void *)lt_resume_torrent,
    (void *)lt_set_download_limit,
    (void *)lt_set_file_priorities,
    (void *)lt_set_upload_limit,
    (void *)lt_start_stream,
    (void *)lt_stop_stream,
    (void *)lt_version
};

__attribute__((used))
void *OmniVerseLibtorrentKeepAlive(void) {
    return (void *)kLibtorrentKeepAlive;
}
