/* Operating-system primitives for the desktop save synchronization server. */
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE
#endif
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <winsock2.h>
#include <windows.h>
#include <bcrypt.h>
typedef SOCKET sync_socket;
#define INVALID_SYNC_SOCKET INVALID_SOCKET
#define SYNC_POLL WSAPoll
#else
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>
typedef int sync_socket;
#define INVALID_SYNC_SOCKET (-1)
#define SYNC_POLL poll
#endif

#define INVALID_SYNC_HANDLE ((intptr_t)-1)

int sr_sync_random(void *buffer, int length)
{
#ifdef _WIN32
    return BCryptGenRandom(NULL, buffer, (ULONG)length, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0;
#else
    FILE *entropy = fopen("/dev/urandom", "rb");
    if (entropy == NULL)
        return 0;
    size_t count = fread(buffer, 1, (size_t)length, entropy);
    fclose(entropy);
    return count == (size_t)length;
#endif
}

static int socket_error(void)
{
#ifdef _WIN32
    return WSAGetLastError();
#else
    return errno;
#endif
}

static void close_socket(sync_socket socket_handle)
{
#ifdef _WIN32
    closesocket(socket_handle);
#else
    close(socket_handle);
#endif
}

static int configure_socket(sync_socket socket_handle)
{
#ifdef _WIN32
    u_long nonblocking = 1;
    return ioctlsocket(socket_handle, FIONBIO, &nonblocking) == 0;
#else
    int flags = fcntl(socket_handle, F_GETFL);
    if (flags == -1 || fcntl(socket_handle, F_SETFL, flags | O_NONBLOCK) == -1 ||
        fcntl(socket_handle, F_SETFD, FD_CLOEXEC) == -1)
        return 0;
#ifdef SO_NOSIGPIPE
    int enabled = 1;
    if (setsockopt(socket_handle, SOL_SOCKET, SO_NOSIGPIPE, &enabled, sizeof(enabled)) != 0)
        return 0;
#endif
    return 1;
#endif
}

intptr_t sr_sync_listen(uint16_t port, int *error)
{
#ifdef _WIN32
    WSADATA data;
    *error = WSAStartup(MAKEWORD(2, 2), &data);
    if (*error != 0)
        return INVALID_SYNC_HANDLE;
    sync_socket listener = WSASocketW(AF_INET, SOCK_STREAM, IPPROTO_TCP, NULL, 0,
                                      WSA_FLAG_NO_HANDLE_INHERIT);
#else
    sync_socket listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
#endif

    if (listener != INVALID_SYNC_SOCKET) {
        struct sockaddr_in address = {0};
        address.sin_family = AF_INET;
        address.sin_port = htons(port);
#ifdef __APPLE__
        address.sin_len = sizeof(address);
#endif
        int enabled = 1;
#ifdef _WIN32
        int option = SO_EXCLUSIVEADDRUSE;
#else
        int option = SO_REUSEADDR;
#endif
        if (configure_socket(listener) &&
            setsockopt(listener, SOL_SOCKET, option, (const char *)&enabled, sizeof(enabled)) == 0 &&
            bind(listener, (struct sockaddr *)&address, sizeof(address)) == 0 &&
            listen(listener, 4) == 0)
            return (intptr_t)listener;
        *error = socket_error();
        close_socket(listener);
    } else {
        *error = socket_error();
    }
#ifdef _WIN32
    WSACleanup();
#endif
    return INVALID_SYNC_HANDLE;
}

void sr_sync_close_socket(intptr_t handle, int listener)
{
    close_socket((sync_socket)handle);
#ifdef _WIN32
    if (listener)
        WSACleanup();
#else
    (void)listener;
#endif
}

intptr_t sr_sync_accept(intptr_t handle)
{
    struct sockaddr_in peer;
#ifdef _WIN32
    int length = sizeof(peer);
#else
    socklen_t length = sizeof(peer);
#endif
    sync_socket client = accept((sync_socket)handle, (struct sockaddr *)&peer, &length);
    if (client == INVALID_SYNC_SOCKET)
        return INVALID_SYNC_HANDLE;

    uint32_t address = ntohl(peer.sin_addr.s_addr);
    uint32_t first = address >> 24;
    int local = first == 10 || first == 127 || address >> 16 == 0xc0a8 ||
                address >> 20 == 0xac1 || address >> 16 == 0xa9fe;
    if (!local || !configure_socket(client)) {
        close_socket(client);
        return INVALID_SYNC_HANDLE;
    }
    return (intptr_t)client;
}

int sr_sync_wait(intptr_t handle, int writing)
{
    struct pollfd descriptor = {0};
    descriptor.fd = (sync_socket)handle;
#ifdef _WIN32
    descriptor.events = writing ? POLLWRNORM : POLLRDNORM;
#else
    descriptor.events = writing ? POLLOUT : POLLIN;
#endif
    int ready = SYNC_POLL(&descriptor, 1, 100);
#ifdef _WIN32
    if (ready < 0 && socket_error() == WSAEINTR)
#else
    if (ready < 0 && socket_error() == EINTR)
#endif
        return 0;
    return ready;
}

/* -2 is retryable, -1 is an I/O error, and 0 is an orderly disconnect. */
int sr_sync_transfer(intptr_t handle, void *buffer, int size, int writing)
{
    int flags = 0;
#if defined(MSG_NOSIGNAL) && !defined(_WIN32)
    flags = MSG_NOSIGNAL;
#endif
    sync_socket socket_handle = (sync_socket)handle;
    int count = writing ? send(socket_handle, buffer, size, flags)
                        : recv(socket_handle, buffer, size, 0);
    if (count >= 0)
        return count;
    int error = socket_error();
#ifdef _WIN32
    if (error == WSAEWOULDBLOCK || error == WSAEINTR)
#else
    if (error == EAGAIN || error == EWOULDBLOCK || error == EINTR)
#endif
        return -2;
    return -1;
}

#ifdef _WIN32
/* The extended path syntax preserves Unicode and excludes DOS device aliases. */
static wchar_t *wide_path(const char *path)
{
    const wchar_t *prefix = L"\\\\?\\";
    size_t prefix_length = 4;
    if (strncmp(path, "\\\\?\\", 4) == 0) {
        prefix_length = 0;
    } else if (strncmp(path, "\\\\", 2) == 0) {
        prefix = L"\\\\?\\UNC\\";
        prefix_length = 8;
        path += 2;
    }
    int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (length == 0)
        return NULL;
    wchar_t *wide = malloc((prefix_length + (size_t)length) * sizeof(*wide));
    if (wide == NULL)
        return NULL;
    memcpy(wide, prefix, prefix_length * sizeof(*wide));
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide + prefix_length, length) == 0) {
        free(wide);
        return NULL;
    }
    return wide;
}
#endif

