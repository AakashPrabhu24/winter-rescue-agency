#!/usr/bin/env python3
"""Zero-dependency Python 3.12 asyncio RFC 6455 WebSocket relay for Rescue Agency.

Implements the exact SPEC §3.4 protocol identically to aws/lambda/handler.py
for local 2-client / 4-client browser and headless Godot multiplayer testing.

Usage:
    python aws/local_ws_test.py --host 127.0.0.1 --port 8765
"""

from __future__ import annotations

import argparse
import asyncio
import base64
from datetime import datetime, timezone
import hashlib
import json
import random
import re
import struct
import uuid

WS_MAGIC_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MAX_PLAYERS = 4
ROOM_CODE_RE = re.compile(r"^[A-Z]{4}$")


class ClientConnection:
    def __init__(self, conn_id: str, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self.conn_id = conn_id
        self.reader = reader
        self.writer = writer
        self.write_lock = asyncio.Lock()
        self.room_code: str = ""
        self.player_id: str = ""
        self.closed = False

    async def send_frame(self, opcode: int, payload: bytes = b"") -> bool:
        if self.closed:
            return False
        length = len(payload)
        header = bytearray([0x80 | (opcode & 0x0F)])
        if length < 126:
            header.append(length)
        elif length < 65536:
            header.append(126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(127)
            header.extend(struct.pack("!Q", length))
        async with self.write_lock:
            if self.closed:
                return False
            try:
                self.writer.write(bytes(header) + payload)
                await self.writer.drain()
                return True
            except (ConnectionError, OSError):
                self.closed = True
                return False

    async def send_json(self, obj: dict) -> bool:
        raw = json.dumps(obj, separators=(",", ":")).encode("utf-8")
        return await self.send_frame(0x1, raw)

    async def close(self, code: int = 1000) -> None:
        if not self.closed:
            try:
                await self.send_frame(0x8, struct.pack("!H", code))
            except Exception:
                pass
            self.closed = True
            try:
                self.writer.close()
                await self.writer.wait_closed()
            except Exception:
                pass


class RescueRelayServer:
    def __init__(self) -> None:
        self.connections: dict[str, ClientConnection] = {}
        self.rooms: dict[str, dict] = {}
        self.leaderboard: list[dict] = []

    @staticmethod
    def _random_room_code() -> str:
        return "".join(random.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ") for _ in range(4))

    @staticmethod
    def _sanitize_name(raw_name) -> str:
        name = str(raw_name or "").strip()
        return (name or "Responder")[:18]

    async def _send_error(self, conn: ClientConnection, code: str, message: str) -> None:
        await conn.send_json({"type": "error", "code": code, "message": message})

    async def _broadcast_room(
        self,
        room_code: str,
        payload: dict,
        exclude_conn_id: str | None = None,
    ) -> None:
        targets = [
            c for cid, c in list(self.connections.items())
            if c.room_code == room_code and cid != exclude_conn_id and not c.closed
        ]
        if not targets:
            return
        await asyncio.gather(*(t.send_json(payload) for t in targets), return_exceptions=True)

    async def _handle_disconnect(self, conn: ClientConnection) -> None:
        self.connections.pop(conn.conn_id, None)
        room_code = conn.room_code
        player_id = conn.player_id
        conn.room_code = ""
        conn.player_id = ""
        if not room_code or not player_id:
            return

        room = self.rooms.get(room_code)
        if not room:
            return

        players = room["players"]
        leaving = players.pop(player_id, None)
        if leaving is None:
            return

        if not players:
            self.rooms.pop(room_code, None)
            return

        was_host = bool(leaving.get("is_host", False)) or room.get("hostId") == player_id
        if was_host:
            lowest_pid = min(
                players.keys(),
                key=lambda pid: (int(players[pid].get("slot", 99)), pid),
            )
            for pid, pdata in players.items():
                pdata["is_host"] = (pid == lowest_pid)
            room["hostId"] = lowest_pid

        await self._broadcast_room(
            room_code,
            {
                "type": "player_left",
                "room_code": room_code,
                "player_id": player_id,
                "players": players,
            },
            exclude_conn_id=conn.conn_id,
        )

    async def _handle_message(self, conn: ClientConnection, raw_text: str) -> None:
        try:
            body = json.loads(raw_text)
        except (json.JSONDecodeError, TypeError, ValueError):
            await self._send_error(conn, "INVALID_ACTION", "Malformed JSON body.")
            return

        if not isinstance(body, dict):
            await self._send_error(conn, "INVALID_ACTION", "JSON payload must be an object.")
            return

        action = str(body.get("action", "")).strip()

        if action == "ping":
            import time as _time
            await conn.send_json({"type": "pong", "ts": int(_time.time())})
            return

        if action == "create_room":
            if conn.room_code and conn.player_id:
                await self._handle_disconnect(conn)
                self.connections[conn.conn_id] = conn

            preferred = str(body.get("room_code", "")).strip().upper()
            player_name = self._sanitize_name(body.get("player_name"))
            player_id = uuid.uuid4().hex[:8]

            code = None
            for attempt in range(32):
                candidate = preferred if (attempt == 0 and ROOM_CODE_RE.match(preferred)) else self._random_room_code()
                if candidate not in self.rooms:
                    code = candidate
                    break
            if not code:
                await self._send_error(conn, "INVALID_ACTION", "Could not allocate room code.")
                return

            players = {
                player_id: {
                    "player_id": player_id,
                    "name": player_name,
                    "role": "receptionist",
                    "slot": 0,
                    "is_host": True,
                }
            }
            self.rooms[code] = {
                "roomCode": code,
                "hostId": player_id,
                "started": False,
                "players": players,
            }
            conn.room_code = code
            conn.player_id = player_id

            await conn.send_json({
                "type": "room_created",
                "room_code": code,
                "player_id": player_id,
                "players": players,
            })
            return

        if action == "join_room":
            room_code = str(body.get("room_code", "")).strip().upper()
            if not ROOM_CODE_RE.match(room_code) or room_code not in self.rooms:
                await self._send_error(conn, "ROOM_NOT_FOUND", f"Room {room_code} not found.")
                return

            room = self.rooms[room_code]
            players = room["players"]
            if len(players) >= MAX_PLAYERS:
                await self._send_error(conn, "ROOM_FULL", f"Room {room_code} is full (4/4).")
                return

            taken_slots = {int(p.get("slot", -1)) for p in players.values()}
            assigned_slot = next((s for s in (1, 2, 3) if s not in taken_slots), None)
            if assigned_slot is None and 0 not in taken_slots:
                assigned_slot = 0
            if assigned_slot is None:
                await self._send_error(conn, "ROOM_FULL", f"Room {room_code} has no open slots.")
                return

            if conn.room_code and conn.player_id:
                await self._handle_disconnect(conn)
                self.connections[conn.conn_id] = conn

            player_id = uuid.uuid4().hex[:8]
            player_name = self._sanitize_name(body.get("player_name"))
            assigned_role = "receptionist" if assigned_slot == 0 else "rescuer"
            players[player_id] = {
                "player_id": player_id,
                "name": player_name,
                "role": assigned_role,
                "slot": assigned_slot,
                "is_host": False,
            }
            conn.room_code = room_code
            conn.player_id = player_id

            await conn.send_json({
                "type": "room_joined",
                "room_code": room_code,
                "player_id": player_id,
                "players": players,
            })
            await self._broadcast_room(
                room_code,
                {
                    "type": "lobby_updated",
                    "room_code": room_code,
                    "players": players,
                },
                exclude_conn_id=conn.conn_id,
            )
            return

        # All remaining actions require server-bound (room_code, player_id)
        if not conn.room_code or not conn.player_id or conn.room_code not in self.rooms:
            await self._send_error(conn, "INVALID_ACTION", "Must create_room or join_room before sending room actions.")
            return

        room_code = conn.room_code
        player_id = conn.player_id
        room = self.rooms[room_code]
        players = room["players"]

        if action == "claim_role":
            role = str(body.get("role", "")).strip().lower()
            try:
                slot = int(body.get("slot", -1))
            except (TypeError, ValueError):
                slot = -1

            valid_pair = (slot == 0 and role == "receptionist") or (slot in (1, 2, 3) and role == "rescuer")
            if not valid_pair:
                await self._send_error(
                    conn,
                    "INVALID_ACTION",
                    "Invalid role/slot pair: slot 0 is receptionist, slots 1..3 are rescuer.",
                )
                return

            for pid, pdata in players.items():
                if pid == player_id:
                    continue
                if int(pdata.get("slot", -1)) == slot or (role == "receptionist" and pdata.get("role") == "receptionist"):
                    await self._send_error(
                        conn,
                        "ROLE_TAKEN",
                        f"Slot {slot} ({role}) is already claimed.",
                    )
                    return

            if player_id not in players:
                await self._send_error(conn, "INVALID_ACTION", "Player not in room.")
                return

            players[player_id]["role"] = role
            players[player_id]["slot"] = slot
            await self._broadcast_room(
                room_code,
                {
                    "type": "lobby_updated",
                    "room_code": room_code,
                    "players": players,
                },
            )
            return

        if action == "start_game":
            caller = players.get(player_id)
            if not caller or (not bool(caller.get("is_host", False)) and room.get("hostId") != player_id):
                await self._send_error(conn, "NOT_HOST", "Only the room host can start the mission.")
                return

            room["started"] = True
            settings = body.get("settings")
            if not isinstance(settings, dict):
                settings = {}

            await self._broadcast_room(
                room_code,
                {
                    "type": "game_started",
                    "room_code": room_code,
                    "players": players,
                    "settings": settings,
                },
            )
            return

        if action in ("player_state", "dispatch_event", "heli_state", "mission_state"):
            payload = dict(body)
            payload.pop("action", None)
            payload["type"] = action
            payload["room_code"] = room_code
            payload["player_id"] = player_id
            await self._broadcast_room(room_code, payload, exclude_conn_id=conn.conn_id)
            return

        if action == "mission_complete":
            mission_key = str(body.get("mission_key", "UNKNOWN")).strip() or "UNKNOWN"
            completed_at = f"{datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%fZ')}#{uuid.uuid4().hex[:6]}"
            wave = int(body.get("wave", 1))
            record = {
                "missionKey": mission_key,
                "completedAt": completed_at,
                "roomCode": room_code,
                "playerId": player_id,
                "wave": wave,
                "title": str(body.get("title", "")),
                "sector": str(body.get("sector", "")),
                "elapsedSec": float(body.get("elapsed_sec", 0.0)),
                "reward": int(body.get("reward", 0)),
                "completedMissions": int(body.get("completed_missions", 0)),
                "totalEarnings": int(body.get("total_earnings", 0)),
                "teamPlayers": body.get("team_players", []) if isinstance(body.get("team_players"), list) else [],
            }
            self.leaderboard.append(record)

            payload = dict(body)
            payload.pop("action", None)
            payload["type"] = "mission_complete"
            payload["room_code"] = room_code
            payload["player_id"] = player_id
            payload["wave"] = wave
            payload["completed_at"] = completed_at
            payload["leaderboard_saved"] = True
            await self._broadcast_room(room_code, payload)
            return

        if action == "plan_route":
            mode = str(body.get("mode", "car")).strip().lower()
            if mode not in ("car", "heli"):
                mode = "car"
            event_type = str(body.get("event_type", "AVALANCHE_RESCUE")).strip().upper()
            sector = str(body.get("sector", "Mountain Sector")).strip()[:64]
            raw_start = body.get("start_pos")
            raw_target = body.get("target_pos")
            start = [float(raw_start[0]), float(raw_start[1]), float(raw_start[2])] if isinstance(raw_start, list) and len(raw_start) >= 3 else [15.0, 31.5, -24.0]
            target = [float(raw_target[0]), float(raw_target[1]), float(raw_target[2])] if isinstance(raw_target, list) and len(raw_target) >= 3 else [-165.0, 24.5, 224.0]
            wps = [{"name": "Start", "x": round(start[0], 2), "y": round(start[1], 2), "z": round(start[2], 2)}]
            if mode == "heli":
                cruise_y = round(max(start[1], target[1]) + 42.0, 2)
                wps.append({"name": "Climb Corridor", "x": round(start[0] + (target[0] - start[0]) * 0.15, 2), "y": cruise_y, "z": round(start[2] + (target[2] - start[2]) * 0.15, 2)})
                wps.append({"name": "High Ridge Approach", "x": round(start[0] + (target[0] - start[0]) * 0.82, 2), "y": cruise_y, "z": round(start[2] + (target[2] - start[2]) * 0.82, 2)})
                speed_mps = 38.0
                reason = f"Direct high-altitude aerial corridor clearing terrain for {event_type.replace('_', ' ').title()}."
            else:
                speed_mps = 22.0
                reason = f"Local road-network route to {sector or 'sector'}."
            wps.append({"name": sector or "Emergency Site", "x": round(target[0], 2), "y": round(target[1], 2), "z": round(target[2], 2)})
            dist_m = 0.0
            for i in range(1, len(wps)):
                a, b = wps[i - 1], wps[i]
                dist_m += ((b["x"] - a["x"]) ** 2 + (b["y"] - a["y"]) ** 2 + (b["z"] - a["z"]) ** 2) ** 0.5
            dist_m = round(dist_m, 1)
            await self._broadcast_room(room_code, {
                "type": "route_planned",
                "room_code": room_code,
                "player_id": player_id,
                "route": {
                    "mode": mode,
                    "event_type": event_type,
                    "source": "fallback",
                    "model_id": "local-relay-fallback",
                    "distance_m": dist_m,
                    "eta_sec": max(8, int(round(dist_m / speed_mps))),
                    "risk_level": "HIGH" if event_type == "BRIDGE_RESCUE" else "MEDIUM",
                    "recommended_mode_reason": reason,
                    "waypoints": wps,
                },
            })
            return

        await self._send_error(conn, "INVALID_ACTION", f"Unsupported action '{action}'.")

    @staticmethod
    async def _read_ws_frame(reader: asyncio.StreamReader) -> tuple[int, bool, bytes] | None:
        try:
            b1, b2 = await reader.readexactly(2)
        except (asyncio.IncompleteReadError, ConnectionError, OSError):
            return None

        fin = bool(b1 & 0x80)
        opcode = b1 & 0x0F
        masked = bool(b2 & 0x80)
        length = b2 & 0x7F

        try:
            if length == 126:
                (length,) = struct.unpack("!H", await reader.readexactly(2))
            elif length == 127:
                (length,) = struct.unpack("!Q", await reader.readexactly(8))

            mask_key = await reader.readexactly(4) if masked else b""
            payload = await reader.readexactly(length) if length > 0 else b""
        except (asyncio.IncompleteReadError, ConnectionError, OSError):
            return None

        if masked:
            payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
        return opcode, fin, payload

    async def handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        conn_id = uuid.uuid4().hex[:12]
        conn = ClientConnection(conn_id, reader, writer)
        try:
            raw_http = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
        except Exception:
            writer.close()
            return

        header_lines = raw_http.decode("latin-1", errors="ignore").split("\r\n")
        headers: dict[str, str] = {}
        for line in header_lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        ws_key = headers.get("sec-websocket-key", "")
        if not ws_key:
            writer.write(b"HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
            await writer.drain()
            writer.close()
            return

        accept_raw = hashlib.sha1((ws_key + WS_MAGIC_GUID).encode("ascii")).digest()
        accept_b64 = base64.b64encode(accept_raw).decode("ascii")
        response = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept_b64}\r\n\r\n"
        )
        writer.write(response.encode("ascii"))
        await writer.drain()

        self.connections[conn_id] = conn
        frag_opcode = 0
        frag_chunks: list[bytes] = []

        try:
            while True:
                frame = await self._read_ws_frame(reader)
                if frame is None:
                    break
                opcode, fin, payload = frame

                if opcode == 0x8:  # Close
                    await conn.close()
                    break
                if opcode == 0x9:  # Ping -> Pong
                    await conn.send_frame(0xA, payload)
                    continue
                if opcode == 0xA:  # Pong
                    continue

                if opcode != 0x0:
                    frag_opcode = opcode
                    frag_chunks = [payload]
                else:
                    frag_chunks.append(payload)

                if fin:
                    full_payload = b"".join(frag_chunks)
                    msg_opcode = frag_opcode
                    frag_chunks.clear()
                    frag_opcode = 0
                    if msg_opcode in (0x1, 0x2):
                        text = full_payload.decode("utf-8", errors="replace")
                        await self._handle_message(conn, text)
        finally:
            conn.closed = True
            await self._handle_disconnect(conn)
            try:
                writer.close()
            except Exception:
                pass


async def run_server(host: str, port: int) -> None:
    relay = RescueRelayServer()
    server = await asyncio.start_server(relay.handle_client, host, port)
    addrs = ", ".join(str(sock.getsockname()) for sock in server.sockets or [])
    print(f"[local_ws_test] Rescue Agency WS relay listening on {addrs}", flush=True)
    async with server:
        await server.serve_forever()


def main() -> None:
    parser = argparse.ArgumentParser(description="Rescue Agency local RFC 6455 WebSocket relay")
    parser.add_argument("--host", default="127.0.0.1", help="Bind address (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8765, help="Bind port (default: 8765)")
    args = parser.parse_args()
    try:
        asyncio.run(run_server(args.host, args.port))
    except KeyboardInterrupt:
        print("\n[local_ws_test] Stopped.")


if __name__ == "__main__":
    main()
