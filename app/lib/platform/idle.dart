import 'dart:ffi';
import 'dart:io';

/// How long the user has made no keyboard or mouse input.
abstract class IdleSource {
  /// null when the platform can't tell.
  Duration? idleTime();
}

/// No idle detection (platforms other than Windows for now).
class NoIdleSource implements IdleSource {
  const NoIdleSource();
  @override
  Duration? idleTime() => null;
}

/// Windows: GetLastInputInfo from user32, compared with GetTickCount.
class WindowsIdleSource implements IdleSource {
  late final int Function(Pointer<_LastInputInfo>) _getLastInputInfo;
  late final int Function() _getTickCount;
  final Pointer<_LastInputInfo> _info = _alloc();

  WindowsIdleSource() {
    final user32 = DynamicLibrary.open('user32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    _getLastInputInfo = user32
        .lookupFunction<
          Int32 Function(Pointer<_LastInputInfo>),
          int Function(Pointer<_LastInputInfo>)
        >('GetLastInputInfo');
    _getTickCount = kernel32.lookupFunction<Uint32 Function(), int Function()>(
      'GetTickCount',
    );
  }

  static Pointer<_LastInputInfo> _alloc() {
    // A small fixed allocation kept for the life of the app.
    final p = _malloc(sizeOf<_LastInputInfo>()).cast<_LastInputInfo>();
    return p;
  }

  @override
  Duration? idleTime() {
    _info.ref.cbSize = sizeOf<_LastInputInfo>();
    if (_getLastInputInfo(_info) == 0) return null;
    // Both are 32-bit millisecond tick counts; unsigned wrap-around safe.
    final ms = (_getTickCount() - _info.ref.dwTime) & 0xFFFFFFFF;
    return Duration(milliseconds: ms);
  }
}

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int dwTime;
}

Pointer<Void> _malloc(int bytes) {
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final getProcessHeap = kernel32
      .lookupFunction<IntPtr Function(), int Function()>('GetProcessHeap');
  final heapAlloc = kernel32
      .lookupFunction<
        Pointer<Void> Function(IntPtr, Uint32, IntPtr),
        Pointer<Void> Function(int, int, int)
      >('HeapAlloc');
  const heapZeroMemory = 0x00000008;
  return heapAlloc(getProcessHeap(), heapZeroMemory, bytes);
}

IdleSource platformIdleSource() {
  if (Platform.isWindows) {
    try {
      return WindowsIdleSource();
    } catch (_) {
      return const NoIdleSource();
    }
  }
  return const NoIdleSource();
}
