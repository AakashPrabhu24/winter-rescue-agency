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
        raise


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
) -> None:
    conns = _query_room_connections(connections_table, room_code)
    for item in conns:
        cid = item.get("connectionId")
        if not cid or cid == exclude_conn_id:
            continue
        _post_to_connection(apigw, connections_table, cid, payload)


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

    _broadcast_room(apigw, connections_table, room_code, payload)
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
        return _handle_mission_complete(apigw, connections_table, leaderboard_table, room_code, player_id, body)

    _send_error(apigw, connections_table, conn_id, "INVALID_ACTION", f"Unsupported action '{action}'.")
    return {"statusCode": 200}
