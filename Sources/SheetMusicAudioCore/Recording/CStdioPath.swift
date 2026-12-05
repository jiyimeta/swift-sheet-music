import SheetMusicFoundation
#if os(Windows)
    import WinSDK
#endif

/// The C stdio calls this package makes with a file path, taking the path as the Unicode string it is on every
/// platform.
///
/// Swift hands a C `char *` path over as UTF-8, and Windows' narrow CRT calls (`fopen`, `remove`, `rename`) read it
/// in the system's ANSI code page instead: a path with any character outside ASCII — a user folder named in
/// Japanese, say — names a different file there, or none, unless the system code page is UTF-8. So on Windows these
/// go through the wide calls with the path as UTF-16; elsewhere they are the plain C calls.
package enum CStdioPath {
    /// `fopen(path, mode)`.
    package static func openFile(_ path: String, mode: String) -> CFile? {
        #if os(Windows)
            path.withCString(encodedAs: UTF16.self) { widePath in
                mode.withCString(encodedAs: UTF16.self) { wideMode in _wfopen(widePath, wideMode) }
            }
        #else
            fopen(path, mode)
        #endif
    }

    /// `remove(path)`: 0 when the file is gone.
    @discardableResult
    package static func removeFile(_ path: String) -> Int32 {
        #if os(Windows)
            path.withCString(encodedAs: UTF16.self) { _wremove($0) }
        #else
            remove(path)
        #endif
    }

    /// Moves `source` to `destination`, replacing a file there, in one step. Returns 0, or the platform's error code:
    /// the C `errno`, or on Windows the Win32 error. Windows' `rename` refuses an existing destination, so there this
    /// is `MoveFileExW` with `MOVEFILE_REPLACE_EXISTING`.
    package static func moveReplacing(_ source: String, to destination: String) -> Int32 {
        #if os(Windows)
            let moved = source.withCString(encodedAs: UTF16.self) { wideSource in
                destination.withCString(encodedAs: UTF16.self) { wideDestination in
                    MoveFileExW(wideSource, wideDestination, DWORD(MOVEFILE_REPLACE_EXISTING))
                }
            }
            return moved ? 0 : Int32(bitPattern: GetLastError())
        #else
            rename(source, destination) == 0 ? 0 : cErrno
        #endif
    }
}
