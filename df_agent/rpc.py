"""Pure-Python stdlib client for the native DFHack TCP Protobuf RPC protocol.

Implements the exact wire format documented in DFHack's `hack/docs/docs/dev/Remote.txt`
and `CoreProtocol.proto` with zero third-party dependencies:
- Handshake: "DFHack?\\n" + int32(1) -> "DFHack!\\n" + int32(1)
- Built-in RunCommand (ID 1): CoreRunCommandRequest{command=1, arguments=2}
- Reply IDs: RPC_REPLY_RESULT (-1), RPC_REPLY_FAIL (-2), RPC_REPLY_TEXT (-3)
- Quit ID: RPC_REQUEST_QUIT (-4)
"""

from __future__ import annotations

import json
import os
import socket
import struct
from typing import Any

HANDSHAKE_REQ = b"DFHack?\n" + struct.pack("<i", 1)
HANDSHAKE_REP = b"DFHack!\n" + struct.pack("<i", 1)

RPC_METHOD_BIND = 0
RPC_METHOD_RUN_COMMAND = 1

RPC_REPLY_RESULT = -1
RPC_REPLY_FAIL = -2
RPC_REPLY_TEXT = -3
RPC_REQUEST_QUIT = -4

MAX_PAYLOAD_BYTES = 64 * 1024 * 1024  # 64 MiB limit from Remote.txt

START_MARKER = "<<<DFAGENT_JSON>>>"
END_MARKER = "<<<END_DFAGENT_JSON>>>"

CR_NAMES = {
    -3: "CR_LINK_FAILURE",
    -2: "CR_WOULD_BREAK",
    -1: "CR_NOT_IMPLEMENTED",
    0: "CR_OK",
    1: "CR_FAILURE",
    2: "CR_WRONG_USAGE",
    3: "CR_NOT_FOUND",
}


class DFAgentError(RuntimeError):
    """Base Fail-Fast error for the Dwarf Fortress agent."""

    def __init__(self, code: str, message: str, *, details: dict[str, Any] | None = None):
        super().__init__(f"[{code}] {message}")
        self.code = code
        self.message = message
        self.details = details or {}


class DFConnectionError(DFAgentError):
    """Raised when DFHack TCP RPC cannot connect or drops the connection."""


class DFProtocolError(DFAgentError):
    """Raised on malformed RPC frames or missing sentinel JSON output."""


class DFCommandError(DFAgentError):
    """Raised when DFHack returns RPC_REPLY_FAIL."""


class DFBridgeError(DFAgentError):
    """Raised when df_agent_bridge returns ok=false."""


def _encode_varint(value: int) -> bytes:
    if value < 0:
        value &= (1 << 64) - 1
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            break
    return bytes(out)


def _decode_varint(buf: bytes, offset: int) -> tuple[int, int]:
    result = 0
    shift = 0
    while offset < len(buf):
        b = buf[offset]
        offset += 1
        result |= (b & 0x7F) << shift
        if not (b & 0x80):
            return result, offset
        shift += 7
        if shift > 70:
            raise DFProtocolError("PROTOCOL_ERROR", "Varint overflow in DFHack protobuf payload")
    raise DFProtocolError("PROTOCOL_ERROR", "Truncated varint in DFHack protobuf payload")


def _encode_string_field(field_number: int, text: str) -> bytes:
    raw = text.encode("utf-8")
    tag = (field_number << 3) | 2
    return _encode_varint(tag) + _encode_varint(len(raw)) + raw


def _skip_field(buf: bytes, offset: int, wire_type: int) -> int:
    if wire_type == 0:
        _, offset = _decode_varint(buf, offset)
        return offset
    if wire_type == 1:
        return offset + 8
    if wire_type == 2:
        length, offset = _decode_varint(buf, offset)
        return offset + length
    if wire_type == 5:
        return offset + 4
    raise DFProtocolError("PROTOCOL_ERROR", f"Unsupported protobuf wire type: {wire_type}")


def _decode_text_fragment(buf: bytes) -> str:
    offset = 0
    parts: list[str] = []
    while offset < len(buf):
        tag, offset = _decode_varint(buf, offset)
        field_num = tag >> 3
        wire_type = tag & 0x07
        if field_num == 1 and wire_type == 2:
            length, offset = _decode_varint(buf, offset)
            parts.append(buf[offset : offset + length].decode("utf-8", errors="replace"))
            offset += length
        else:
            offset = _skip_field(buf, offset, wire_type)
    return "".join(parts)


def _decode_text_notification(buf: bytes) -> str:
    offset = 0
    parts: list[str] = []
    while offset < len(buf):
        tag, offset = _decode_varint(buf, offset)
        field_num = tag >> 3
        wire_type = tag & 0x07
        if field_num == 1 and wire_type == 2:
            length, offset = _decode_varint(buf, offset)
            parts.append(_decode_text_fragment(buf[offset : offset + length]))
            offset += length
        else:
            offset = _skip_field(buf, offset, wire_type)
    return "".join(parts)


def _encode_run_command_request(command: str, arguments: list[str]) -> bytes:
    chunks = [_encode_string_field(1, command)]
    for arg in arguments:
        chunks.append(_encode_string_field(2, arg))
    return b"".join(chunks)


