"""AWS Lambda WebSocket handler for Rescue Agency 4-player multiplayer.

Zero external pip dependencies — uses Python 3.12 stdlib and built-in boto3.
Implements SPEC §3.4:
  $connect, $disconnect, and $default JSON actions:
  create_room, join_room, claim_role, start_game, player_state,
  dispatch_event, heli_state, mission_state, mission_complete.
"""

from __future__ import annotations

from datetime import datetime, timezone
from decimal import Decimal
import json
import math
import os
import random
import re
import time
import uuid

import boto3
from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError

CONNECTIONS_TABLE_NAME = os.environ.get("CONNECTIONS_TABLE", "RescueAgencyConnections")
ROOMS_TABLE_NAME = os.environ.get("ROOMS_TABLE", "RescueAgencyRooms")
LEADERBOARD_TABLE_NAME = os.environ.get("LEADERBOARD_TABLE", "RescueAgencyLeaderboard")
BEDROCK_MODEL_ID = os.environ.get("BEDROCK_MODEL_ID", "amazon.nova-lite-v1:0")

# Alpine emergency map nodes (Godot Y-up world coordinates) supplied to Amazon Bedrock LLM
ALPINE_MAP_NODES: list[dict] = [
    {"id": "HQ_BASE", "name": "HQ Rescue Base", "x": 15.0, "y": 31.5, "z": -24.0, "road": True},
    {"id": "HQ_HELIPAD", "name": "HQ Helipad", "x": 12.5, "y": 36.5, "z": -70.0, "road": True},
    {"id": "POWER_PLANT", "name": "Power Plant Factory", "x": 395.0, "y": 26.5, "z": 10.0, "road": True},
    {"id": "TOWN_VALLEY", "name": "Valley Neighbourhood", "x": 160.0, "y": 13.5, "z": 421.0, "road": True},
    {"id": "NORTH_HQ_BRIDGE", "name": "North HQ Bridge", "x": -226.0, "y": 22.65, "z": 211.2, "road": True},
    {"id": "RIVER_SURFACE", "name": "North Bridge River", "x": -226.0, "y": 1.75, "z": 218.5, "road": False},
    {"id": "LOWER_WATERFALL", "name": "Lower Waterfall", "x": -445.0, "y": 32.0, "z": -155.0, "road": True},
    {"id": "HIGHWAY_PASS", "name": "Mountain Highway Pass", "x": 795.0, "y": 194.0, "z": -790.0, "road": True},
    {"id": "PINE_VALLEY", "name": "Pine Valley", "x": 215.0, "y": 16.0, "z": -305.0, "road": True},
    {"id": "NORTH_RIDGE", "name": "North Ridge", "x": -320.0, "y": 68.0, "z": -520.0, "road": True},
    {"id": "FROZEN_LAKE", "name": "Frozen Lake", "x": -520.0, "y": 18.0, "z": 340.0, "road": True},
    {"id": "EAST_PASS", "name": "East Pass", "x": 520.0, "y": 72.0, "z": 380.0, "road": True},
]

_bedrock_client = None

ROOM_TTL_SECONDS = 6 * 3600
CONN_TTL_SECONDS = 24 * 3600
MAX_PLAYERS = 4
MAX_OPTIMISTIC_RETRIES = 6
ROOM_CODE_RE = re.compile(r"^[A-Z]{4}$")
ROOM_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ"  # unambiguous uppercase A-Z subset (plus all A-Z accepted)

_dynamodb = None
_apigw_clients: dict[str, object] = {}


def _get_tables():
    global _dynamodb
    if _dynamodb is None:
        _dynamodb = boto3.resource("dynamodb")
    return (
        _dynamodb.Table(CONNECTIONS_TABLE_NAME),
        _dynamodb.Table(ROOMS_TABLE_NAME),
        _dynamodb.Table(LEADERBOARD_TABLE_NAME),
    )


def _get_apigw_client(event: dict):
    rc = event.get("requestContext", {})
    domain = rc.get("domainName", "")
    stage = rc.get("stage", "prod")
    endpoint_url = f"https://{domain}/{stage}"
    client = _apigw_clients.get(endpoint_url)
    if client is None:
        client = boto3.client("apigatewaymanagementapi", endpoint_url=endpoint_url)
        _apigw_clients[endpoint_url] = client
    return client


