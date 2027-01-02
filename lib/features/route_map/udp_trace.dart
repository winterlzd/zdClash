import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// Linux and Bionic return ICMP errors to the originating UDP socket via
// MSG_ERRQUEUE. Each TTL gets a new socket to isolate late replies.
final class _Message extends Struct {
  external Pointer<Void> name;
  @Uint32()
  external int nameLength;
  external Pointer<Void> vectors;
  @Size()
  external int vectorCount;
  external Pointer<Uint8> control;
  @Size()
  external int controlLength;
  @Int32()
  external int flags;
}

final _libc = DynamicLibrary.process();
final _socket = _libc
    .lookupFunction<
      Int32 Function(Int32, Int32, Int32),
      int Function(int, int, int)
    >('socket');
final _option = _libc
    .lookupFunction<
      Int32 Function(Int32, Int32, Int32, Pointer<Int32>, Uint32),
      int Function(int, int, int, Pointer<Int32>, int)
    >('setsockopt');
final _send = _libc
    .lookupFunction<
      IntPtr Function(
        Int32,
        Pointer<Uint8>,
        Size,
        Int32,
        Pointer<Uint8>,
        Uint32,
      ),
      int Function(int, Pointer<Uint8>, int, int, Pointer<Uint8>, int)
    >('sendto');
final _receive = _libc
    .lookupFunction<
      IntPtr Function(Int32, Pointer<_Message>, Int32),
      int Function(int, Pointer<_Message>, int)
    >('recvmsg');
final _close = _libc.lookupFunction<Int32 Function(Int32), int Function(int)>(
  'close',
);

Future<InternetAddress?> udpHop(
  InternetAddress target,
  int ttl, {
  Future<bool> Function(int)? protect,
  required bool Function() cancelled,
}) async {
  final ipv6 = target.type == InternetAddressType.IPv6;
  final family = ipv6 ? 10 : 2;
  final level = ipv6 ? 41 : 0;
  final fd = _socket(family, 2 | 0x80000 | 0x800, 0);
  if (fd < 0) throw const SocketException('socket');
  final arena = Arena();
  try {
    if (protect != null && !await protect(fd)) {
      throw const SocketException('VPN protection failed');
    }
    if (cancelled()) return null;
    final value = arena<Int32>();
    void option(int name, int setting) {
      value.value = setting;
      if (_option(fd, level, name, value, 4) != 0) {
        throw const SocketException('setsockopt');
      }
    }

    option(ipv6 ? 25 : 11, 1); // IPV6_RECVERR / IP_RECVERR
    option(ipv6 ? 16 : 2, ttl); // IPV6_UNICAST_HOPS / IP_TTL
    final length = ipv6 ? 28 : 16;
    final address = arena<Uint8>(length);
    final bytes = address.asTypedList(length);
    final dest = ByteData.sublistView(bytes);
    dest.setUint16(0, family, Endian.host);
    dest.setUint16(2, 33434);
    final offset = ipv6 ? 8 : 4;
    bytes.setAll(offset, target.rawAddress);
    final payload = arena<Uint8>()..value = ttl;
    if (_send(fd, payload, 1, 0, address, length) < 0) {
      throw const SocketException('sendto');
    }
    final message = arena<_Message>();
    final control = arena<Uint8>(256);
    final data = ByteData.sublistView(control.asTypedList(256));
    final header = sizeOf<Size>() + 8;
    final timer = Stopwatch()..start();
    while (!cancelled() && timer.elapsedMilliseconds < 1100) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      message.ref
        ..control = control
        ..controlLength = 256;
      if (_receive(fd, message, 0x2000 | 0x40) < 0) continue;
      final sender = header + 16;
      if (message.ref.controlLength < sender + length ||
          data.getInt32(header - 8, Endian.host) != level ||
          data.getInt32(header - 4, Endian.host) != (ipv6 ? 25 : 11) ||
          data.getUint8(header + 4) != (ipv6 ? 3 : 2) ||
          data.getUint16(sender, Endian.host) != family) {
        return null;
      }
      final start = sender + offset;
      return InternetAddress.fromRawAddress(
        control
            .asTypedList(256)
            .sublist(start, start + target.rawAddress.length),
      );
    }
    return null;
  } finally {
    _close(fd);
    arena.releaseAll();
  }
}
