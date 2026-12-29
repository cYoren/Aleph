/// Free space on the filesystem that holds a path.
///
/// `dart:io` has no disk-space API, so this calls the C library's `statvfs`
/// directly. Only the first five fields of `struct statvfs` are read
/// (`f_bsize`, `f_frsize`, `f_blocks`, `f_bfree`, `f_bavail`), which have the
/// same layout on 64-bit Android, Linux, iOS and macOS, and on 32-bit Android
/// with 32-bit words. Returns null when the platform or call is unavailable so
/// the caller can still try the unpack and report the real failure.
library;

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _StatvfsC = ffi.Int32 Function(
  ffi.Pointer<ffi.Char>,
  ffi.Pointer<ffi.Uint8>,
);
typedef _StatvfsDart = int Function(
  ffi.Pointer<ffi.Char>,
  ffi.Pointer<ffi.Uint8>,
);

ffi.DynamicLibrary? _libc() {
  if (Platform.isAndroid) {
    try {
      return ffi.DynamicLibrary.open('libc.so');
    } catch (_) {
      return null;
    }
  }
  if (Platform.isLinux) {
    for (final name in ['libc.so.6', 'libc.so']) {
      try {
        return ffi.DynamicLibrary.open(name);
      } catch (_) {}
    }
    return null;
  }
  if (Platform.isIOS || Platform.isMacOS) {
    try {
      return ffi.DynamicLibrary.process();
    } catch (_) {
      return null;
    }
  }
  return null;
}

Future<int?> freeDiskBytes(String path) async {
  try {
    final library = _libc();
    if (library == null) return null;
    final statvfs = library.lookupFunction<_StatvfsC, _StatvfsDart>('statvfs');
    final pathPointer = path.toNativeUtf8();
    final buffer = calloc<ffi.Uint8>(256);
    try {
      if (statvfs(pathPointer.cast(), buffer) != 0) return null;
      final int frsize;
      final int bavail;
      if (ffi.sizeOf<ffi.IntPtr>() == 8) {
        final words = buffer.cast<ffi.Uint64>().asTypedList(8);
        frsize = words[1];
        bavail = words[4];
      } else {
        final words = buffer.cast<ffi.Uint32>().asTypedList(8);
        frsize = words[1];
        bavail = words[4];
      }
      if (frsize <= 0 || bavail < 0) return null;
      return frsize * bavail;
    } finally {
      calloc.free(pathPointer);
      calloc.free(buffer);
    }
  } catch (_) {
    return null;
  }
}