def _to_ddb(value):
    if isinstance(value, bool):
        return value
    if isinstance(value, float):
        if not math.isfinite(value):
            return Decimal("0")
        return Decimal(str(value))
    if isinstance(value, dict):
        return {str(k): _to_ddb(v) for k, v in value.items()}
    if isinstance(value, list):
        return [_to_ddb(v) for v in value]
    return value


def _from_ddb(value):
    if isinstance(value, Decimal):
        return int(value) if value == int(value) else float(value)
    if isinstance(value, dict):
        return {k: _from_ddb(v) for k, v in value.items()}
    if isinstance(value, list):
        return [_from_ddb(v) for v in value]
    return value


def _random_room_code() -> str:
    return "".join(random.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ") for _ in range(4))


def _sanitize_name(raw_name) -> str:
    name = str(raw_name or "").strip()
    if not name:
        return "Responder"
    return name[:18]


def _post_to_connection(apigw, connections_table, conn_id: str, payload: dict) -> bool:
    data = json.dumps(_from_ddb(payload), separators=(",", ":")).encode("utf-8")
    try:
        apigw.post_to_connection(ConnectionId=conn_id, Data=data)
        return True
    except ClientError as exc:
        err = exc.response.get("Error", {})
        status = exc.response.get("ResponseMetadata", {}).get("HTTPStatusCode")
        if err.get("Code") == "GoneException" or status == 410:
            try:
                connections_table.delete_item(Key={"connectionId": conn_id})
            except ClientError:
                pass
            return False
        print(f"[WS] post_to_connection error for {conn_id}: {err.get('Code')} ({status}): {err.get('Message')}")
        return False


def _send_error(apigw, connections_table, conn_id: str, code: str, message: str) -> None:
    _post_to_connection(
        apigw,
        connections_table,
        conn_id,
        {"type": "error", "code": code, "message": message},
    )


def _query_room_connections(connections_table, room_code: str) -> list[dict]:
    items: list[dict] = []
    kwargs = {
        "IndexName": "RoomCodeIndex",
        "KeyConditionExpression": Key("room_code").eq(room_code),
    }
    while True:
        resp = connections_table.query(**kwargs)
        items.extend(resp.get("Items", []))
        last_key = resp.get("LastEvaluatedKey")
        if not last_key:
            break
        kwargs["ExclusiveStartKey"] = last_key
    return items


def _broadcast_room(
    apigw,
    connections_table,
    room_code: str,
    payload: dict,
    exclude_conn_id: str | None = None,
    ensure_conn_id: str | None = None,
) -> None:
    conns = _query_room_connections(connections_table, room_code)
    sent_ids: set[str] = set()
    for item in conns:
        cid = item.get("connectionId")
        if not cid or cid == exclude_conn_id or cid in sent_ids:
            continue
        sent_ids.add(cid)
        _post_to_connection(apigw, connections_table, cid, payload)
    # DynamoDB GSI RoomCodeIndex is eventually consistent; guarantee caller delivery.
    if ensure_conn_id and ensure_conn_id != exclude_conn_id and ensure_conn_id not in sent_ids:
        _post_to_connection(apigw, connections_table, ensure_conn_id, payload)


def _get_bound_connection(connections_table, conn_id: str) -> tuple[str, str] | None:
    resp = connections_table.get_item(Key={"connectionId": conn_id}, ConsistentRead=True)
    item = resp.get("Item")
    if not item:
        return None
    room_code = str(item.get("room_code", "")).strip().upper()
    player_id = str(item.get("player_id", "")).strip()
    if not room_code or not player_id:
        return None
    return room_code, player_id


def _handle_connect(connections_table, conn_id: str) -> dict:
    now = int(time.time())
    connections_table.put_item(
        Item={
            "connectionId": conn_id,
            "ttl": now + CONN_TTL_SECONDS,
        }
    )
    return {"statusCode": 200}


def _handle_disconnect(apigw, connections_table, rooms_table, conn_id: str) -> dict:
    resp = connections_table.get_item(Key={"connectionId": conn_id}, ConsistentRead=True)
    item = resp.get("Item") or {}
    room_code = str(item.get("room_code", "")).strip().upper()
    player_id = str(item.get("player_id", "")).strip()

    try:
        connections_table.delete_item(Key={"connectionId": conn_id})
    except ClientError:
        pass

    if not room_code or not player_id:
        return {"statusCode": 200}

    updated_players = None
    for _ in range(MAX_OPTIMISTIC_RETRIES):
        room_resp = rooms_table.get_item(Key={"roomCode": room_code}, ConsistentRead=True)
        room = room_resp.get("Item")
        if not room:
            return {"statusCode": 200}
        players = _from_ddb(room.get("players", {}))
        if player_id not in players:
            updated_players = players
            break

        leaving = players.pop(player_id)
        was_host = bool(leaving.get("is_host", False)) or room.get("hostId") == player_id
        expected_version = int(room.get("version", 1))

        if not players:
            try:
                rooms_table.delete_item(
                    Key={"roomCode": room_code},
                    ConditionExpression="version = :expected",
                    ExpressionAttributeValues={":expected": expected_version},
                )
                return {"statusCode": 200}
            except ClientError as exc:
                if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                    continue
                raise

        host_id = str(room.get("hostId", ""))
        if was_host:
            lowest_pid = min(
                players.keys(),
                key=lambda pid: (int(players[pid].get("slot", 99)), pid),
            )
            for pid, pdata in players.items():
                pdata["is_host"] = (pid == lowest_pid)
            host_id = lowest_pid

        try:
            rooms_table.update_item(
                Key={"roomCode": room_code},
                UpdateExpression="SET players = :p, hostId = :h, version = :nv, #ttl = :ttl",
                ConditionExpression="attribute_exists(roomCode) AND version = :expected",
                ExpressionAttributeNames={"#ttl": "ttl"},
                ExpressionAttributeValues={
                    ":p": _to_ddb(players),
                    ":h": host_id,
                    ":nv": expected_version + 1,
                    ":ttl": int(time.time()) + ROOM_TTL_SECONDS,
                    ":expected": expected_version,
                },
            )
            updated_players = players
            break
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                continue
            raise

    if updated_players is not None and len(updated_players) > 0:
        _broadcast_room(
            apigw,
            connections_table,
            room_code,
            {
                "type": "player_left",
                "room_code": room_code,
                "player_id": player_id,
                "players": updated_players,
            },
            exclude_conn_id=conn_id,
        )
    return {"statusCode": 200}


def _handle_create_room(apigw, connections_table, rooms_table, conn_id: str, body: dict) -> dict:
    # Clean up any prior room binding on this same connection before creating a new room
    if _get_bound_connection(connections_table, conn_id) is not None:
        _handle_disconnect(apigw, connections_table, rooms_table, conn_id)

    preferred = str(body.get("room_code", "")).strip().upper()
    player_name = _sanitize_name(body.get("player_name"))
    player_id = uuid.uuid4().hex[:8]
    now = int(time.time())

    players = {
        player_id: {
            "player_id": player_id,
            "name": player_name,
            "role": "receptionist",
            "slot": 0,
            "is_host": True,
        }
    }

    created_code = None
    for attempt in range(16):
        candidate = preferred if (attempt == 0 and ROOM_CODE_RE.match(preferred)) else _random_room_code()
        try:
            rooms_table.put_item(
                Item=_to_ddb({
                    "roomCode": candidate,
                    "hostId": player_id,
                    "started": False,
                    "version": 1,
                    "ttl": now + ROOM_TTL_SECONDS,
                    "players": players,
                }),
                ConditionExpression="attribute_not_exists(roomCode)",
            )
            created_code = candidate
            break
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                continue
            raise

    if not created_code:
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Could not allocate room code.")
        return {"statusCode": 200}

    connections_table.put_item(
        Item={
            "connectionId": conn_id,
            "room_code": created_code,
            "player_id": player_id,
            "ttl": now + CONN_TTL_SECONDS,
        }
    )
    _post_to_connection(
        apigw,
        connections_table,
        conn_id,
        {
            "type": "room_created",
            "room_code": created_code,
            "player_id": player_id,
            "players": players,
        },
    )
    return {"statusCode": 200}


def _handle_join_room(apigw, connections_table, rooms_table, conn_id: str, body: dict) -> dict:
    # Clean up any prior room binding on this same connection before joining another room
    if _get_bound_connection(connections_table, conn_id) is not None:
        _handle_disconnect(apigw, connections_table, rooms_table, conn_id)

    room_code = str(body.get("room_code", "")).strip().upper()
    if not ROOM_CODE_RE.match(room_code):
        _send_error(apigw, connections_table, conn_id, "ROOM_NOT_FOUND", "Invalid 4-letter room code.")
        return {"statusCode": 200}

    player_name = _sanitize_name(body.get("player_name"))
    player_id = uuid.uuid4().hex[:8]
    now = int(time.time())

    joined_players = None
    for _ in range(MAX_OPTIMISTIC_RETRIES):
        resp = rooms_table.get_item(Key={"roomCode": room_code}, ConsistentRead=True)
        room = resp.get("Item")
        if not room:
            _send_error(apigw, connections_table, conn_id, "ROOM_NOT_FOUND", f"Room {room_code} not found.")
            return {"statusCode": 200}

        players = _from_ddb(room.get("players", {}))
        if len(players) >= MAX_PLAYERS:
            _send_error(apigw, connections_table, conn_id, "ROOM_FULL", f"Room {room_code} is full (4/4).")
            return {"statusCode": 200}

        taken_slots = {int(p.get("slot", -1)) for p in players.values()}
        assigned_slot = next((s for s in (1, 2, 3) if s not in taken_slots), None)
        if assigned_slot is None and 0 not in taken_slots:
            assigned_slot = 0
        if assigned_slot is None:
            _send_error(apigw, connections_table, conn_id, "ROOM_FULL", f"Room {room_code} has no open slots.")
            return {"statusCode": 200}

        assigned_role = "receptionist" if assigned_slot == 0 else "rescuer"
        players[player_id] = {
            "player_id": player_id,
            "name": player_name,
            "role": assigned_role,
            "slot": assigned_slot,
            "is_host": False,
        }
        expected_version = int(room.get("version", 1))
        try:
            rooms_table.update_item(
                Key={"roomCode": room_code},
                UpdateExpression="SET players = :p, version = :nv, #ttl = :ttl",
                ConditionExpression="attribute_exists(roomCode) AND version = :expected",
                ExpressionAttributeNames={"#ttl": "ttl"},
                ExpressionAttributeValues={
                    ":p": _to_ddb(players),
                    ":nv": expected_version + 1,
                    ":ttl": now + ROOM_TTL_SECONDS,
                    ":expected": expected_version,
                },
            )
            joined_players = players
            break
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                continue
            raise

    if joined_players is None:
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Room busy; please retry joining.")
        return {"statusCode": 200}

    connections_table.put_item(
        Item={
            "connectionId": conn_id,
            "room_code": room_code,
            "player_id": player_id,
            "ttl": now + CONN_TTL_SECONDS,
        }
    )
    _post_to_connection(
        apigw,
        connections_table,
        conn_id,
        {
            "type": "room_joined",
            "room_code": room_code,
            "player_id": player_id,
            "players": joined_players,
        },
    )
    _broadcast_room(
        apigw,
        connections_table,
        room_code,
        {
            "type": "lobby_updated",
            "room_code": room_code,
            "players": joined_players,
        },
        exclude_conn_id=conn_id,
    )
    return {"statusCode": 200}


def _handle_claim_role(
    apigw,
    connections_table,
    rooms_table,
    conn_id: str,
    room_code: str,
    player_id: str,
    body: dict,
) -> dict:
    role = str(body.get("role", "")).strip().lower()
    try:
        slot = int(body.get("slot", -1))
    except (TypeError, ValueError):
        slot = -1

    valid_pair = (slot == 0 and role == "receptionist") or (slot in (1, 2, 3) and role == "rescuer")
    if not valid_pair:
        _send_error(
            apigw,
            connections_table,
            conn_id,
            "INVALID_ACTION",
            "Invalid role/slot pair: slot 0 is receptionist, slots 1..3 are rescuer.",
        )
        return {"statusCode": 200}

    updated_players = None
    for _ in range(MAX_OPTIMISTIC_RETRIES):
        resp = rooms_table.get_item(Key={"roomCode": room_code}, ConsistentRead=True)
        room = resp.get("Item")
        if not room:
            _send_error(apigw, connections_table, conn_id, "ROOM_NOT_FOUND", f"Room {room_code} not found.")
            return {"statusCode": 200}

        players = _from_ddb(room.get("players", {}))
        if player_id not in players:
            _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Player not in room.")
            return {"statusCode": 200}

        for pid, pdata in players.items():
            if pid == player_id:
                continue
            if int(pdata.get("slot", -1)) == slot or (role == "receptionist" and pdata.get("role") == "receptionist"):
                _send_error(
                    apigw,
                    connections_table,
                    conn_id,
                    "ROLE_TAKEN",
                    f"Slot {slot} ({role}) is already claimed.",
                )
                return {"statusCode": 200}

        players[player_id]["role"] = role
        players[player_id]["slot"] = slot
        expected_version = int(room.get("version", 1))
        try:
            rooms_table.update_item(
                Key={"roomCode": room_code},
                UpdateExpression="SET players = :p, version = :nv, #ttl = :ttl",
                ConditionExpression="attribute_exists(roomCode) AND version = :expected",
                ExpressionAttributeNames={"#ttl": "ttl"},
                ExpressionAttributeValues={
                    ":p": _to_ddb(players),
                    ":nv": expected_version + 1,
                    ":ttl": int(time.time()) + ROOM_TTL_SECONDS,
                    ":expected": expected_version,
                },
            )
            updated_players = players
            break
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                continue
            raise

    if updated_players is None:
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Conflict claiming role; retry.")
        return {"statusCode": 200}

    _broadcast_room(
        apigw,
        connections_table,
        room_code,
        {
            "type": "lobby_updated",
            "room_code": room_code,
            "players": updated_players,
        },
        ensure_conn_id=conn_id,
    )
    return {"statusCode": 200}


def _handle_start_game(
    apigw,
    connections_table,
    rooms_table,
    conn_id: str,
    room_code: str,
    player_id: str,
    body: dict,
) -> dict:
    started_players = None
    for _ in range(MAX_OPTIMISTIC_RETRIES):
        resp = rooms_table.get_item(Key={"roomCode": room_code}, ConsistentRead=True)
        room = resp.get("Item")
        if not room:
            _send_error(apigw, connections_table, conn_id, "ROOM_NOT_FOUND", f"Room {room_code} not found.")
            return {"statusCode": 200}

        players = _from_ddb(room.get("players", {}))
        caller = players.get(player_id)
        if not caller or (not bool(caller.get("is_host", False)) and room.get("hostId") != player_id):
            _send_error(apigw, connections_table, conn_id, "NOT_HOST", "Only the room host can start the mission.")
            return {"statusCode": 200}

        expected_version = int(room.get("version", 1))
        try:
            rooms_table.update_item(
                Key={"roomCode": room_code},
                UpdateExpression="SET started = :s, version = :nv, #ttl = :ttl",
                ConditionExpression="attribute_exists(roomCode) AND version = :expected",
                ExpressionAttributeNames={"#ttl": "ttl"},
                ExpressionAttributeValues={
                    ":s": True,
                    ":nv": expected_version + 1,
                    ":ttl": int(time.time()) + ROOM_TTL_SECONDS,
                    ":expected": expected_version,
                },
            )
            started_players = players
            break
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") == "ConditionalCheckFailedException":
                continue
            raise

    if started_players is None:
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Conflict starting game; retry.")
        return {"statusCode": 200}

    settings = body.get("settings")
    if not isinstance(settings, dict):
        settings = {}

    _broadcast_room(
        apigw,
        connections_table,
        room_code,
        {
            "type": "game_started",
            "room_code": room_code,
            "players": started_players,
            "settings": settings,
        },
        ensure_conn_id=conn_id,
    )
    return {"statusCode": 200}


def _handle_relay_action(
    apigw,
    connections_table,
    conn_id: str,
    room_code: str,
    player_id: str,
    action: str,
    body: dict,
) -> dict:
    payload = dict(body)
    payload.pop("action", None)
    payload["type"] = action
    payload["room_code"] = room_code
    payload["player_id"] = player_id

    _broadcast_room(
        apigw,
        connections_table,
        room_code,
        payload,
        exclude_conn_id=conn_id,
    )
    return {"statusCode": 200}


def _handle_mission_complete(
    apigw,
    connections_table,
    leaderboard_table,
    conn_id: str,
    room_code: str,
    player_id: str,
    body: dict,
) -> dict:
    mission_key = str(body.get("mission_key", "UNKNOWN")).strip() or "UNKNOWN"
    completed_at = f"{datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%fZ')}#{uuid.uuid4().hex[:6]}"
    wave = int(body.get("wave", 1))
    elapsed_sec = float(body.get("elapsed_sec", 0.0))
    reward = int(body.get("reward", 0))
    completed_missions = int(body.get("completed_missions", 0))
    total_earnings = int(body.get("total_earnings", 0))
    team_players = body.get("team_players", [])
    if not isinstance(team_players, list):
        team_players = []

    leaderboard_table.put_item(
        Item=_to_ddb({
            "missionKey": mission_key,
            "completedAt": completed_at,
            "roomCode": room_code,
            "playerId": player_id,
            "wave": wave,
            "title": str(body.get("title", "")),
            "sector": str(body.get("sector", "")),
            "elapsedSec": elapsed_sec,
            "reward": reward,
            "completedMissions": completed_missions,
            "totalEarnings": total_earnings,
            "teamPlayers": team_players,
        })
    )

    payload = dict(body)
    payload.pop("action", None)
    payload["type"] = "mission_complete"
    payload["room_code"] = room_code
    payload["player_id"] = player_id
    payload["wave"] = wave
    payload["completed_at"] = completed_at
    payload["leaderboard_saved"] = True

    _broadcast_room(apigw, connections_table, room_code, payload, ensure_conn_id=conn_id)
    return {"statusCode": 200}


def _get_bedrock_client():
    global _bedrock_client
    if _bedrock_client is None:
        _bedrock_client = boto3.client("bedrock-runtime")
    return _bedrock_client


def _safe_vec3(raw, fallback: list[float]) -> list[float]:
    if isinstance(raw, (list, tuple)) and len(raw) >= 3:
        try:
            return [round(float(raw[0]), 2), round(float(raw[1]), 2), round(float(raw[2]), 2)]
        except (TypeError, ValueError):
            pass
    return list(fallback)


def _polyline_distance(points: list[dict]) -> float:
    total = 0.0
    for i in range(1, len(points)):
        a, b = points[i - 1], points[i]
        dx = float(b["x"]) - float(a["x"])
        dy = float(b["y"]) - float(a["y"])
        dz = float(b["z"]) - float(a["z"])
        total += (dx * dx + dy * dy + dz * dz) ** 0.5
    return total


def _build_fallback_route(mode: str, start: list[float], target: list[float], event_type: str, sector: str) -> dict:
    start_pt = {"name": "Start", "x": start[0], "y": start[1], "z": start[2]}
    end_pt = {"name": sector or "Emergency Site", "x": target[0], "y": target[1], "z": target[2]}
    waypoints = [start_pt]

    if mode == "heli":
        cruise_y = max(start[1], target[1]) + 42.0
        waypoints.append({"name": "Climb Corridor", "x": round(start[0] + (target[0] - start[0]) * 0.15, 2), "y": round(cruise_y, 2), "z": round(start[2] + (target[2] - start[2]) * 0.15, 2)})
        waypoints.append({"name": "High Ridge Approach", "x": round(start[0] + (target[0] - start[0]) * 0.82, 2), "y": round(cruise_y, 2), "z": round(start[2] + (target[2] - start[2]) * 0.82, 2)})
        reason = f"Direct high-altitude aerial corridor clearing terrain for {event_type.replace('_', ' ').title()}."
        speed_mps = 38.0
    else:
        # Pick up to 2 intermediate road hubs nearest the start->target segment
        mid_x = (start[0] + target[0]) * 0.5
        mid_z = (start[2] + target[2]) * 0.5
        candidates = [n for n in ALPINE_MAP_NODES if n["road"]]
        candidates.sort(key=lambda n: (n["x"] - mid_x) ** 2 + (n["z"] - mid_z) ** 2)
        chosen = candidates[0] if candidates else None
        if chosen and ((chosen["x"] - start[0]) ** 2 + (chosen["z"] - start[2]) ** 2) > 900.0 and ((chosen["x"] - target[0]) ** 2 + (chosen["z"] - target[2]) ** 2) > 900.0:
            waypoints.append({"name": chosen["name"], "x": chosen["x"], "y": chosen["y"], "z": chosen["z"]})
        reason = f"Road-network dispatch route to {sector or 'sector'} minimizing off-road terrain risk."
        speed_mps = 22.0

    waypoints.append(end_pt)
    dist_m = round(_polyline_distance(waypoints), 1)
    eta_sec = max(8, int(round(dist_m / speed_mps)))
    return {
        "mode": mode,
        "event_type": event_type,
        "source": "fallback",
        "model_id": "local-graph-fallback",
        "distance_m": dist_m,
        "eta_sec": eta_sec,
        "risk_level": "HIGH" if event_type == "BRIDGE_RESCUE" else "MEDIUM",
        "recommended_mode_reason": reason,
        "waypoints": waypoints,
    }


def _extract_json_object(text: str) -> dict | None:
    text = text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
    start = text.find("{")
    end = text.rfind("}")
    if start == -1 or end == -1 or end <= start:
        return None
    try:
        parsed = json.loads(text[start : end + 1])
        return parsed if isinstance(parsed, dict) else None
    except json.JSONDecodeError:
        return None


def _handle_plan_route(apigw, connections_table, conn_id: str, room_code: str, player_id: str, body: dict) -> dict:
    mode = str(body.get("mode", "car")).strip().lower()
    if mode not in ("car", "heli"):
        mode = "car"
    event_type = str(body.get("event_type", "AVALANCHE_RESCUE")).strip().upper()
    sector = str(body.get("sector", "Mountain Sector")).strip()[:64]
    title = str(body.get("title", "Emergency Rescue")).strip()[:80]
    modifiers = body.get("modifiers", [])
    if not isinstance(modifiers, list):
        modifiers = []
    start = _safe_vec3(body.get("start_pos"), [15.0, 31.5, -24.0])
    target = _safe_vec3(body.get("target_pos"), [-165.0, 24.5, 224.0])

    prompt = (
        "You are an emergency alpine dispatch routing AI for a 3D mountain rescue game.\n"
        f"Event: {event_type} ({title}) in sector {sector}.\n"
        f"Vehicle mode: {mode} ('car' = follow alpine roads, 'heli' = safe terrain-clearing flight corridor).\n"
        f"Weather/modifiers: {', '.join(str(m) for m in modifiers) if modifiers else 'clear alpine wind'}.\n"
        f"Start XYZ (meters, Y-up): {start}\n"
        f"Target XYZ (meters, Y-up): {target}\n"
        f"Known alpine road/air landmarks: {json.dumps(ALPINE_MAP_NODES)}\n"
        "Generate the optimal route from Start to Target.\n"
        "Rules:\n"
        "- For mode='car', route through nearby road=true landmarks and stay near road elevation.\n"
        "- For mode='heli', climb safely above max(start.y, target.y) + 35m and descend over Target.\n"
        "- Return ONLY valid JSON (no markdown) with this exact schema:\n"
        '{"mode":"car|heli","eta_sec":60,"distance_m":420,"risk_level":"LOW|MEDIUM|HIGH|CRITICAL",'
        '"recommended_mode_reason":"one concise tactical sentence",'
        '"waypoints":[{"name":"string","x":0.0,"y":0.0,"z":0.0}]}'
    )

    route_result = None
    try:
        client = _get_bedrock_client()
        resp = client.converse(
            modelId=BEDROCK_MODEL_ID,
            messages=[{"role": "user", "content": [{"text": prompt}]}],
            inferenceConfig={"maxTokens": 450, "temperature": 0.2},
        )
        content_blocks = resp.get("output", {}).get("message", {}).get("content", [])
        raw_text = "".join(b.get("text", "") for b in content_blocks if isinstance(b, dict))
        parsed = _extract_json_object(raw_text)
        if parsed and isinstance(parsed.get("waypoints"), list) and len(parsed["waypoints"]) >= 2:
            cleaned_wps: list[dict] = []
            for wp in parsed["waypoints"][:12]:
                if not isinstance(wp, dict):
                    continue
                cleaned_wps.append({
                    "name": str(wp.get("name", "Waypoint"))[:48],
                    "x": round(max(-1024.0, min(1024.0, float(wp.get("x", 0.0)))), 2),
                    "y": round(max(0.0, min(420.0, float(wp.get("y", 30.0)))), 2),
                    "z": round(max(-1024.0, min(1024.0, float(wp.get("z", 0.0)))), 2),
                })
            if len(cleaned_wps) >= 2:
                # Anchor endpoints tightly to real game world coordinates
                cleaned_wps[0]["x"], cleaned_wps[0]["y"], cleaned_wps[0]["z"] = start[0], start[1], start[2]
                cleaned_wps[-1]["x"], cleaned_wps[-1]["y"], cleaned_wps[-1]["z"] = target[0], target[1], target[2]
                dist_m = round(_polyline_distance(cleaned_wps), 1)
                route_result = {
                    "mode": mode,
                    "event_type": event_type,
                    "source": "bedrock",
                    "model_id": BEDROCK_MODEL_ID,
                    "distance_m": dist_m,
                    "eta_sec": max(5, int(parsed.get("eta_sec", max(8, int(dist_m / (38.0 if mode == "heli" else 22.0)))))),
                    "risk_level": str(parsed.get("risk_level", "HIGH"))[:16],
                    "recommended_mode_reason": str(parsed.get("recommended_mode_reason", "Optimal Bedrock AI emergency route."))[:220],
                    "waypoints": cleaned_wps,
                }
    except Exception as exc:
        print(f"[BedrockRoute] Fallback triggered: {exc}")

    if route_result is None:
        route_result = _build_fallback_route(mode, start, target, event_type, sector)

    payload = {
        "type": "route_planned",
        "room_code": room_code,
        "player_id": player_id,
        "route": route_result,
    }
    _broadcast_room(apigw, connections_table, room_code, payload, ensure_conn_id=conn_id)
    return {"statusCode": 200}


def lambda_handler(event: dict, context=None) -> dict:
    rc = event.get("requestContext", {})
    route_key = rc.get("routeKey", "$default")
    conn_id = rc.get("connectionId", "")
    if not conn_id:
        return {"statusCode": 400}

    connections_table, rooms_table, leaderboard_table = _get_tables()

    if route_key == "$connect":
        return _handle_connect(connections_table, conn_id)

    apigw = _get_apigw_client(event)

    if route_key == "$disconnect":
        return _handle_disconnect(apigw, connections_table, rooms_table, conn_id)

    raw_body = event.get("body") or "{}"
    try:
        body = json.loads(raw_body) if isinstance(raw_body, str) else dict(raw_body)
    except (json.JSONDecodeError, TypeError, ValueError):
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "Malformed JSON body.")
        return {"statusCode": 200}

    if not isinstance(body, dict):
        _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", "JSON payload must be an object.")
        return {"statusCode": 200}

    action = str(body.get("action", "")).strip()
    if action == "ping":
        _post_to_connection(
            apigw,
            connections_table,
            conn_id,
            {"type": "pong", "ts": int(time.time())},
        )
        return {"statusCode": 200}
    if action == "create_room":
        return _handle_create_room(apigw, connections_table, rooms_table, conn_id, body)
    if action == "join_room":
        return _handle_join_room(apigw, connections_table, rooms_table, conn_id, body)

    bound = _get_bound_connection(connections_table, conn_id)
    if bound is None:
        _send_error(
            apigw,
            connections_table,
            conn_id,
            "INVALID_ACTION",
            "Must create_room or join_room before sending room actions.",
        )
        return {"statusCode": 200}

    room_code, player_id = bound

    if action == "claim_role":
        return _handle_claim_role(apigw, connections_table, rooms_table, conn_id, room_code, player_id, body)
    if action == "start_game":
        return _handle_start_game(apigw, connections_table, rooms_table, conn_id, room_code, player_id, body)
    if action in ("player_state", "dispatch_event", "heli_state", "mission_state"):
        return _handle_relay_action(apigw, connections_table, conn_id, room_code, player_id, action, body)
    if action == "mission_complete":
        return _handle_mission_complete(apigw, connections_table, leaderboard_table, conn_id, room_code, player_id, body)
    if action == "plan_route":
        return _handle_plan_route(apigw, connections_table, conn_id, room_code, player_id, body)

    _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", f"Unsupported action '{action}'.")
    return {"statusCode": 200}
