#!/usr/bin/env python3
"""Automated 2-client end-to-end test for aws/local_ws_test.py (SPEC §3.4 & §5).

Uses zero external pip dependencies (pure Python 3.12 asyncio + stdlib).
Spawns aws/local_ws_test.py on a free localhost port, runs two concurrent
RFC 6455 WebSocket clients through all 9 protocol actions + disconnect host
promotion, and prints clear PASS/FAIL diagnostics.
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import os
import socket
import struct
import subprocess
import sys
import time

WS_MAGIC_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


class SimpleWSClient:
    def __init__(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self.reader = reader
        self.writer = writer
        self.closed = False

    @classmethod
    async def connect(cls, host: str, port: int, timeout: float = 5.0) -> "SimpleWSClient":
        reader, writer = await asyncio.wait_for(asyncio.open_connection(host, port), timeout=timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET / HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        writer.write(req.encode("ascii"))
        await writer.drain()
        raw_resp = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=timeout)
        resp_text = raw_resp.decode("latin-1")
        assert "101 Switching Protocols" in resp_text, f"Handshake failed: {resp_text}"
        expected_accept = base64.b64encode(
            hashlib.sha1((key + WS_MAGIC_GUID).encode("ascii")).digest()
        ).decode("ascii")
        assert expected_accept in resp_text, "Missing/invalid Sec-WebSocket-Accept"
        return cls(reader, writer)

    async def send_json(self, obj: dict) -> None:
        payload = json.dumps(obj, separators=(",", ":")).encode("utf-8")
        mask_key = os.urandom(4)
        masked_payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
        length = len(payload)
        header = bytearray([0x81])  # FIN + text frame
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        header.extend(mask_key)
        self.writer.write(bytes(header) + masked_payload)
        await self.writer.drain()

    async def recv_json(self, timeout: float = 5.0) -> dict:
        while True:
            b1, b2 = await asyncio.wait_for(self.reader.readexactly(2), timeout=timeout)
            opcode = b1 & 0x0F
            masked = bool(b2 & 0x80)
            length = b2 & 0x7F
            if length == 126:
                (length,) = struct.unpack("!H", await asyncio.wait_for(self.reader.readexactly(2), timeout=timeout))
            elif length == 127:
                (length,) = struct.unpack("!Q", await asyncio.wait_for(self.reader.readexactly(8), timeout=timeout))
            mask_key = await asyncio.wait_for(self.reader.readexactly(4), timeout=timeout) if masked else b""
            payload = await asyncio.wait_for(self.reader.readexactly(length), timeout=timeout) if length else b""
            if masked:
                payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
            if opcode == 0x8:
                self.closed = True
                raise ConnectionError("WebSocket closed by server")
            if opcode == 0x9:  # Ping -> Pong
                continue
            if opcode == 0x1:
                return json.loads(payload.decode("utf-8"))

    async def close(self) -> None:
        if not self.closed:
            self.closed = True
            try:
                mask_key = os.urandom(4)
                close_payload = struct.pack("!H", 1000)
                masked = bytes(b ^ mask_key[i % 4] for i, b in enumerate(close_payload))
                self.writer.write(bytes([0x88, 0x82]) + mask_key + masked)
                await self.writer.drain()
            except Exception:
                pass
            try:
                self.writer.close()
                await self.writer.wait_closed()
            except Exception:
                pass


async def run_test_suite(host: str, port: int) -> None:
    c1 = await SimpleWSClient.connect(host, port)
    c2 = await SimpleWSClient.connect(host, port)
    c3 = await SimpleWSClient.connect(host, port)

    try:
        # 1. create_room (preferred code normalized + collision check)
        await c1.send_json({"action": "create_room", "player_name": "Alice", "room_code": "resq"})
        m1 = await c1.recv_json()
        assert m1["type"] == "room_created", m1
        assert m1["room_code"] == "RESQ", m1
        p1_id = m1["player_id"]
        assert m1["players"][p1_id]["role"] == "receptionist", m1
        assert m1["players"][p1_id]["slot"] == 0, m1
        assert m1["players"][p1_id]["is_host"] is True, m1
        print(f"[PASS] create_room: code={m1['room_code']} host={p1_id} (Receptionist slot 0)")

        # Collision re-roll check: c3 tries same preferred code "RESQ"
        await c3.send_json({"action": "create_room", "player_name": "Extra", "room_code": "RESQ"})
        m3 = await c3.recv_json()
        assert m3["type"] == "room_created", m3
        assert m3["room_code"] != "RESQ" and len(m3["room_code"]) == 4, m3
        await c3.close()
        print(f"[PASS] create_room collision re-roll: RESQ preserved, collided room got {m3['room_code']}")

        # 2. join_room (lowercase normalized, assigns Slot 1 rescuer)
        await c2.send_json({"action": "join_room", "room_code": "resq", "player_name": "Bob"})
        j2 = await c2.recv_json()
        assert j2["type"] == "room_joined", j2
        assert j2["room_code"] == "RESQ", j2
        p2_id = j2["player_id"]
        assert j2["players"][p2_id]["role"] == "rescuer", j2
        assert j2["players"][p2_id]["slot"] == 1, j2
        assert j2["players"][p2_id]["is_host"] is False, j2

        u1 = await c1.recv_json()
        assert u1["type"] == "lobby_updated" and len(u1["players"]) == 2, u1
        print(f"[PASS] join_room: joiner={p2_id} assigned Rescuer slot 1, host received lobby_updated")

        # 3. claim_role enforcement (max 1 Receptionist, ROLE_TAKEN keeps socket alive)
        await c2.send_json({
            "action": "claim_role",
            "room_code": "RESQ",
            "player_id": p2_id,
            "role": "receptionist",
            "slot": 0,
        })
        err_taken = await c2.recv_json()
        assert err_taken == {
            "type": "error",
            "code": "ROLE_TAKEN",
            "message": err_taken["message"],
        }, err_taken

        # Invalid pair check
        await c2.send_json({
            "action": "claim_role",
            "room_code": "RESQ",
            "player_id": p2_id,
            "role": "rescuer",
            "slot": 0,
        })
        err_pair = await c2.recv_json()
        assert err_pair["type"] == "error" and err_pair["code"] == "INVALID_ACTION", err_pair

        # Valid slot claim to Rescuer slot 2
        await c2.send_json({
            "action": "claim_role",
            "room_code": "RESQ",
            "player_id": p2_id,
            "role": "rescuer",
            "slot": 2,
        })
        lu1 = await c1.recv_json()
        lu2 = await c2.recv_json()
        assert lu1["type"] == "lobby_updated" and lu2["type"] == "lobby_updated"
        assert lu1["players"][p2_id]["slot"] == 2 and lu1["players"][p2_id]["role"] == "rescuer", lu1
        print("[PASS] claim_role: ROLE_TAKEN + INVALID_ACTION rejected cleanly; valid slot 2 synced")

        # 4. start_game (non-host rejected, host succeeds)
        await c2.send_json({"action": "start_game", "room_code": "RESQ", "player_id": p2_id, "settings": {}})
        err_host = await c2.recv_json()
        assert err_host["type"] == "error" and err_host["code"] == "NOT_HOST", err_host

        await c1.send_json({"action": "start_game", "room_code": "RESQ", "player_id": p1_id, "settings": {"wave": 1}})
        sg1 = await c1.recv_json()
        sg2 = await c2.recv_json()
        assert sg1["type"] == "game_started" and sg2["type"] == "game_started", (sg1, sg2)
        assert sg2["settings"]["wave"] == 1, sg2
        print("[PASS] start_game: NOT_HOST rejected; host broadcast game_started")

        # 5. player_state (server stamps authoritative player_id)
        await c1.send_json({
            "action": "player_state",
            "room_code": "FAKE",
            "player_id": "SPOOFED",
            "pos": [15.0, 31.5, -24.0],
            "yaw": 1.57,
            "pitch": 0.0,
            "anim_state": "walk",
            "blend": [0.0, 1.0],
            "equipped_item": "radio",
            "in_vehicle": "",
            "seat_idx": -1,
            "rappelling": False,
            "rope_length": 0.0,
        })
        ps2 = await c2.recv_json()
        assert ps2["type"] == "player_state", ps2
        assert ps2["room_code"] == "RESQ" and ps2["player_id"] == p1_id, ps2
        assert ps2["pos"] == [15.0, 31.5, -24.0], ps2
        print("[PASS] player_state: authoritative room_code/player_id stamped & relayed")

        # 6. dispatch_event
        await c1.send_json({
            "action": "dispatch_event",
            "event_type": "forward_call",
            "mission": {"mission_key": "M01", "victim_pos": [120.5, 45.0, -310.0]},
        })
        de2 = await c2.recv_json()
        assert de2["type"] == "dispatch_event" and de2["event_type"] == "forward_call", de2
        assert de2["mission"]["victim_pos"] == [120.5, 45.0, -310.0], de2
        print("[PASS] dispatch_event: forward_call relayed with vector arrays intact")

        # 7. heli_state (scoped update check: pilot vs crew)
        await c2.send_json({
            "action": "heli_state",
            "scope": "crew",
            "rope_deployed": True,
            "rope_length": 18.5,
            "victim_attached": True,
            "victim_name": "Hiker",
        })
        hs1 = await c1.recv_json()
        assert hs1["type"] == "heli_state" and hs1["scope"] == "crew", hs1
        assert hs1["rope_deployed"] is True and hs1["rope_length"] == 18.5, hs1
        assert "pos" not in hs1, "Scoped crew update must not inject pilot transform keys"
        print("[PASS] heli_state: scoped crew update preserved without overwriting pilot fields")

        # 8. mission_state
        await c2.send_json({
            "action": "mission_state",
            "active": True,
            "stage": 2,
            "call_accepted": True,
            "call_forwarded": True,
            "victim_secured": False,
            "snow_progress": 1.0,
            "ice_progress": 0.45,
            "time_remaining": 210.0,
            "mission_key": "M01",
            "victim_pos": [120.5, 45.0, -310.0],
            "title": "Avalanche Ridge",
            "sector": "North Peak",
            "caller": "Ranger Station",
        })
        ms1 = await c1.recv_json()
        assert ms1["type"] == "mission_state" and ms1["ice_progress"] == 0.45, ms1
        print("[PASS] mission_state: snow/ice progress synced cleanly")

        # 9. mission_complete (with wave + leaderboard_saved)
        await c2.send_json({
            "action": "mission_complete",
            "wave": 2,
            "mission_key": "M01",
            "title": "Avalanche Ridge",
            "sector": "North Peak",
            "elapsed_sec": 84.5,
            "reward": 1200,
            "completed_missions": 1,
            "total_earnings": 1200,
            "team_players": [{"player_id": p1_id, "name": "Alice"}, {"player_id": p2_id, "name": "Bob"}],
        })
        mc1 = await c1.recv_json()
        mc2 = await c2.recv_json()
        assert mc1["type"] == "mission_complete" and mc2["type"] == "mission_complete", (mc1, mc2)
        assert mc1["wave"] == 2 and mc1["leaderboard_saved"] is True, mc1
        print("[PASS] mission_complete: wave=2 & leaderboard_saved=True broadcast to room")

        # 10. $disconnect -> player_left + host promotion
        await c1.close()
        pl2 = await c2.recv_json()
        assert pl2["type"] == "player_left" and pl2["player_id"] == p1_id, pl2
        assert p1_id not in pl2["players"] and p2_id in pl2["players"], pl2
        assert pl2["players"][p2_id]["is_host"] is True, "Remaining peer must be promoted to host"
        print(f"[PASS] $disconnect: player_left received, {p2_id} promoted to host")

    finally:
        await c1.close()
        await c2.close()
        await c3.close()


def main() -> int:
    host = "127.0.0.1"
    port = _find_free_port()
    server_script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "local_ws_test.py")

    proc = subprocess.Popen(
        [sys.executable, server_script, "--host", host, "--port", str(port)],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    try:
        # Wait up to 5s for relay socket to accept connections
        deadline = time.monotonic() + 5.0
        connected = False
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                out = proc.stdout.read() if proc.stdout else ""
                raise RuntimeError(f"local_ws_test.py exited early ({proc.returncode}): {out}")
            try:
                with socket.create_connection((host, port), timeout=0.3):
                    connected = True
                    break
            except OSError:
                time.sleep(0.05)

        if not connected:
            raise TimeoutError(f"Timed out waiting for local_ws_test.py on {host}:{port}")

        asyncio.run(run_test_suite(host, port))
        print("ALL 10 WEBSOCKET RELAY CHECKS PASSED.")
        return 0
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3.0)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=2.0)


if __name__ == "__main__":
    raise SystemExit(main())