class DFHackRPC:
    """Persistent TCP RPC connection to DFHack's built-in RemoteServer."""

    def __init__(
        self,
        host: str | None = None,
        port: int | None = None,
        timeout: float = 15.0,
    ) -> None:
        self.host = host or os.environ.get("DFHACK_HOST", "127.0.0.1")
        self.port = int(port if port is not None else os.environ.get("DFHACK_PORT", "5000"))
        self.timeout = float(timeout)
        self._sock: socket.socket | None = None

    def __enter__(self) -> "DFHackRPC":
        self.connect()
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        self.close()

    def connect(self) -> None:
        if self._sock is not None:
            return
        try:
            sock = socket.create_connection((self.host, self.port), timeout=self.timeout)
            sock.settimeout(self.timeout)
            sock.sendall(HANDSHAKE_REQ)
            reply = self._recv_exact(sock, len(HANDSHAKE_REP))
        except OSError as exc:
            raise DFConnectionError(
                "NOT_CONNECTED",
                f"Cannot connect to DFHack RPC at {self.host}:{self.port}: {exc}. "
                "Ensure Dwarf Fortress Steam Edition is running with DFHack enabled.",
            ) from exc

        if reply != HANDSHAKE_REP:
            sock.close()
            raise DFProtocolError(
                "PROTOCOL_ERROR",
                f"Unexpected DFHack handshake reply: {reply!r}",
            )
        self._sock = sock

    def close(self) -> None:
        if self._sock is None:
            return
        try:
            self._sock.sendall(struct.pack("<hhi", RPC_REQUEST_QUIT, 0, 0))
        except OSError:
            pass
        try:
            self._sock.close()
        finally:
            self._sock = None

    @staticmethod
    def _recv_exact(sock: socket.socket, n: int) -> bytes:
        if n == 0:
            return b""
        buf = bytearray()
        while len(buf) < n:
            chunk = sock.recv(n - len(buf))
            if not chunk:
                raise DFConnectionError(
                    "NOT_CONNECTED",
                    "DFHack RPC connection closed unexpectedly mid-frame",
                )
            buf.extend(chunk)
        return bytes(buf)

    def run_command(self, command: str, arguments: list[str] | None = None) -> str:
        """Invoke any DFHack command over built-in RunCommand (ID 1)."""
        self.connect()
        assert self._sock is not None
        payload = _encode_run_command_request(command, arguments or [])
        if len(payload) > MAX_PAYLOAD_BYTES:
            raise DFProtocolError("PROTOCOL_ERROR", f"Payload exceeds 64 MiB ({len(payload)} bytes)")

        header = struct.pack("<hhi", RPC_METHOD_RUN_COMMAND, 0, len(payload))
        try:
            self._sock.sendall(header + payload)
            text_chunks: list[str] = []
            while True:
                raw_hdr = self._recv_exact(self._sock, 8)
                reply_id, _pad, size = struct.unpack("<hhi", raw_hdr)
                if reply_id == RPC_REPLY_TEXT:
                    if size < 0 or size > MAX_PAYLOAD_BYTES:
                        raise DFProtocolError("PROTOCOL_ERROR", f"Invalid TEXT frame size: {size}")
                    body = self._recv_exact(self._sock, size)
                    text_chunks.append(_decode_text_notification(body))
                elif reply_id == RPC_REPLY_RESULT:
                    if size < 0 or size > MAX_PAYLOAD_BYTES:
                        raise DFProtocolError("PROTOCOL_ERROR", f"Invalid RESULT frame size: {size}")
                    if size > 0:
                        self._recv_exact(self._sock, size)
                    return "".join(text_chunks)
                elif reply_id == RPC_REPLY_FAIL:
                    cr_name = CR_NAMES.get(size, f"CR({size})")
                    output = "".join(text_chunks).strip()
                    raise DFCommandError(
                        cr_name,
                        f"DFHack command '{command}' failed ({cr_name})"
                        + (f": {output}" if output else ""),
                        details={"command": command, "cr_code": size, "output": output},
                    )
                else:
                    raise DFProtocolError("PROTOCOL_ERROR", f"Unexpected RPC reply id: {reply_id}")
        except socket.timeout as exc:
            self.close()
            raise DFConnectionError(
                "TIMEOUT",
                f"DFHack RPC timed out after {self.timeout}s waiting for '{command}'",
            ) from exc
        except OSError as exc:
            self.close()
            raise DFConnectionError("NOT_CONNECTED", f"DFHack RPC socket error: {exc}") from exc

    def call_bridge(self, action: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        """Call df_agent_bridge.lua and return the parsed JSON envelope."""
        args = [action]
        if params is not None:
            args.append(json.dumps(params, ensure_ascii=False, separators=(",", ":")))

        raw_output = self.run_command("df_agent_bridge", args)
        start_idx = raw_output.find(START_MARKER)
        end_idx = raw_output.find(END_MARKER)
        if start_idx == -1 or end_idx == -1 or end_idx < start_idx:
            raise DFProtocolError(
                "PROTOCOL_ERROR",
                f"Bridge output for '{action}' missing JSON markers. Raw output:\n{raw_output.strip()}",
                details={"raw_output": raw_output},
            )

        json_text = raw_output[start_idx + len(START_MARKER) : end_idx].strip()
        prefix_logs = raw_output[:start_idx].strip()
        suffix_logs = raw_output[end_idx + len(END_MARKER) :].strip()
        logs = [line for line in (prefix_logs + "\n" + suffix_logs).splitlines() if line.strip()]

        try:
            envelope = json.loads(json_text)
        except json.JSONDecodeError as exc:
            raise DFProtocolError(
                "PROTOCOL_ERROR",
                f"Bridge returned invalid JSON for '{action}': {exc}\nPayload: {json_text[:500]}",
            ) from exc

        if not isinstance(envelope, dict):
            raise DFProtocolError("PROTOCOL_ERROR", f"Bridge response is not a JSON object: {type(envelope)}")

        envelope["logs"] = logs
        if not envelope.get("ok"):
            raise DFBridgeError(
                str(envelope.get("error_code") or "LUA_ERROR"),
                str(envelope.get("error") or f"Bridge action '{action}' failed"),
                details=envelope,
            )
        return envelope
