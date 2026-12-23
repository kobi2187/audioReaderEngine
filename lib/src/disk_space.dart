import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef _StatvfsC = Int32 Function(Pointer<Utf8>, Pointer<Uint8>);
typedef _StatvfsDart = int Function(Pointer<Utf8>, Pointer<Uint8>);

/// Bytes free for this app on the file system holding [path]; null if it can't be told.
/// libc statvfs: on 64-bit Linux and Android, f_frsize is the 2nd field and f_bavail the 5th,
/// all 8 bytes wide (the app ships for arm64 only).
int? freeBytes(String path) {
  if (!(Platform.isAndroid || Platform.isLinux) || sizeOf<IntPtr>() != 8) return null;
  try {
    final statvfs = DynamicLibrary.process().lookupFunction<_StatvfsC, _StatvfsDart>('statvfs');
    final buf = calloc<Uint8>(256), p = path.toNativeUtf8();
    try {
      if (statvfs(p, buf) != 0) return null;
      final fields = buf.cast<Uint64>();
      return fields[1] * fields[4];
    } finally {
      calloc.free(buf);
      calloc.free(p);
    }
  } catch (_) {
    return null;
  }
}