void sr_sync_close_file(intptr_t file)
{
#ifdef _WIN32
    CloseHandle((HANDLE)file);
#else
    close((int)file);
#endif
}

intptr_t sr_sync_open_read(const char *path, int64_t *size, int64_t *modified)
{
#ifdef _WIN32
    wchar_t *wide = wide_path(path);
    if (wide == NULL)
        return INVALID_SYNC_HANDLE;
    HANDLE file = CreateFileW(wide, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                              NULL, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    free(wide);
    if (file == INVALID_HANDLE_VALUE)
        return INVALID_SYNC_HANDLE;
    BY_HANDLE_FILE_INFORMATION info;
    if (GetFileType(file) == FILE_TYPE_DISK && GetFileInformationByHandle(file, &info) &&
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == 0) {
        uint64_t ticks = ((uint64_t)info.ftLastWriteTime.dwHighDateTime << 32) |
                         info.ftLastWriteTime.dwLowDateTime;
        *modified = (int64_t)(ticks / 10000) - INT64_C(11644473600000);
        *size = (int64_t)(((uint64_t)info.nFileSizeHigh << 32) | info.nFileSizeLow);
        return (intptr_t)file;
    }
#else
    int file = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (file < 0)
        return INVALID_SYNC_HANDLE;
    struct stat info;
    if (fstat(file, &info) == 0 && S_ISREG(info.st_mode)) {
#ifdef __APPLE__
        struct timespec time = info.st_mtimespec;
#else
        struct timespec time = info.st_mtim;
#endif
        *modified = (int64_t)time.tv_sec * 1000 + time.tv_nsec / 1000000;
        *size = info.st_size;
        return file;
    }
#endif
    sr_sync_close_file((intptr_t)file);
    return INVALID_SYNC_HANDLE;
}

intptr_t sr_sync_create_file(const char *path)
{
#ifdef _WIN32
    wchar_t *wide = wide_path(path);
    if (wide == NULL)
        return INVALID_SYNC_HANDLE;
    HANDLE file = CreateFileW(wide, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    free(wide);
    return (intptr_t)file;
#else
    return open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
#endif
}

int sr_sync_file_io(intptr_t file, void *buffer, int size, int writing)
{
#ifdef _WIN32
    DWORD count;
    BOOL success = writing ? WriteFile((HANDLE)file, buffer, (DWORD)size, &count, NULL)
                           : ReadFile((HANDLE)file, buffer, (DWORD)size, &count, NULL);
    return success ? (int)count : -1;
#else
    ssize_t count;
    do {
        count = writing ? write((int)file, buffer, (size_t)size) : read((int)file, buffer, (size_t)size);
    } while (count < 0 && errno == EINTR);
    return (int)count;
#endif
}

int sr_sync_rewind_file(intptr_t file)
{
#ifdef _WIN32
    LARGE_INTEGER start = {0};
    return SetFilePointerEx((HANDLE)file, start, NULL, FILE_BEGIN) != 0;
#else
    return lseek((int)file, 0, SEEK_SET) == 0;
#endif
}

int sr_sync_finish_file(intptr_t file, int64_t modified)
{
#ifdef _WIN32
    uint64_t ticks = ((uint64_t)modified + UINT64_C(11644473600000)) * 10000;
    FILETIME time = {(DWORD)ticks, (DWORD)(ticks >> 32)};
    return SetFileTime((HANDLE)file, NULL, NULL, &time) && FlushFileBuffers((HANDLE)file);
#else
    struct timespec times[2];
    times[0].tv_sec = (time_t)(modified / 1000);
    times[0].tv_nsec = (long)(modified % 1000) * 1000000;
    times[1] = times[0];
    return futimens((int)file, times) == 0 && fsync((int)file) == 0;
#endif
}

int sr_sync_replace_file(const char *source, const char *destination)
{
#ifdef _WIN32
    wchar_t *wide_source = wide_path(source), *wide_destination = wide_path(destination);
    int success = wide_source != NULL && wide_destination != NULL &&
                  MoveFileExW(wide_source, wide_destination, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
    free(wide_source);
    free(wide_destination);
    return success;
#else
    return rename(source, destination) == 0;
#endif
}

void sr_sync_remove_file(const char *path)
{
#ifdef _WIN32
    wchar_t *wide = wide_path(path);
    if (wide != NULL) {
        DeleteFileW(wide);
        free(wide);
    }
#else
    unlink(path);
#endif
}
