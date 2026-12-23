"""Minimal Wayland virtual pointer for the test's private Sway socket."""
import socket
import struct
import time


def words(*numbers):
    return struct.pack("=" + "I" * len(numbers), *numbers)


class Pointer:
    def __init__(self, path, width, height):
        self.size = width, height
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(3)
        self.sock.connect(str(path))
        # wl_display is object 1. Request registry 2 and sync callback 3.
        self.send(1, 1, words(2))
        self.send(1, 0, words(3))
        name = b"zwlr_virtual_pointer_manager_v1\0"
        ident = None
        with self.sock.makefile("rb") as reader:
            while True:
                sender, header = struct.unpack("=II", reader.read(8))
                payload = reader.read((header >> 16) - 8)
                if sender == 3:
                    break
                if sender == 2 and payload[8:8 + len(name)] == name:
                    ident = struct.unpack_from("=I", payload)[0]
        if not ident:
            self.sock.close()
            raise RuntimeError("Sway did not advertise the virtual pointer protocol")
        # Bind manager 4 at version 1 and create pointer 5 on the default seat.
        self.send(2, 0, words(ident, len(name)) + name + b"\0" * (-len(name) % 4) + words(1, 4))
        self.send(4, 0, words(0, 5))

    def send(self, target, opcode, body=b""):
        self.sock.sendall(words(target, ((len(body) + 8) << 16) | opcode) + body)

    def event(self, opcode, *args):
        self.send(5, opcode, words(int(time.monotonic() * 1000) & 0xffffffff, *args))
        self.send(5, 4)  # frame
        time.sleep(.08)

    def move(self, x, y):
        self.event(1, int(x), int(y), *self.size)

    def button(self, pressed):
        self.event(2, 272, int(pressed))  # BTN_LEFT

    def close(self):
        self.sock.close()
